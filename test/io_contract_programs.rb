# frozen_string_literal: true

# rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaのソース(ヒアドキュメント)

# Issue #56: Reader/Writer/Closer の契約テストのケース表(ADR 0056 決定3〜6、ADR 0026、ADR 0064)。
# インターフェース名は型として使えない(T067)ので、同じケース表を具体型ごとにプログラムへ展開して適用する。
# ケース表は「実装に依らない契約」だけを書く(部分read・部分writeの粒度は実装が決めてよい)。
# `%T` を具体型名に置き換えて使う。期待値は仕様の規則から手で導いた。
module IoContractPrograms
  # main は Int/Unit/Result[Unit, Error] だけなので、run の結果を puts で出力して標準出力で比べる。
  MAIN = "\ndef main: Unit\n  puts(run())\nend\n"

  REQUIRES = "require \"std/io\"\nrequire \"std/bytes\"\nrequire \"std/memio\"\n"

  # 実装に依らない読み側の補助。drain は EOF か失敗まで max ずつ読み、得たバイトを連ねて末尾に結果を付ける。
  # 1回の read が 1〜max バイトの範囲を外れたら [BAD size n]。
  READER_HELPERS = <<~'LUMA'
    def kind_name(k: IoKind): String
      case k
      in InvalidInput
        "InvalidInput"
      in Closed
        "Closed"
      in WriteZero
        "WriteZero"
      in Other
        "Other"
      else
        "?"
      end
    end

    def text_of(b: Bytes): String
      case string_from_utf8(b)
      in Some(s)
        s
      in None
        "?"
      end
    end

    def drain(r: %T, max: Int): String
      out = ""
      done = false
      while done == false
        case r.read(max)
        in Ok(o)
          case o
          in Some(b)
            n = byte_length(b)
            if n < 1 || n > max
              out = "#{out}[BAD size #{n}]"
              done = true
            else
              out = "#{out}#{text_of(b)}"
            end
          in None
            out = "#{out}!eof"
            done = true
          end
        in Err(e)
          out = "#{out}!err:#{kind_name(e.kind)}"
          done = true
        end
      end
      out
    end

    def one(r: %T, max: Int): String
      case r.read(max)
      in Ok(o)
        case o
        in Some(b)
          "data"
        in None
          "eof"
        end
      in Err(e)
        "err:#{kind_name(e.kind)}"
      end
    end
  LUMA

  # 読み側の具体型。ctor は (データ, 失敗位置) から値を作る式。MemReader は1回の最大バイト数(部分read)を変えて2通り。
  # TestReader は stdlib と独立に書いた別の実装(1回2バイトまで)。
  READERS = {
    "MemReader chunk 100" => ["MemReader", lambda { |data, fail_at|
      "Std::Mem.reader(to_bytes(\"#{data}\"), 100, #{fail_at})"
    }],
    "MemReader chunk 1" => ["MemReader", ->(data, fail_at) { "Std::Mem.reader(to_bytes(\"#{data}\"), 1, #{fail_at})" }],
    "TestReader" => ["TestReader", lambda { |data, fail_at|
      "TestReader.new(data: to_bytes(\"#{data}\"), fail_at: #{fail_at}, pos: [0])"
    }]
  }.freeze

  TEST_READER = <<~LUMA
    struct TestReader
      data: Bytes
      fail_at: Int
      pos: Array[Int]
    end

    impl Reader for TestReader
      def read(max: Int): Result[Option[Bytes], IoError]
        if max <= 0
          Err(IoError.new(kind: InvalidInput, message: "max must be positive"))
        else
          p = self.pos[0]
          if self.fail_at >= 0 && p >= self.fail_at
            Err(IoError.new(kind: Other, message: "test failure"))
          elsif p >= byte_length(self.data)
            Ok(None)
          else
            n = 2
            if n > max
              n = max
            end
            if n > byte_length(self.data) - p
              n = byte_length(self.data) - p
            end
            if self.fail_at >= 0 && n > self.fail_at - p
              n = self.fail_at - p
            end
            self.pos.set(0, p + n)
            Ok(Some(bytes_slice(self.data, p, n)))
          end
        end
      end
    end
  LUMA

  # [名前, 仕様の節, データ, 失敗位置(-1は無し), 本体(rはReader)、期待]
  READER_CASES = [
    ["EOFはNoneで、EOFの後もNoneを返し続ける", "ADR 0056 決定3", "hello", -1,
     "\"\#{drain(r, 2)}|\#{one(r, 5)},\#{one(r, 5)}\"", "hello!eof|eof,eof"],
    ["空の入力は最初の読みでEOF", "ADR 0056 決定3", "", -1,
     "\"\#{drain(r, 4)}|\#{one(r, 5)},\#{one(r, 5)}\"", "!eof|eof,eof"],
    ["maxが入力より大きくてもEOFまで読み切る", "ADR 0056 決定3", "hi", -1,
     "\"\#{drain(r, 100)}|\#{one(r, 1)}\"", "hi!eof|eof"],
    ["1回の読みは 1〜max バイト(max=1)", "ADR 0056 決定3", "abc", -1,
     "drain(r, 1)", "abc!eof"],
    ["部分成功の後の失敗は、得たバイトを返してから失敗を返す", "ADR 0056 決定3・設計書9節", "abcd", 2,
     "drain(r, 10)", "ab!err:Other"],
    ["最初の読みの失敗は、バイトなしで失敗を返す", "ADR 0056 決定3", "abcd", 0,
     "drain(r, 3)", "!err:Other"],
    ["max=0 は trap ではなく Err(InvalidInput)", "ADR 0056 決定3", "abc", -1,
     "\"\#{one(r, 0)}\"", "err:InvalidInput"],
    ["max<0 も Err(InvalidInput)", "ADR 0056 決定3", "abc", -1,
     "\"\#{one(r, 0 - 1)}|\#{one(r, 0 - 100)}\"", "err:InvalidInput|err:InvalidInput"],
    ["max<=0 の後も、同じ入力を正しく読める(trapしない)", "ADR 0056 決定3", "abc", -1,
     "\"\#{one(r, 0)}|\#{drain(r, 2)}\"", "err:InvalidInput|abc!eof"]
  ].freeze

  def self.reader_program(type, ctor, data, fail_at, body)
    helpers = READER_HELPERS.gsub("%T", type)
    "#{REQUIRES}\n#{TEST_READER}\n#{helpers}\ndef run: String\n  r = #{ctor.call(data,
                                                                                 fail_at)}\n  #{body}\nend\n#{MAIN}"
  end

  # 書き側。write は 0〜長さ を返す。write_all は残りを反復し、進捗0を最初の1回で WriteZero にする。
  WRITER_HELPERS = <<~'LUMA'
    def kind_name(k: IoKind): String
      case k
      in InvalidInput
        "InvalidInput"
      in Closed
        "Closed"
      in WriteZero
        "WriteZero"
      in Other
        "Other"
      else
        "?"
      end
    end

    def wrote(w: %T, text: String): String
      case w.write(to_bytes(text))
      in Ok(n)
        "n=#{n}"
      in Err(e)
        "err:#{kind_name(e.kind)}"
      end
    end
  LUMA

  TEST_WRITER = <<~LUMA
    struct TestWriter
      room: Int
    end

    impl Writer for TestWriter
      def write(bytes: Bytes): Result[Int, IoError]
        if byte_length(bytes) > self.room
          Ok(self.room)
        else
          Ok(byte_length(bytes))
        end
      end
    end
  LUMA

  WRITERS = {
    "MemWriter room 100" => ["MemWriter", "Std::Mem.writer(100, 0 - 1)"],
    "MemWriter room 2" => ["MemWriter", "Std::Mem.writer(2, 0 - 1)"],
    "MemWriter room 0" => ["MemWriter", "Std::Mem.writer(0, 0 - 1)"],
    "TestWriter room 3" => ["TestWriter", "TestWriter.new(room: 3)"]
  }.freeze

  # [名前, 仕様の節, 書込み器, 本体, 期待] 期待は WRITERS のキーごとに手で導いた。
  WRITE_EXPECT = {
    "MemWriter room 100" => "n=5|n=0",
    "MemWriter room 2" => "n=2|n=0",
    "MemWriter room 0" => "n=0|n=0",
    "TestWriter room 3" => "n=3|n=0"
  }.freeze
  WRITE_BODY = "\"\#{wrote(w, \"hello\")}|\#{wrote(w, \"\")}\""

  def self.writer_program(type, ctor)
    helpers = WRITER_HELPERS.gsub("%T", type)
    "#{REQUIRES}\n#{TEST_WRITER}\n#{helpers}\ndef run: String\n  w = #{ctor}\n  #{WRITE_BODY}\nend\n#{MAIN}"
  end

  # write_all(MemWriter)。show は結果・書き込み回数・内容。Std::Mem.calls は write が呼ばれた回数。
  WRITE_ALL_HELPERS = <<~'LUMA'
    def kind_name(k: IoKind): String
      case k
      in WriteZero
        "WriteZero"
      in Other
        "Other"
      else
        "?"
      end
    end

    def show(w: MemWriter, bytes: Bytes): String
      result = case Std::Mem.write_all(w, bytes)
               in Ok(_)
                 "ok"
               in Err(e)
                 "err:#{kind_name(e.kind)}"
               end
      "#{result}/calls=#{Std::Mem.calls(w)}/contents=#{text_of(Std::Mem.contents(w))}"
    end

    def text_of(b: Bytes): String
      case string_from_utf8(b)
      in Some(s)
        s
      in None
        "?"
      end
    end
  LUMA

  # [名前, 仕様の節, room, fail_at, 入力, 期待]
  WRITE_ALL_CASES = [
    ["部分writeを反復して全部書く(1回2バイト、5バイトは3回)", "ADR 0056 決定4", 2, -1, "hello", "ok/calls=3/contents=hello"],
    ["1回で書けるなら1回", "ADR 0056 決定4", 100, -1, "hello", "ok/calls=1/contents=hello"],
    ["進捗0は最初の1回でErr(WriteZero)(無限反復しない)", "ADR 0056 決定4", 0, -1, "abc", "err:WriteZero/calls=1/contents="],
    ["長さ0の入力は write を呼ばずに成功(進捗0の対象は長さが正の入力)", "ADR 0056 決定4", 0, -1, "", "ok/calls=0/contents="],
    ["writeの失敗は、書いた分を残してそのまま返す", "ADR 0056 決定4", 2, 3, "hello", "err:Other/calls=3/contents=hel"]
  ].freeze

  def self.write_all_program(room, fail_at, text)
    "#{REQUIRES}\n#{WRITE_ALL_HELPERS}\ndef run: String\n  w = Std::Mem.writer(#{room}, #{fail_at})\n  " \
      "show(w, to_bytes(\"#{text}\"))\nend\n#{MAIN}"
  end

  # read_all: 読み切り(部分readの反復)。部分成功の後の失敗は Err(得たバイトは返さない)。
  READ_ALL_CASES = [
    ["部分readを反復して読み切る(chunk 1)", "ADR 0056 決定3", 1, -1, "hello", "ok:hello"],
    ["EOFで終わる", "ADR 0056 決定3", 100, -1, "hello", "ok:hello"],
    ["空の入力は空", "ADR 0056 決定3", 100, -1, "", "ok:"],
    ["部分成功の後の失敗はErrになる", "ADR 0056 決定3", 2, 3, "hello", "err:Other"]
  ].freeze

  def self.read_all_program(chunk, fail_at, text)
    <<~LUMA
      #{REQUIRES}
      def text_of(b: Bytes): String
        case string_from_utf8(b)
        in Some(s)
          s
        in None
          "?"
        end
      end

      def run: String
        r = Std::Mem.reader(to_bytes("#{text}"), #{chunk}, #{fail_at})
        case Std::Mem.read_all(r)
        in Ok(b)
          "ok:\#{text_of(b)}"
        in Err(e)
          case e.kind
          in Other
            "err:Other"
          else
            "err:?"
          end
        end
      end
      #{MAIN}
    LUMA
  end

  # Closer。2回目以降は Err(Closed)。
  TEST_HANDLE = <<~LUMA
    struct TestHandle
      state: Array[Int]
    end

    impl Closer for TestHandle
      def close(): Result[Unit, IoError]
        if self.state[0] == 1
          Err(IoError.new(kind: Closed, message: "already closed"))
        else
          self.state.set(0, 1)
          Ok(())
        end
      end
    end
  LUMA

  CLOSER_HELPERS = <<~LUMA
    def closed(c: %T): String
      case c.close()
      in Ok(_)
        "ok"
      in Err(e)
        case e.kind
        in Closed
          "err:Closed"
        else
          "err:?"
        end
      end
    end
  LUMA

  CLOSERS = {
    "MemWriter" => ["MemWriter", "Std::Mem.writer(10, 0 - 1)"],
    "TestHandle" => ["TestHandle", "TestHandle.new(state: [0])"]
  }.freeze

  def self.closer_program(type, ctor, body)
    helpers = CLOSER_HELPERS.gsub("%T", type)
    "#{REQUIRES}\n#{TEST_HANDLE}\n#{helpers}\ndef run: String\n  c = #{ctor}\n  #{body}\nend\n#{MAIN}"
  end

  CLOSER_CASES = [
    ["1回目はOk、2回目以降はErr(Closed)", "ADR 0056 決定5",
     "\"\#{closed(c)},\#{closed(c)},\#{closed(c)}\"", "ok,err:Closed,err:Closed"]
  ].freeze

  # close_quietly(失敗を捨てることを名前で示す)。defer の本体はUnitなので、defer で使える。
  CLOSE_QUIETLY = {
    "close_quietly は close する(その後の close は Err(Closed))" =>
      ["Std::Mem.close_quietly(w)\n  \"\#{closed(w)}\"", "err:Closed"],
    "close_quietly は既に閉じていても失敗せず Unit を返す" =>
      ["Std::Mem.close_quietly(w)\n  Std::Mem.close_quietly(w)\n  \"\#{closed(w)}\"", "err:Closed"],
    "defer で使うと、関数の終了時に閉じる" =>
      ["use(w)\n  \"\#{closed(w)}\"", "err:Closed"]
  }.freeze

  def self.close_quietly_program(body)
    helpers = CLOSER_HELPERS.gsub("%T", "MemWriter")
    <<~LUMA
      #{REQUIRES}
      #{helpers}
      def use(w: MemWriter): Int
        defer do
          Std::Mem.close_quietly(w)
        end
        1
      end

      def run: String
        w = Std::Mem.writer(10, 0 - 1)
        #{body}
      end
      #{MAIN}
    LUMA
  end

  # T067: インターフェースは型として使えない。
  AS_TYPE = "require \"std/io\"\n\ndef f(r: Reader): Int\n  1\nend\n\ndef main: Int\n  1\nend\n"
end
# rubocop:enable Metrics/ModuleLength

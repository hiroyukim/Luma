# frozen_string_literal: true

# rubocop:disable Metrics/ModuleLength, Layout/LineLength -- 行数と幅の大半は、検査対象のケース表と Luma のソース

# Issue #93 の Std::Text 拡張(split・join・substring・char_at・scalar_count・byte_offset_of・文字種判定)のプログラム集。
# 根拠: Issue #93 の受け入れ条件、ADR 0131(暫定判断)。値の期待は、スカラー値単位の定義から手で導いた。
module StdTextExtPrograms
  REQUIRES = %w[io bytes text].map { |m| "require \"std/#{m}\"\n" }.join

  PRELUDE = <<~LUMA
    def show_strs(xs: Array[String]): String
      out = "\#{xs.len()}:"
      i = 0
      while i < xs.len()
        out = "\#{out}[\#{xs[i]}]"
        i = i + 1
      end
      out
    end

    def os(o: Option[String]): String
      case o
      in Some(s)
        "some:\#{s}"
      in None
        "none"
      end
    end

    def oi(o: Option[Int]): String
      case o
      in Some(n)
        "some:\#{n}"
      in None
        "none"
      end
    end

    def b(x: Bool): String
      if x
        "T"
      else
        "F"
      end
    end

    def empty_strs: Array[String]
      xs: Array[String] = []
      xs
    end

    def empty_bytes: Bytes
      xs: Array[Int] = []
      Std::Bytes.from_array(xs)
    end

    def bs(xs: Array[Int]): Bytes
      Std::Bytes.from_array(xs)
    end
  LUMA

  def self.program(body) = "#{REQUIRES}\n#{PRELUDE}\ndef main: Unit\n#{body.lines.map { |l| "  #{l}" }.join}end\n"

  # Luma の文字列リテラル(エスケープは \\ \" \n \r \t \# だけ。Ruby の inspect は使えない)。
  def self.s(str)
    body = str.gsub(/[\\"\n\r\t#]/, "\\" => "\\\\", '"' => '\\"', "\n" => "\\n", "\r" => "\\r", "\t" => "\\t", "#" => "\\#")
    "\"#{body}\""
  end

  # 名前 => [main の本体, 期待する標準出力]。節は Issue #93 の受け入れ条件と ADR 0131 の決定番号。
  CASES = {
    # scalar_count(決定1: スカラー値の個数)
    "scalar_count ascii" => ["puts(\"\#{Std::Text.scalar_count(#{s('abc')})}\")", "3"],
    "scalar_count empty" => ["puts(\"\#{Std::Text.scalar_count(\"\")}\")", "0"],
    "scalar_count multibyte" => ["puts(\"\#{Std::Text.scalar_count(#{s('aé世😀')})}\")", "4"],
    "scalar_count counts CR and LF as scalars" => ["puts(\"\#{Std::Text.scalar_count(#{s("a\r\nb")})}\")", "4"],
    # byte_offset_of(決定2: 0 <= i <= scalar_count。i == scalar_count は全体のバイト長)
    "byte_offset_of head" => ["puts(oi(Std::Text.byte_offset_of(#{s('aé世😀')}, 0)))", "some:0"],
    "byte_offset_of after 2-byte" => ["puts(oi(Std::Text.byte_offset_of(#{s('aé世😀')}, 2)))", "some:3"],
    "byte_offset_of after 3-byte" => ["puts(oi(Std::Text.byte_offset_of(#{s('aé世😀')}, 3)))", "some:6"],
    "byte_offset_of end is the byte length" => ["puts(oi(Std::Text.byte_offset_of(#{s('aé世😀')}, 4)))", "some:10"],
    "byte_offset_of past the end is none" => ["puts(oi(Std::Text.byte_offset_of(#{s('aé世😀')}, 5)))", "none"],
    "byte_offset_of negative is none" => ["puts(oi(Std::Text.byte_offset_of(\"abc\", 0 - 1)))", "none"],
    "byte_offset_of on empty at 0" => ["puts(oi(Std::Text.byte_offset_of(\"\", 0)))", "some:0"],
    "byte_offset_of on empty at 1 is none" => ["puts(oi(Std::Text.byte_offset_of(\"\", 1)))", "none"],
    # substring(決定3: start と len はスカラー値単位。0 <= start、0 <= len、start + len <= scalar_count。範囲外は None)
    "substring middle" => ["puts(os(Std::Text.substring(#{s('aé世😀z')}, 1, 3)))", "some:é世😀"],
    "substring whole" => ["puts(os(Std::Text.substring(#{s('aé世')}, 0, 3)))", "some:aé世"],
    "substring zero length at end" => ["puts(os(Std::Text.substring(\"abc\", 3, 0)))", "some:"],
    "substring zero length at head" => ["puts(os(Std::Text.substring(\"abc\", 0, 0)))", "some:"],
    "substring of empty" => ["puts(os(Std::Text.substring(\"\", 0, 0)))", "some:"],
    "substring too long is none" => ["puts(os(Std::Text.substring(\"abc\", 1, 3)))", "none"],
    "substring start past end is none" => ["puts(os(Std::Text.substring(\"abc\", 4, 0)))", "none"],
    "substring negative start is none" => ["puts(os(Std::Text.substring(\"abc\", 0 - 1, 1)))", "none"],
    "substring negative len is none" => ["puts(os(Std::Text.substring(\"abc\", 1, 0 - 1)))", "none"],
    # char_at・scalar_at(決定4: 0 <= i < scalar_count。範囲外は None)
    "char_at ascii" => ["puts(os(Std::Text.char_at(\"abc\", 1)))", "some:b"],
    "char_at multibyte" => ["puts(os(Std::Text.char_at(#{s('aé世😀')}, 3)))", "some:😀"],
    "char_at at the length is none" => ["puts(os(Std::Text.char_at(\"abc\", 3)))", "none"],
    "char_at negative is none" => ["puts(os(Std::Text.char_at(\"abc\", 0 - 1)))", "none"],
    "char_at on empty is none" => ["puts(os(Std::Text.char_at(\"\", 0)))", "none"],
    "scalar_at value" => ["puts(oi(Std::Text.scalar_at(#{s('aé😀')}, 2)))", "some:128512"],
    "scalar_at out of range is none" => ["puts(oi(Std::Text.scalar_at(\"a\", 1)))", "none"],
    # split(決定5: 区切りは文字列。連続・先頭・末尾の区切りは空文字列を作る。空の s は [""]。空の sep はスカラー値ごと)
    "split basic" => ["puts(show_strs(Std::Text.split(\"a,b,c\", \",\")))", "3:[a][b][c]"],
    "split no separator found" => ["puts(show_strs(Std::Text.split(\"abc\", \",\")))", "1:[abc]"],
    "split keeps empty fields" => ["puts(show_strs(Std::Text.split(\",a,,b,\", \",\")))", "5:[][a][][b][]"],
    "split only a separator" => ["puts(show_strs(Std::Text.split(\",\", \",\")))", "2:[][]"],
    "split empty text" => ["puts(show_strs(Std::Text.split(\"\", \",\")))", "1:[]"],
    "split multi-char separator" => ["puts(show_strs(Std::Text.split(\"a::b::c\", \"::\")))", "3:[a][b][c]"],
    "split is not overlapping" => ["puts(show_strs(Std::Text.split(\"aaa\", \"aa\")))", "2:[][a]"],
    "split on multibyte separator" => ["puts(show_strs(Std::Text.split(#{s('あ、い、う')}, #{s('、')})))", "3:[あ][い][う]"],
    "split with empty separator splits scalars" => ["puts(show_strs(Std::Text.split(#{s('aé😀')}, \"\")))", "3:[a][é][😀]"],
    "split empty text with empty separator" => ["puts(show_strs(Std::Text.split(\"\", \"\")))", "0:"],
    "split on newline" => ["puts(show_strs(Std::Text.split(#{s("a\nb\n")}, #{s("\n")})))", "3:[a][b][]"],
    # join(決定6)
    "join basic" => ["puts(Std::Text.join([\"a\", \"b\", \"c\"], \", \"))", "a, b, c"],
    "join single" => ["puts(Std::Text.join([\"a\"], \", \"))", "a"],
    "join empty array" => ["puts(\"[\#{Std::Text.join(empty_strs(), \",\")}]\")", "[]"],
    "join with empty separator" => ["puts(Std::Text.join([\"a\", \"b\"], \"\"))", "ab"],
    "join keeps empty parts" => ["puts(Std::Text.join([\"\", \"x\", \"\"], \"-\"))", "-x-"],
    "join multibyte" => ["puts(Std::Text.join([#{s('あ')}, #{s('😀')}], #{s('・')}))", "あ・😀"],
    "join inverts split" => ["puts(Std::Text.join(Std::Text.split(\",a,,b,\", \",\"), \",\"))", ",a,,b,"],
    # 文字種判定(決定7: ASCII だけ。引数はスカラー値の Int)
    "is_space ascii" => ["puts(\"\#{b(Std::Text.is_space(32))}\#{b(Std::Text.is_space(9))}\#{b(Std::Text.is_space(10))}" \
                         "\#{b(Std::Text.is_space(13))}\#{b(Std::Text.is_space(11))}\#{b(Std::Text.is_space(12))}\")", "TTTTTT"],
    "is_space rejects non-space" => ["puts(\"\#{b(Std::Text.is_space(97))}\#{b(Std::Text.is_space(0))}\#{b(Std::Text.is_space(33))}\")",
                                     "FFF"],
    "is_space rejects non-ASCII space" => ["puts(\"\#{b(Std::Text.is_space(160))}\#{b(Std::Text.is_space(12288))}\")", "FF"],
    "is_digit bounds" => ["puts(\"\#{b(Std::Text.is_digit(47))}\#{b(Std::Text.is_digit(48))}\#{b(Std::Text.is_digit(57))}" \
                          "\#{b(Std::Text.is_digit(58))}\")", "FTTF"],
    "is_alpha bounds" => ["puts(\"\#{b(Std::Text.is_alpha(64))}\#{b(Std::Text.is_alpha(65))}\#{b(Std::Text.is_alpha(90))}" \
                          "\#{b(Std::Text.is_alpha(91))}\#{b(Std::Text.is_alpha(96))}\#{b(Std::Text.is_alpha(97))}" \
                          "\#{b(Std::Text.is_alpha(122))}\#{b(Std::Text.is_alpha(123))}\")", "FTTFFTTF"],
    "is_alpha rejects non-ASCII letters" => ["puts(\"\#{b(Std::Text.is_alpha(233))}\#{b(Std::Text.is_alpha(12354))}\")", "FF"],
    "is_alnum" => ["puts(\"\#{b(Std::Text.is_alnum(48))}\#{b(Std::Text.is_alnum(97))}\#{b(Std::Text.is_alnum(95))}" \
                   "\#{b(Std::Text.is_alnum(32))}\")", "TTFF"],
    "is_word includes underscore" => ["puts(\"\#{b(Std::Text.is_word(95))}\#{b(Std::Text.is_word(97))}\#{b(Std::Text.is_word(57))}" \
                                      "\#{b(Std::Text.is_word(45))}\#{b(Std::Text.is_word(32))}\")", "TTTFF"],
    "is_word rejects non-ASCII" => ["puts(\"\#{b(Std::Text.is_word(233))}\#{b(Std::Text.is_word(128512))}\")", "FF"],
    "is_word on a scalar_at result" => [<<~L, "some:T"],
      case Std::Text.scalar_at("a_", 1)
      in Some(c)
        puts("some:\#{b(Std::Text.is_word(c))}")
      in None
        puts("none")
      end
    L
    # 不正な UTF-8(決定8: Bytes 版は None。String は常に正しいので、不正は Bytes でだけ起こる)
    "scalar_count_bytes valid" => ["puts(oi(Std::Text.scalar_count_bytes(to_bytes(#{s('aé')}))))", "some:2"],
    "scalar_count_bytes empty" => ["puts(oi(Std::Text.scalar_count_bytes(empty_bytes())))", "some:0"],
    "scalar_count_bytes lone continuation byte" => ["puts(oi(Std::Text.scalar_count_bytes(bs([97, 128]))))", "none"],
    "scalar_count_bytes truncated sequence at the end" => ["puts(oi(Std::Text.scalar_count_bytes(bs([97, 227, 129]))))", "none"],
    "scalar_count_bytes surrogate (ED A0 80)" => ["puts(oi(Std::Text.scalar_count_bytes(bs([237, 160, 128]))))", "none"],
    "scalar_count_bytes overlong (C0 80)" => ["puts(oi(Std::Text.scalar_count_bytes(bs([192, 128]))))", "none"],
    "scalar_count_bytes beyond U+10FFFF (F4 90 80 80)" => ["puts(oi(Std::Text.scalar_count_bytes(bs([244, 144, 128, 128]))))", "none"],
    "byte_offset_of_bytes valid" => ["puts(oi(Std::Text.byte_offset_of_bytes(to_bytes(#{s('aé')}), 2)))", "some:3"],
    "byte_offset_of_bytes stops before an invalid byte" => ["puts(oi(Std::Text.byte_offset_of_bytes(bs([97, 255]), 1)))", "some:1"],
    "byte_offset_of_bytes reaching an invalid byte is none" => ["puts(oi(Std::Text.byte_offset_of_bytes(bs([97, 255]), 2)))", "none"]
  }.freeze
end

# rubocop:enable Metrics/ModuleLength, Layout/LineLength

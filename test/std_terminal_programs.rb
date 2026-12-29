# frozen_string_literal: true

# rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のケース表と Luma のソース

# Issue #96 の Std::Terminal(Luma製)のプログラム集。根拠: Issue #96 の受け入れ条件1〜5、ADR 0107(キー入力は Bytes、
# 画面出力は host_write + ANSI、不完全な UTF-8 と不正な UTF-8 の区別)、ADR 0123(暫定判断)。
# 値の期待は ECMA-48 / xterm の規則から手で導いた(ESC=27、`[`=91、`O`=79)。
module StdTerminalPrograms
  REQUIRES = %w[io bytes error memio terminal].map { |m| "require \"std/#{m}\"\n" }.join

  PRELUDE = <<~LUMA
    def key_name(k: Key): String
      case k
      in KeyChar(c)
        "char:\#{c}"
      in KeyCtrl(c)
        "ctrl:\#{c}"
      in KeyEnter
        "enter"
      in KeyBackspace
        "backspace"
      in KeyEsc
        "esc"
      in KeyUp
        "up"
      in KeyDown
        "down"
      in KeyRight
        "right"
      in KeyLeft
        "left"
      in KeyUnknown
        "unknown"
      end
    end

    def parse_name(r: KeyParse): String
      case r
      in KeyParsed(k, w)
        "\#{key_name(k)}/\#{w}"
      in KeyIncomplete
        "incomplete"
      in KeyInvalid(w)
        "invalid/\#{w}"
      end
    end

    def bs(xs: Array[Int]): Bytes
      Std::Bytes.from_array(xs)
    end

    def show(b: Bytes): String
      out = ""
      i = 0
      while i < Std::Bytes.length(b)
        if i > 0
          out = "\#{out},"
        end
        out = "\#{out}\#{Std::Bytes.get(b, i)}"
        i = i + 1
      end
      out
    end

    def parse(xs: Array[Int], eof: Bool): String
      parse_name(Std::Terminal.parse_key(bs(xs), 0, eof))
    end
  LUMA

  def self.program(body)
    "#{REQUIRES}\n#{PRELUDE}\ndef main: Unit\n#{body.lines.map { |l| "  #{l}" }.join}end\n"
  end

  def self.arr(*bytes) = "[#{bytes.join(', ')}]"

  # 名前 => [main の本体, 期待する標準出力]。節は Issue #96 の受け入れ条件の番号。
  OUTPUT = {
    # 条件1: カーソル移動(CUP は ESC [ row ; col H、1始まり)
    "cursor_to 3,5" => ["puts(show(Std::Terminal.cursor_to(3, 5)))", "27,91,51,59,53,72\n"],
    "cursor_to 1,1" => ["puts(show(Std::Terminal.cursor_to(1, 1)))", "27,91,49,59,49,72\n"],
    "cursor_to multi-digit" => ["puts(show(Std::Terminal.cursor_to(24, 80)))", "27,91,50,52,59,56,48,72\n"],
    "cursor_to clamps below 1" => ["puts(show(Std::Terminal.cursor_to(0, 0 - 3)))", "27,91,49,59,49,72\n"],
    "cursor_up 2" => ["puts(show(Std::Terminal.cursor_up(2)))", "27,91,50,65\n"],
    "cursor_down 12" => ["puts(show(Std::Terminal.cursor_down(12)))", "27,91,49,50,66\n"],
    "cursor_forward 1" => ["puts(show(Std::Terminal.cursor_forward(1)))", "27,91,49,67\n"],
    "cursor_back 3" => ["puts(show(Std::Terminal.cursor_back(3)))", "27,91,51,68\n"],
    "cursor move by 0 is empty (CSI 0 A would move 1)" => ["puts(show(Std::Terminal.cursor_up(0)))", "\n"],
    "cursor move by negative is empty" => ["puts(show(Std::Terminal.cursor_back(0 - 4)))", "\n"],
    # 条件1: 行消去・画面消去
    "clear_line" => ["puts(show(Std::Terminal.clear_line()))", "27,91,50,75\n"],
    "clear_to_line_end" => ["puts(show(Std::Terminal.clear_to_line_end()))", "27,91,75\n"],
    "clear_screen" => ["puts(show(Std::Terminal.clear_screen()))", "27,91,50,74\n"],
    # 条件1: 反転表示・カーソル表示切替
    "reverse_on" => ["puts(show(Std::Terminal.reverse_on()))", "27,91,55,109\n"],
    "reset_style" => ["puts(show(Std::Terminal.reset_style()))", "27,91,48,109\n"],
    "cursor_hide" => ["puts(show(Std::Terminal.cursor_hide()))", "27,91,63,50,53,108\n"],
    "cursor_show" => ["puts(show(Std::Terminal.cursor_show()))", "27,91,63,50,53,104\n"]
  }.freeze

  KEYS = {
    # 条件2: 文字(ASCII、多バイト UTF-8)
    "ascii a" => ["parse(#{arr(97)}, false)", "char:97/1"],
    "space" => ["parse(#{arr(32)}, false)", "char:32/1"],
    "tilde (last printable)" => ["parse(#{arr(126)}, false)", "char:126/1"],
    "2-byte e-acute" => ["parse(#{arr(0xC3, 0xA9)}, false)", "char:233/2"],
    "3-byte hiragana a" => ["parse(#{arr(0xE3, 0x81, 0x82)}, false)", "char:12354/3"],
    "4-byte emoji" => ["parse(#{arr(0xF0, 0x9F, 0x98, 0x80)}, false)", "char:128512/4"],
    # 条件2: Enter・Backspace・Esc
    "CR is enter" => ["parse(#{arr(13)}, false)", "enter/1"],
    "LF is enter (ADR 0123)" => ["parse(#{arr(10)}, false)", "enter/1"],
    "DEL is backspace" => ["parse(#{arr(127)}, false)", "backspace/1"],
    "BS is backspace (ADR 0123)" => ["parse(#{arr(8)}, false)", "backspace/1"],
    "lone ESC at end is incomplete" => ["parse(#{arr(27)}, false)", "incomplete"],
    "lone ESC after timeout is esc" => ["parse(#{arr(27)}, true)", "esc/1"],
    "ESC then control byte is esc, next key separate" => ["parse(#{arr(27, 13)}, false)", "esc/1"],
    # 条件2: 矢印(CSI と SS3 の両方)
    "up" => ["parse(#{arr(27, 91, 65)}, false)", "up/3"],
    "down" => ["parse(#{arr(27, 91, 66)}, false)", "down/3"],
    "right" => ["parse(#{arr(27, 91, 67)}, false)", "right/3"],
    "left" => ["parse(#{arr(27, 91, 68)}, false)", "left/3"],
    "up in application mode (SS3)" => ["parse(#{arr(27, 79, 65)}, false)", "up/3"],
    "left in application mode (SS3)" => ["parse(#{arr(27, 79, 68)}, false)", "left/3"],
    # 条件2: Ctrl+文字(小文字の符号 97〜122)
    "ctrl a" => ["parse(#{arr(1)}, false)", "ctrl:97/1"],
    "ctrl c" => ["parse(#{arr(3)}, false)", "ctrl:99/1"],
    "ctrl z" => ["parse(#{arr(26)}, false)", "ctrl:122/1"],
    "tab is ctrl i" => ["parse(#{arr(9)}, false)", "ctrl:105/1"],
    "NUL is unknown" => ["parse(#{arr(0)}, false)", "unknown/1"],
    "0x1c is unknown" => ["parse(#{arr(28)}, false)", "unknown/1"],
    # 条件2: 不明な列(解析できるが対応するキーが無い)
    "delete key (CSI 3 ~) is unknown with full width" => ["parse(#{arr(27, 91, 51, 126)}, false)", "unknown/4"],
    "CSI with parameters (shift-up 1;2A) is unknown" => ["parse(#{arr(27, 91, 49, 59, 50, 65)}, false)", "unknown/6"],
    "F1 (SS3 P) is unknown" => ["parse(#{arr(27, 79, 80)}, false)", "unknown/3"],
    "alt-x (ESC x) is unknown" => ["parse(#{arr(27, 120)}, false)", "unknown/2"],
    "only the first key is parsed" => ["parse(#{arr(97, 98)}, false)", "char:97/1"],
    "pos selects the start" => ["puts(parse_name(Std::Terminal.parse_key(bs(#{arr(97, 27, 91, 65)}), 1, false)))",
                                "up/3\n"],
    # 条件2・4: 部分入力(途中の ESC 列)
    "ESC [ is incomplete" => ["parse(#{arr(27, 91)}, false)", "incomplete"],
    "ESC O is incomplete" => ["parse(#{arr(27, 79)}, false)", "incomplete"],
    "ESC [ 1 ; is incomplete" => ["parse(#{arr(27, 91, 49, 59)}, false)", "incomplete"],
    "incomplete ESC [ at eof is unknown over the whole prefix" => ["parse(#{arr(27, 91, 49)}, true)", "unknown/3"],
    "pos at end of input is incomplete" => ["puts(parse_name(Std::Terminal.parse_key(bs(#{arr(97)}), 1, false)))",
                                            "incomplete\n"],
    "empty input at eof is incomplete" =>
      ['puts(parse_name(Std::Terminal.parse_key(Std::Bytes.slice(to_bytes("x"), 0, 0), 0, true)))', "incomplete\n"],
    # 条件2・4: 不完全な UTF-8(続きが来れば有効になる接頭辞)は incomplete
    "UTF-8 2-byte lead only" => ["parse(#{arr(0xC3)}, false)", "incomplete"],
    "UTF-8 3-byte lead only" => ["parse(#{arr(0xE3)}, false)", "incomplete"],
    "UTF-8 3-byte two of three" => ["parse(#{arr(0xE3, 0x81)}, false)", "incomplete"],
    "UTF-8 4-byte three of four" => ["parse(#{arr(0xF0, 0x9F, 0x98)}, false)", "incomplete"],
    "UTF-8 E0 A0 is a valid prefix" => ["parse(#{arr(0xE0, 0xA0)}, false)", "incomplete"],
    "UTF-8 F4 8F is a valid prefix" => ["parse(#{arr(0xF4, 0x8F)}, false)", "incomplete"],
    "incomplete UTF-8 at eof is invalid over the prefix" => ["parse(#{arr(0xE3, 0x81)}, true)", "invalid/2"],
    # 条件2・4: 不正な UTF-8 は invalid(読み飛ばす幅つき)。不完全とは別
    "stray continuation byte" => ["parse(#{arr(0x80)}, false)", "invalid/1"],
    "C0 (overlong lead)" => ["parse(#{arr(0xC0, 0x80)}, false)", "invalid/1"],
    "C1" => ["parse(#{arr(0xC1)}, false)", "invalid/1"],
    "F5 and above" => ["parse(#{arr(0xF5)}, false)", "invalid/1"],
    "FF" => ["parse(#{arr(0xFF)}, false)", "invalid/1"],
    "2-byte lead then non-continuation" => ["parse(#{arr(0xC3, 0x41)}, false)", "invalid/1"],
    "3-byte overlong E0 80" => ["parse(#{arr(0xE0, 0x80)}, false)", "invalid/1"],
    "surrogate ED A0" => ["parse(#{arr(0xED, 0xA0)}, false)", "invalid/1"],
    "over U+10FFFF (F4 90)" => ["parse(#{arr(0xF4, 0x90)}, false)", "invalid/1"],
    "4-byte overlong F0 80" => ["parse(#{arr(0xF0, 0x80)}, false)", "invalid/1"],
    "3rd byte of 3-byte wrong" => ["parse(#{arr(0xE3, 0x81, 0x41)}, false)", "invalid/1"],
    # 条件4: 不正な CSI(最終バイトの前に制御バイト)は invalid(ESC [ の幅)
    "CSI broken by a control byte" => ["parse(#{arr(27, 91, 49, 13)}, false)", "invalid/3"],
    "SS3 followed by a control byte" => ["parse(#{arr(27, 79, 13)}, false)", "invalid/2"]
  }.freeze

  # 条件3: Reader/Writer 越しの読み書き(偽 I/O = Std::Mem)。read_key は pending に未消費バイトを持つ。
  READ_PRELUDE = <<~LUMA
    def read_name(r: Result[Option[Key], IoError]): String
      case r
      in Ok(o)
        case o
        in Some(k)
          key_name(k)
        in None
          "eof"
        end
      in Err(e)
        "err:\#{e.message}"
      end
    end
  LUMA

  def self.read_program(data, chunk, calls, fail_at: "0 - 1")
    body = <<~LUMA
      r = Std::Mem.reader(bs(#{arr(*data)}), #{chunk}, #{fail_at})
      pending: Array[Int] = []
      i = 0
      while i < #{calls}
        puts(read_name(Std::Terminal.read_key[MemReader](r, pending)))
        i = i + 1
      end
    LUMA
    program(body).sub("def main", "#{READ_PRELUDE}\ndef main")
  end

  READS = {
    "one byte at a time, arrow assembled across reads" => [read_program([27, 91, 65, 97], 1, 3), "up\nchar:97\neof\n"],
    "whole input in one read, keys in order" => [read_program([97, 27, 91, 66, 13], 64, 4),
                                                 "char:97\ndown\nenter\neof\n"],
    "UTF-8 split across reads" => [read_program([0xE3, 0x81, 0x82], 1, 2), "char:12354\neof\n"],
    "eof in the middle of an ESC sequence" => [read_program([27, 91], 1, 2), "unknown\neof\n"],
    "eof after a lone ESC is esc" => [read_program([27], 1, 2), "esc\neof\n"],
    "eof in the middle of UTF-8 is an InvalidData error" =>
      [read_program([0xE3, 0x81], 1, 2), "err:invalid UTF-8 in key input\neof\n"],
    "invalid UTF-8 is an error and the bad byte is skipped" =>
      [read_program([0x80, 97], 8, 2), "err:invalid UTF-8 in key input\nchar:97\n"],
    "reader failure is propagated" => [read_program([97, 98], 1, 2, fail_at: "1"), "char:97\nerr:read failed\n"]
  }.freeze

  # 条件3: 偽 Writer への書込み(部分 write を反復し、失敗を値で返す)
  WRITES = {
    "partial writes are repeated until all bytes are written" =>
      [program(<<~LUMA), "27,91,51,59,53,72\n3\n"],
        w = Std::Mem.writer(2, 0 - 1)
        case Std::Terminal.write_all[MemWriter](w, Std::Terminal.cursor_to(3, 5))
        in Ok(_)
          puts(show(Std::Mem.contents(w)))
        in Err(_)
          puts("err")
        end
        puts("\#{Std::Mem.calls(w)}")
      LUMA
    "writer failure is a value" =>
      [program(<<~LUMA), "err:write failed\n"]
        w = Std::Mem.writer(8, 0)
        case Std::Terminal.write_all[MemWriter](w, Std::Terminal.clear_screen())
        in Ok(_)
          puts("ok")
        in Err(e)
          puts("err:\#{e.message}")
        end
      LUMA
  }.freeze

  # 条件2: ESC 単独の確定(host_poll が時間切れのとき、呼出し側が pending を確定させる。ADR 0123)
  TIMEOUTS = {
    "lone ESC becomes esc" => ["[27]", "esc\n\n"],
    "ESC [ 1 becomes unknown and is consumed" => ["[27, 91, 49]", "unknown\n\n"],
    "empty pending is eof-like none" => ["[]", "eof\n\n"],
    "UTF-8 prefix becomes an InvalidData error and is consumed" =>
      ["[227, 129]", "err:invalid UTF-8 in key input\n\n"],
    "only the first key is taken" => ["[27, 13, 97]", "esc\n13,97\n"]
  }.freeze

  def self.timeout_program(pending)
    body = <<~LUMA
      pending: Array[Int] = #{pending}
      puts(read_name(Std::Terminal.take_timeout(pending)))
      puts(show(bs(pending)))
    LUMA
    program(body).sub("def main", "#{READ_PRELUDE}\ndef main")
  end
end
# rubocop:enable Metrics/ModuleLength

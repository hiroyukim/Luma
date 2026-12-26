# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"
require "json"

# Issue #65(SH2): LexerをLumaで書いた C1(compiler/main.lm の .lbc)の `tokens`・`tokens --json` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 7節 SH2(`tokens --json`・診断・Spanが一致、Spanは UTF-8 バイト位置)、4節、Issue #65 の受け入れ条件。
# 仕様の期待値(リテラル)と、C0 との一致(差分テスト基盤、ADR 0076)の両方で検査する。すべて別プロセス(--disable-gems)。
class SH2LexerCLITest < Minitest::Test
  include LumaTestHelper

  include SH2LexerHelpers

  # --- 受け入れ条件: トークン・Span・NEWLINE・演算子・キーワード(仕様から決めた期待値。C0の出力ではなく手で決めた値) ---

  # 3.2節: 半開区間のバイト位置と1始まりの行・列、EOF は本文の長さの空区間。
  def test_simple_assignment_has_half_open_byte_spans
    out, err, code = c1_on("x = 1")
    assert_equal [<<~TEXT, "", 0], [out, err, code]
      IDENTIFIER 1:1 [0,1) "x"
      ASSIGN    1:3 [2,3) "="
      INTEGER   1:5 [4,5) "1"
      EOF       1:6 [5,5) ""
    TEXT
  end

  # 3.2節: NEWLINE は保持される。CRLF は2バイトで1つ。コメントは捨てるが、行末の改行は残す。
  def test_newline_is_kept_and_crlf_is_one_token
    out, = c1_on("a # c\r\nb\n")
    assert_equal <<~TEXT, out
      IDENTIFIER 1:1 [0,1) "a"
      NEWLINE   1:6 [5,7) "\\r\\n"
      IDENTIFIER 2:1 [7,8) "b"
      NEWLINE   2:2 [8,9) "\\n"
      EOF       3:1 [9,9) ""
    TEXT
  end

  # 3.2節: セミコロンはトークン。キーワードは完全一致のときだけ(`defx` は識別子)。
  def test_semicolon_and_keywords
    out, = c1_on("def defx; end")
    assert_equal %w[DEF IDENTIFIER SEMICOLON END EOF], types_of(out)
  end

  # 3.2節・CLAUDE.md 6節: 列はUnicodeスカラー値、Spanはバイト。「あ」は3バイト、絵文字は4バイトで列は1。
  def test_columns_are_scalars_and_spans_are_bytes
    out, = c1_on("\"あ😀\" x")
    assert_equal <<~TEXT, out
      STRING_BEGIN 1:1 [0,1) "\\""
      STRING_TEXT 1:2 [1,8) "あ😀"
      STRING_END 1:4 [8,9) "\\""
      IDENTIFIER 1:6 [10,11) "x"
      EOF       1:7 [11,11) ""
    TEXT
  end

  # 3.1節: 整数は任意精度。符号は別トークン。大きな値も、字句としては桁の並びのまま(丸めない)。
  def test_huge_integer_is_kept_verbatim
    out, = c1_on("-#{D::BIG_INT}")
    assert_equal %w[MINUS INTEGER EOF], types_of(out)
    assert_includes out, "[1,#{1 + D::BIG_INT.size}) \"#{D::BIG_INT}\""
  end

  # 3.6節: 文字列と補間。エスケープは検証だけで、字句は元の文字のまま。
  def test_string_with_escape_and_interpolation
    out, = c1_on("\"a\\n\#{x}\"")
    assert_equal %w[STRING_BEGIN STRING_TEXT INTERP_BEGIN IDENTIFIER INTERP_END STRING_END EOF], types_of(out)
    assert_includes out, 'STRING_TEXT 1:2 [1,4) "a\\\\n"'
    assert_includes out, 'INTERP_BEGIN 1:5 [4,6) "\\#{"'
  end

  # --json: 型は小文字の名前。キーは type, lexeme, span(source_id, start_byte, end_byte), line, column の順。
  def test_json_shape_and_key_order
    out, err, code = c1_on("a\n", "tokens", "--json")
    assert_equal ["", 0], [err, code]
    first = JSON.parse(out).first
    assert_equal %w[type lexeme span line column], first.keys
    assert_equal %w[source_id start_byte end_byte], first["span"].keys
    assert_equal ["identifier", "a", 1, 1], [first["type"], first["lexeme"], first["line"], first["column"]]
    assert out.end_with?("]\n"), "JSON の後ろに改行は1つ(C0の puts と同じ)"
  end

  # --- 受け入れ条件: 字句エラーの診断(code・位置・メッセージ・終了コード2) ---

  def test_lexical_error_messages_and_exit_code
    [["x = 1 @ 2", "in.lm:1:7: error[LUMA-L002]: unexpected character \"@\"\n"],
     ["a\rb", "in.lm:1:2: error[LUMA-L002]: unexpected character \"\\r\"\n"],
     ["s = \"abc", "in.lm:1:5: error[LUMA-L003]: unterminated string literal\n"],
     ["s = \"a\\q\"", "in.lm:1:7: error[LUMA-L004]: invalid escape sequence in string literal\n"],
     ["x = \xFF".b, "in.lm:1:5: error[LUMA-L001]: invalid UTF-8 byte sequence\n"]].each do |text, expected|
      [["tokens"], ["tokens", "--json"]].each do |mode|
        assert_equal ["", expected, 2], c1_on(text, *mode), "#{text.inspect} #{mode.inspect}"
      end
    end
  end

  # 診断の code・行・列は、境界入力ごとに手で決めた期待値(EXPECTED)と一致する。通る入力は終了コード0で stderr が空。
  def test_every_edge_input_has_the_expected_diagnostic_or_succeeds
    results = H.parallel_map(D::SOURCES.to_a) { |name, text| [name, *c1_on(text)] }
    results.each do |name, out, err, code|
      expected = D::EXPECTED[name]
      if expected
        assert_equal ["", 2], [out, code], name
        assert_match(/\Ain\.lm:#{expected[1]}:#{expected[2]}: error\[#{expected[0]}\]: /, err, name)
      else
        assert_equal [0, ""], [code, err], name
        assert_match(/^EOF /, out.lines.last, name)
      end
    end
  end
end

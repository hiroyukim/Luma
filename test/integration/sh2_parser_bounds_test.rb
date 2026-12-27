# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"
require "diff_parser_inputs"
require "json"

# Issue #83(SH2): C1 の Parser(compiler/parser.lm・ast.lm・ast_print.lm)の、境界つき型パラメータ `[T: Iface]`。
# 根拠: docs/adr/0080(境界の構文)、docs/adr/0085(AST の形・診断 P008・P009・enum の P002・`ast` の `Def(f, T: Shape, ...)`・
# `--json` の `bounds`)、docs/spec/self_hosting.md 7節 SH2。期待値は ADR 0085 の記述から手で決めた値。C0 との全件比較は
# sh2_parser_corpus_test.rb(DiffParserInputs::BOUNDS を含む)と、ここの C0 との直接比較。
class SH2ParserBoundsTest < Minitest::Test
  include LumaTestHelper
  include SH2LexerHelpers

  P = DiffParserInputs
  H = DiffHarness

  # ADR 0085 決定2: `ast` は `Def(f, T: Shape, ...)`(境界の無い型パラメータは名前だけ)
  TEXT_CASES = {
    "bound_single" => "Program(Def(f, T: Shape, [Param(x, T)], Int, Block(Int(1))))",
    "bound_two" =>
      "Program(Def(copy, R: Reader, W: Writer, [Param(r, R), Param(w, W)], Int, Block(Int(1))))",
    "bound_unbounded_first" => "Program(Def(g, U, T: Shape, [Param(x, T), Param(y, U)], Int, Block(Int(1))))",
    "bound_multiline" => "Program(Def(f, T: Shape, [Param(x, T)], Int, Block(Int(1))))"
  }.freeze

  # C1 と C0 の結果は、入力×形態ごとに1回だけ(並列)動かして覚える。各テストは覚えた結果を読む(実行時間のため)。
  MODES = [["ast"], ["ast", "--json"]].freeze

  def self.results
    @results ||= begin
      jobs = P::BOUNDS.keys.product(MODES)
      jobs.each_slice((jobs.size / 6.0).ceil).map do |slice|
        Thread.new { slice.to_h { |name, mode| [[name, mode], [run_c0(P::SOURCES.fetch(name), mode), run_c1(name, mode)]] } }
      end.map(&:value).reduce(:merge)
    end
  end

  def self.run_c0(text, mode) = in_tmp(text) { |path| H::Runners.c0.call(mode, path) }

  def self.run_c1(name, mode)
    lbc
    in_tmp(P::SOURCES.fetch(name)) { |path| H::Runners.c1(lbc).call(mode, path) }
  end

  def self.in_tmp(text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "in.lm")
      File.binwrite(path, text)
      out, err, code = yield path
      [out, err.gsub(path, "in.lm"), code]
    end
  end

  def c1(name, *mode) = self.class.results.fetch([name, mode]).last

  TEXT_CASES.each do |name, expected|
    define_method("test_ast_text_#{name}") do
      assert_equal ["#{expected}\n", "", 0], c1(name, "ast")
    end
  end

  def def_node(name)
    out, err, code = c1(name, "ast", "--json")
    assert_equal ["", 0], [err, code]
    JSON.parse(out).fetch("children").first
  end

  # ADR 0085 決定2: `--json` は境界があるときだけ `bounds: {"T": "Iface"}`(境界の無い型パラメータは載せない)。
  # 子ノードは、境界の TypeRef、Param、戻り型、本体の順(ソース上の順)。bounds は value の後、name の前。
  def test_json_bounds_object_and_child_order
    node = def_node("bound_unbounded_first")
    assert_equal({ "T" => "Shape" }, node.fetch("bounds"))
    assert_equal %w[type span line column bounds name children], node.keys
    types = node.fetch("children").map { |c| c.fetch("type") }
    assert_equal %w[TypeRef Param Param TypeRef Block], types
    assert_equal "Shape", node.fetch("children").first.fetch("name")
  end

  def test_json_bounds_two_in_declaration_order
    assert_equal({ "R" => "Reader", "W" => "Writer" }, def_node("bound_two").fetch("bounds"))
  end

  # 境界の TypeRef の Span は、境界の名前の範囲(UTF-8 のバイト位置、半開区間)。`def f[T: Shape]` は 9..14
  def test_json_bound_type_ref_span
    span = def_node("bound_single").fetch("children").first.fetch("span")
    assert_equal [9, 14], [span.fetch("start_byte"), span.fetch("end_byte")]
  end

  # ADR 0085 決定2: 境界が無いなら `bounds` を出さず、出力は変えない(境界なしの C0 との一致は sh2_parser_corpus_test.rb の def_generic 等)。
  def test_json_without_bounds_has_no_bounds_key
    out, = c1_on("def id[T](x: T): T\n  x\nend\n", "ast", "--json")
    refute_includes out, "bounds"
  end

  # ADR 0085 決定3・4・5: 診断の code と位置(行:列)。位置は diff_parser_inputs.rb の手で決めた期待値
  P::EXPECTED_ERRORS.slice(*P::BOUNDS.keys).each do |name, (diag_code, position)|
    define_method("test_diagnostic_#{name}") do
      out, err, code = c1(name, "ast")
      assert_equal ["", 2], [out, code]
      assert_match(/\Ain\.lm:#{position}: error\[#{diag_code}\]: /, err)
    end
  end

  # 受け入れ条件: 全入力で C0 と、stdout・stderr(文言を含む)・終了コードがバイト一致(ast と ast --json)
  P::BOUNDS.each_key do |name|
    define_method("test_c0_and_c1_agree_#{name}") do
      MODES.each do |mode|
        c0, c1 = self.class.results.fetch([name, mode])
        assert_equal c0, c1, "#{name} #{mode.join(' ')}"
      end
    end
  end
end

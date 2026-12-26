# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"

# Issue #66(SH2): C1 の `ast`・`ast --json` が、範囲内の入力で C0 とバイト一致する(stdout・stderr・終了コード)。
# 入力は examples 全件、構文エラー入力、生成入力(固定seed)、UTF-8多バイト、CRLF、Parser の境界入力。範囲外の入力は、C1 が
# 「未対応」と明示して非0で終わること(範囲外として数える)。根拠: docs/spec/self_hosting.md 7節 SH2・8節、Issue #66、ADR 0083。
class SH2ParserCorpusTest < Minitest::Test
  include LumaTestHelper
  include SH2LexerHelpers

  def self.corpus = @corpus ||= H::Corpus.parser(root: LumaTestHelper::ROOT)

  def self.report
    @report ||= H.compare(corpus, c0: H::Runners.c0, c1: H::Runners.c1(lbc))
  end

  def report = self.class.report

  def corpus = self.class.corpus

  # 受け入れ条件4: 4形態すべて、全入力が「一致」または「範囲外(未対応と明示)」。範囲内の未対応・不一致・読込み失敗は0。
  def test_every_input_matches_c0_or_is_explicitly_out_of_scope
    assert_equal corpus.size * H::MODES.size, report.results.size
    %i[mismatch unsupported load_failure].each { |status| assert_equal 0, report.count(status), report.to_s }
    assert_predicate report, :ok?, report.to_s
  end

  # 範囲外は ast 系だけ(tokens 系は常に一致)。範囲外が多すぎないこと(範囲内の examples が一致していること)も見る。
  def test_out_of_scope_results_are_only_ast_modes
    odd = report.results.select { |r| r.status == :out_of_scope && r.mode.first != "ast" }
    assert_empty(odd.map { |r| [r.input.name, r.mode] })
    assert_operator report.count(:match), :>, report.count(:out_of_scope)
  end

  # 範囲内と宣言した examples(Parser 前半だけで読める)が、実際に ast で一致している。
  def test_in_scope_examples_match_in_ast_modes
    names = %w[examples/arithmetic.lm examples/functions.lm examples/strings.lm examples/mir.lm examples/opt.lm
               examples/arrays.lm examples/egraph.lm examples/mir_array.lm]
    names.each do |n|
      rs = report.results.select { |r| r.input.name == n && r.mode.first == "ast" }
      assert_equal 2, rs.size, n
      assert(rs.all? { |r| r.status == :match }, "#{n}: #{rs.map(&:status)}")
    end
  end

  # 検査の対象が空でない: examples 全件・Parser の境界入力・範囲外入力・生成入力・診断入力が入っている。
  def test_corpus_covers_every_kind
    names = corpus.map(&:name)
    Dir.glob("examples/**/*.lm", base: LumaTestHelper::ROOT).each { |e| assert_includes names, e }
    DiffParserInputs::SOURCES.each_key { |k| assert_includes names, "parser/#{k}.lm" }
    DiffParserInputs::UNSUPPORTED.each_key { |k| assert_includes names, "parser/unsupported/#{k}.lm" }
    assert_operator corpus.count { |i| i.kind == :generated }, :>=, 10
    assert_operator corpus.count { |i| i.kind == :error }, :>=, 4
  end

  # 範囲外の入力はすべて範囲外と判定され、C1 は実際に「未対応」で終わる(「一致」でも成り立つ入力は除く)。
  def test_unsupported_inputs_are_labeled_out_of_scope_and_refused
    unsup = corpus.select { |i| i.kind == :parser_unsupported }
    assert_equal DiffParserInputs::UNSUPPORTED.size, unsup.size
    assert(unsup.all? { |i| i.scope == :out })
    refused = report.results.select { |r| r.input.kind == :parser_unsupported && r.mode.first == "ast" }
    assert_equal [:out_of_scope], refused.map(&:status).uniq
  end

  # 範囲内の入力に「範囲外」の印が付いていない(付くと、未対応を許してしまう)。Parser の境界入力は全件が範囲内。
  def test_parser_edge_inputs_are_in_scope
    edges = corpus.select { |i| i.kind == :parser_edge }
    assert_equal DiffParserInputs::SOURCES.size, edges.size
    assert(edges.all? { |i| i.scope == :in }, edges.reject { |i| i.scope == :in }.map(&:name).inspect)
  end
end

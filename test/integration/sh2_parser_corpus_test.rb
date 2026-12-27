# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"

# Issue #66(SH2): C1 の `ast`・`ast --json` が、全入力で C0 とバイト一致する(stdout・stderr・終了コード)。
# 入力は examples 全件、構文エラー入力、生成入力(固定seed)、UTF-8多バイト、CRLF、Parser の境界入力(前半・後半)。Parser 後半(ADR 0084)で
# 範囲外の構文は無くなった(前半では C1 が「未対応」と明示して非0で終わり、範囲外として数えていた)。
# 根拠: docs/spec/self_hosting.md 7節 SH2・8節、Issue #66、ADR 0083・0084。
class SH2ParserCorpusTest < Minitest::Test
  include LumaTestHelper
  include SH2LexerHelpers

  parallelize_me! # 別プロセスの待ちが主なので、テスト同士も重ねる(子プロセスの同時数は DiffHarness::PROCESS_SLOTS が止める)

  def self.corpus = H::Memo.fetch([:parser_corpus]) { H::Corpus.parser(root: LumaTestHelper::ROOT) }

  # Lexer のコーパスと同じ入力は ast 系の2形態だけ(tokens 系は Lexer のコーパスが4形態で比べる)。Parser にしか無い入力は4形態(Issue #84、ADR 0090)。
  def self.shared
    H::Memo.fetch([:parser_shared]) { H::Corpus.shared_with_lexer(corpus, H::Corpus.lexer(root: LumaTestHelper::ROOT)) }
  end

  def self.modes = ->(input) { H::Corpus.parser_modes(input, shared) }

  def self.expected_runs = corpus.sum { |i| modes.call(i).size }

  def self.report
    H::Memo.fetch([:parser_report, self]) { H.compare(corpus, c0: H::Runners.shared_c0, c1: H::Runners.c1(lbc), modes: modes) }
  end

  def report = self.class.report

  def corpus = self.class.corpus

  # 受け入れ条件4: 4形態すべて、全入力が「一致」。未対応・範囲外・不一致・読込み失敗は0(後半の移植で、範囲外の構文は無くなった)。
  def test_every_input_matches_c0
    assert_equal self.class.expected_runs, report.results.size
    assert_operator self.class.shared.size, :>=, 43 # examples 28・生成 10・診断 5
    assert_equal report.results.size, report.count(:match), report.to_s
    assert_predicate report, :ok?, report.to_s
  end

  # `examples/` の全件が、ast・ast --json の両方で一致している(前半では範囲内の8件だけだった。後半で全 examples)。
  def test_every_example_matches_in_ast_modes
    names = Dir.glob("examples/**/*.lm", base: LumaTestHelper::ROOT)
    assert_operator names.size, :>=, 28
    names.each do |n|
      rs = report.results.select { |r| r.input.name == n && r.mode.first == "ast" }
      assert_equal 2, rs.size, n
      assert(rs.all? { |r| r.status == :match }, "#{n}: #{rs.map(&:status)}")
    end
  end

  # 検査の対象が空でない: examples 全件・Parser の境界入力(後半を含む)・生成入力・診断入力が入っている。
  def test_corpus_covers_every_kind
    names = corpus.map(&:name)
    Dir.glob("examples/**/*.lm", base: LumaTestHelper::ROOT).each { |e| assert_includes names, e }
    DiffParserInputs::SOURCES.each_key { |k| assert_includes names, "parser/#{k}.lm" }
    DiffParserInputs::BACK_HALF.each_key { |k| assert_includes names, "parser/#{k}.lm" }
    assert_operator corpus.count { |i| i.kind == :generated }, :>=, 10
    assert_operator corpus.count { |i| i.kind == :error }, :>=, 4
  end

  # 前半の「範囲外」の入力は、後半の移植で範囲内の境界入力(BACK_HALF)へ移った。未対応と明示する構文は今は無く、全入力が範囲内。
  def test_no_input_is_out_of_scope_any_more
    assert_empty DiffParserInputs::UNSUPPORTED
    assert(corpus.none? { |i| i.scope == :out }, corpus.select { |i| i.scope == :out }.map(&:name).inspect)
    assert(corpus.none? { |i| i.kind == :parser_unsupported })
  end

  # 後半の構文(struct・enum・case 等)を含む入力が、コーパスに実際に入っている(空の検査にしない)。
  def test_back_half_constructs_are_in_the_corpus
    text = corpus.select { |i| %i[parser_edge example].include?(i.kind) }.map { |i| File.binread(i.path) }.join("\n")
    %w[struct enum module require interface impl case defer do].each { |kw| assert_match(/\b#{kw}\b/, text, kw) }
    assert_match(/::/, text)
    assert_match(/\.new\(/, text)
  end

  # 範囲内の入力に「範囲外」の印が付いていない(付くと、未対応を許してしまう)。Parser の境界入力は全件が範囲内。
  def test_parser_edge_inputs_are_in_scope
    edges = corpus.select { |i| i.kind == :parser_edge }
    assert_equal DiffParserInputs::SOURCES.size, edges.size
    assert(edges.all? { |i| i.scope == :in }, edges.reject { |i| i.scope == :in }.map(&:name).inspect)
  end
end

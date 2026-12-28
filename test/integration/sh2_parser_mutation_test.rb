# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"

# Issue #66・#64 受け入れ条件4: C1 の Parser(parser.lm・ast.lm・ast_print.lm)へわざと誤りを入れると、差分テストが失敗(不一致)する。
# 根拠: docs/spec/self_hosting.md 8節(変異テスト)、ADR 0076 決定8・ADR 0083。検出の定義は「基準が全件一致で、不一致が増えた」こと。
# Parser の変異は tokens の出力に出ないので、ast・ast --json の2形態で比べる。
class SH2ParserMutationTest < Minitest::Test
  include LumaTestHelper

  parallelize_me! # 別プロセスの待ちが主なので、変異ごとのテストも重ねる(子プロセスの同時数は DiffHarness::PROCESS_SLOTS が止める)

  H = DiffHarness
  COMPILER = File.join(ROOT, "compiler")
  SUITES = %i[parser parser_back].freeze
  MUTATIONS = H::Mutation::CATALOG.select { |m| SUITES.include?(m.suite) }

  # 前半の変異は前半の境界入力、後半の変異(ADR 0084)は後半の境界入力で比べる(変異ごとにC1を作り直すので、入力を小さく保つ)。
  def self.corpus(suite)
    H::Memo.fetch([:parser_mutation_corpus, suite]) { H::Corpus.parser_mutation(root: ROOT, back: suite == :parser_back) }
  end

  def self.c0 = H::Runners.shared_c0

  # 変異ごとに .lbc が違うので、使い終えたら常駐の C1 を終わらせ、.lbc の置き場所も消す(Issue #87)。
  def self.with_c1(dir)
    Dir.mktmpdir("luma-parmut") do |out|
      lbc = H::C1Build.build(dir, File.join(out, "c1.lbc"))
      yield lbc
    ensure
      H::C1Pool.release(lbc) if lbc
    end
  end

  def self.run_with(dir, suite)
    with_c1(dir) { |lbc| H.compare(corpus(suite), c0: c0, c1: H::Runners.c1(lbc), modes: H::AST_MODES) }
  end

  # 検出は「基準が全件一致で、不一致が増えた」(定義は変えない)。手がかりの入力を先に比べ、検出できなければ全入力へ広げる
  # (Issue #84、ADR 0090。DiffHarness::Mutation.detect)。
  def self.detect(mutation, dir)
    suite = mutation.suite
    with_c1(dir) do |lbc|
      # 変異どうしを並列に走らせるので、1つの変異の中は順に比べる(不一致で打ち切れる。常駐の C1 も1つでよい)。
      H::Mutation.detect(corpus(suite), DiffMutationHints.for(mutation.name), baseline: baseline(suite), c0: c0,
                                                                              c1: H::Runners.c1(lbc, workers: 1),
                                                                              modes: H::AST_MODES, jobs: 1)
    end
  end

  def self.baseline(suite) = H::Memo.fetch([:parser_mutation_baseline, suite]) { run_with(COMPILER, suite) }

  # 検査の土台: 変異前は、全入力・ast 系2形態が「一致」か「範囲外」(0件・範囲内の未対応を成功にしない)。
  def test_baseline_matches_c0_on_every_input
    SUITES.each do |suite|
      baseline = self.class.baseline(suite)
      assert_equal self.class.corpus(suite).size * H::AST_MODES.size, baseline.results.size
      assert_predicate baseline, :ok?, baseline.to_s
      assert_operator baseline.count(:match), :>, 20
      assert_equal baseline.results.size, baseline.count(:match), baseline.to_s
    end
  end

  # 登録簿は、結合・優先順位・単項・非結合・Span・文字列・型・整数・診断・出力の形と、後半の構文(構造体・列挙型・case・do ブロック・修飾名・モジュール・require・impl・defer)を覆う。
  def test_catalog_covers_the_required_kinds
    names = MUTATIONS.map(&:name)
    assert_operator names.size, :>=, 30
    assert_equal names.uniq, names
    %w[binary-left-assoc-becomes-right binary-sub-parsed-as-add unary-minus-as-plus non-associative-chain-allowed
       span-join-uses-first-end paren-span-excludes-parens empty-block-span-ends-at-terminator-end
       string-escape-n-not-decoded diagnostic-code-p003-as-p001
       json-line-column-swapped json-int-value-as-number
       struct-new-span-ends-at-name enum-type-params-dropped case-else-arm-gets-a-pattern
       case-underscore-pattern-allowed
       case-paren-span-not-rewrapped do-block-params-dropped call-block-span-ignored qualified-name-joined-with-dot
       qualified-space-before-colons-allowed require-interpolation-allowed defer-without-do-accepted
       json-enum-params-missing].each { |n| assert_includes names, n }
  end

  MUTATIONS.each do |mutation|
    define_method("test_mutation_#{mutation.name.tr('-', '_')}_is_detected") do
      Dir.mktmpdir do |dir|
        mutation.apply(COMPILER, dir)
        detection = self.class.detect(mutation, dir)
        mutated = detection.report
        assert detection.detected, "未検出: #{mutation.name}\n#{mutated}"
        assert_operator mutated.count(:mismatch), :>, 0
        assert_equal 0, mutated.count(:load_failure), mutated.to_s
      end
    end
  end

  def test_registered_mutations_apply_to_current_sources
    MUTATIONS.each { |m| Dir.mktmpdir { |dir| m.apply(COMPILER, dir) } }
  end
end

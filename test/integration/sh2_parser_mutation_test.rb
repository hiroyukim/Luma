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

  H = DiffHarness
  COMPILER = File.join(ROOT, "compiler")
  MUTATIONS = H::Mutation::CATALOG.select { |m| m.suite == :parser }

  def self.corpus = @corpus ||= H::Corpus.parser_mutation(root: ROOT)

  def self.c0 = @c0 ||= H::Runners.memoize(H::Runners.c0)

  def self.run_with(dir)
    lbc = H::C1Build.build(dir, File.join(Dir.mktmpdir, "c1.lbc"))
    H.compare(corpus, c0: c0, c1: H::Runners.c1(lbc), modes: H::AST_MODES)
  end

  def self.baseline = @baseline ||= run_with(COMPILER)

  # 検査の土台: 変異前は、全入力・ast 系2形態が「一致」か「範囲外」(0件・範囲内の未対応を成功にしない)。
  def test_baseline_matches_c0_on_every_input
    assert_equal self.class.corpus.size * H::AST_MODES.size, self.class.baseline.results.size
    assert_predicate self.class.baseline, :ok?, self.class.baseline.to_s
    assert_operator self.class.baseline.count(:match), :>, 40
  end

  # 登録簿は、結合・優先順位・単項・非結合・Span・文字列・型・整数・診断・範囲外の扱い・出力の形を覆う。
  def test_catalog_covers_the_required_kinds
    names = MUTATIONS.map(&:name)
    assert_operator names.size, :>=, 15
    assert_equal names.uniq, names
    %w[binary-left-assoc-becomes-right binary-sub-parsed-as-add unary-minus-as-plus non-associative-chain-allowed
       span-join-uses-first-end paren-span-excludes-parens empty-block-span-ends-at-terminator-end
       string-escape-n-not-decoded diagnostic-code-p003-as-p001 case-reports-syntax-error-not-unsupported
       json-line-column-swapped json-int-value-as-number].each { |n| assert_includes names, n }
  end

  MUTATIONS.each do |mutation|
    define_method("test_mutation_#{mutation.name.tr('-', '_')}_is_detected") do
      Dir.mktmpdir do |dir|
        mutation.apply(COMPILER, dir)
        mutated = self.class.run_with(dir)
        assert H::Mutation.detected?(baseline: self.class.baseline, mutated: mutated),
               "未検出: #{mutation.name}\n#{mutated}"
        assert_operator mutated.count(:mismatch), :>, 0
        assert_equal 0, mutated.count(:load_failure), mutated.to_s
      end
    end
  end

  def test_registered_mutations_apply_to_current_sources
    MUTATIONS.each { |m| Dir.mktmpdir { |dir| m.apply(COMPILER, dir) } }
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"

# Issue #64 受け入れ条件4・Issue #65: C1 の Lexer にわざと誤りを入れると、差分テスト(C0 との比較)が失敗(不一致)する。
# 根拠: docs/spec/self_hosting.md 8節(変異テスト)、ADR 0076 決定8。基準は全件一致、検出の定義は「不一致が増えた」こと
# (未対応・読込み失敗で落ちただけでは検出としない)。C0 の結果は変異で変わらないので、覚えて使い回す。
class SH2LexerMutationTest < Minitest::Test
  include LumaTestHelper

  H = DiffHarness
  COMPILER = File.join(ROOT, "compiler")

  parallelize_me! # 別プロセスの待ちが主なので、変異ごとのテストも重ねる(子プロセスの同時数は DiffHarness::PROCESS_SLOTS が止める)

  def self.corpus = H::Memo.fetch([:lexer_mutation_corpus]) { H::Corpus.mutation(root: ROOT) }

  def self.c0 = H::Runners.shared_c0

  # 変異ごとに .lbc が違うので、使い終えたら常駐の C1 を終わらせ、.lbc の置き場所も消す(Issue #87)。
  def self.with_c1(dir)
    Dir.mktmpdir("luma-lexmut") do |out|
      lbc = H::C1Build.build(dir, File.join(out, "c1.lbc"))
      yield lbc
    ensure
      H::C1Pool.release(lbc) if lbc
    end
  end

  def self.run_with(dir)
    with_c1(dir) { |lbc| H.compare(corpus, c0: c0, c1: H::Runners.c1(lbc), modes: H::MODES) }
  end

  # 検出は「基準が全件一致で、不一致が増えた」(定義は変えない)。手がかりの入力を先に比べ、検出できなければ全入力へ広げる
  # (Issue #84、ADR 0090。DiffHarness::Mutation.detect)。
  def self.detect(mutation, dir)
    with_c1(dir) do |lbc|
      # 変異どうしを並列に走らせるので、1つの変異の中は順に比べる(不一致で打ち切れる。常駐の C1 も1つでよい)。
      c1 = H::Runners.c1(lbc, workers: 1)
      H::Mutation.detect(corpus, DiffMutationHints.for(mutation.name), baseline: baseline, c0: c0, c1: c1,
                                                                       modes: H::MODES, jobs: 1)
    end
  end

  def self.baseline = H::Memo.fetch([:lexer_mutation_baseline]) { run_with(COMPILER) }

  # 検査の土台: 変異前は、全入力・4形態が一致(0件・未対応を成功にしない)。
  def test_baseline_matches_c0_on_every_input
    assert_equal self.class.corpus.size * H::MODES.size, self.class.baseline.results.size
    assert_predicate self.class.baseline, :ok?, self.class.baseline.to_s
  end

  # 変異の登録簿は空でなく、位置のずれ・種別の取り違え・UTF-8の列計算の誤りを含む。
  def test_catalog_covers_the_required_kinds
    names = H::Mutation::CATALOG.select { |m| m.suite == :lexer }.map(&:name)
    assert_operator names.size, :>=, 10
    assert_includes names, "span-end-off-by-one"
    assert_includes names, "token-type-le-as-ge"
    assert_includes names, "column-counts-bytes-not-scalars"
    assert_equal names.uniq, names
  end

  H::Mutation::CATALOG.select { |m| m.suite == :lexer }.each do |mutation|
    define_method("test_mutation_#{mutation.name.tr('-', '_')}_is_detected") do
      Dir.mktmpdir do |dir|
        mutation.apply(COMPILER, dir)
        detection = self.class.detect(mutation, dir)
        mutated = detection.report
        assert detection.detected, "未検出: #{mutation.name}\n#{mutated}"
        # 検出は「不一致が増えた」こと(読込み失敗・未対応で落ちたのではない)。
        assert_operator mutated.count(:mismatch), :>, 0
        assert_equal 0, mutated.count(:load_failure), mutated.to_s
      end
    end
  end

  # 元の compiler/ は変異で変わらない(コピーにだけ入れる)。
  def test_mutation_does_not_touch_the_original_sources
    before = Dir.glob("*.lm", base: COMPILER).sort.to_h { |f| [f, File.read(File.join(COMPILER, f))] }
    Dir.mktmpdir { |dir| H::Mutation::CATALOG.first.apply(COMPILER, dir) }
    after = Dir.glob("*.lm", base: COMPILER).sort.to_h { |f| [f, File.read(File.join(COMPILER, f))] }
    assert_equal before, after
  end
end

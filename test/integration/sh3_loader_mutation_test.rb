# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "diff_sh3_loader_mutations"

# Issue #78 受け入れ条件(変異テスト): C1 の Loader・Resolver・build・.lbc の書出し・範囲の検査にわざと誤りを入れると、全件が差分テスト
# (C0 の `build` との比較)で検出される。根拠: docs/spec/self_hosting.md 8節(変異テスト)、ADR 0076 決定8・ADR 0102。
# 検出の定義は、変異前に全入力が一致していて、変異後に「不一致」が出ること(未対応・読込み失敗は検出とみなさない)。
# 変異ごとに C1 を作り直すので、検出を確かめる入力は変異ごとに絞ってある(登録簿: test/diff_sh3_loader_mutations.rb)。
# 変異の評価は、変異どうしを並列に走らせる(別プロセスの待ち時間の重なり)。
class SH3LoaderMutationTest < Minitest::Test
  H = DiffHarness
  S = SH3Helpers
  M = DiffSh3LoaderMutations
  LIST = M::LIST

  class << self
    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    # 名前 => 入力(範囲内の入力・診断の入力・警告・綴りの違う入口・範囲外の入力)。
    def inputs_by_name
      all = S.loader_valid_inputs + S.loader_error_inputs + S.loader_warning_inputs + S.loader_dot_dot_inputs
      @inputs_by_name ||= (all + S.loader_unsupported_inputs).to_h { |i| [i.name, i] }
    end

    def compare(names, lbc, jobs:)
      inputs = names.map { |n| inputs_by_name.fetch(n) }
      H.compare(inputs, c0: c0, c1: H::Runners.memoize(S.c1_runner(lbc)), modes: [S::MODE], jobs: jobs)
    end

    def baseline
      @baseline ||= compare(M.input_names, S.shared_c1_lbc, jobs: H::JOBS)
    end

    # 変異ごとの結果 { 名前 => [検出したか, 比較の報告] }。初回に全件を並列で評価する。
    def outcomes
      @outcomes ||= begin
        baseline # C0 の結果を覚えさせてから(変異は C0 の結果を使い回す)、変異を並列に走らせる
        pairs = H.parallel_map(LIST.map { |m| [m] }) { |m| [m[:name], evaluate(m)] }
        pairs.to_h
      end
    end

    def evaluate(mutation)
      Dir.mktmpdir("luma-sh3l-mutant") do |dir|
        H::Mutation.new(**mutation.slice(:name, :file, :from, :to)).apply(S::COMPILER, dir)
        report = compare(mutation[:inputs], S.build_c1(dir), jobs: 1)
        [report.count(:mismatch).positive? && report.count(:load_failure).zero?, report]
      end
    end
  end

  # 検査の土台: 変異前は、登録簿が使う全入力が C0 と一致する(範囲外の入力は「未対応」)。
  def test_baseline_matches_c0_on_every_input_used_by_the_catalog
    baseline = self.class.baseline
    assert_equal M.input_names.size, baseline.results.size
    assert_equal baseline.results.size, baseline.count(:match) + baseline.count(:out_of_scope), baseline.to_s
    assert_predicate baseline, :ok?, baseline.to_s
  end

  # 登録簿は、Loader(パスの検査・探索先・循環・重複・展開順・ファイルの名前)、Resolver(名前の表・呼出しの解決・木の歩き)、build(ソース表の
  # 埋め込み・診断の位置)、.lbc の書出し、範囲の検査を覆う。
  def test_catalog_covers_the_required_kinds
    names = LIST.map { |m| m[:name] }
    assert_operator names.size, :>=, 60
    assert_equal names.uniq, names
    files = LIST.map { |m| m[:file] }.uniq
    %w[loader.lm resolver.lm build.lm cli.lm lbc.lm subset.lm strutil.lm ast_access.lm].each do |f|
      assert_includes files, f
    end
    %w[loader-cycle-is-not-detected loader-diamond-is-loaded-twice loader-library-items-are-appended-in-reverse
       resolver-module-defined-twice-is-allowed resolver-local-function-is-not-qualified
       resolver-module-functions-keep-their-bare-names build-always-embeds-the-source].each do |n|
      assert_includes names, n
    end
  end

  LIST.each do |mutation|
    define_method("test_mutation_#{mutation[:name].tr('-', '_')}_is_detected") do
      detected, report = self.class.outcomes.fetch(mutation[:name])
      assert detected, "未検出: #{mutation[:name]}\n#{report}"
    end
  end

  def test_registered_mutations_apply_to_current_sources
    LIST.each do |m|
      Dir.mktmpdir { |dir| H::Mutation.new(**m.slice(:name, :file, :from, :to)).apply(S::COMPILER, dir) }
    end
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "diff_sh3_host_mutations"

# Issue #86 受け入れ条件(変異テスト): C1 の Host 組込みの表(署名・命令)・範囲の検査・コード生成にわざと誤りを入れると、全件が差分テスト
# (C0 の `build` との比較)で検出される。根拠: docs/spec/self_hosting.md 8節(変異テスト)、ADR 0076 決定8・ADR 0104。
# 検出の定義は、変異前に全入力が一致していて、変異後に「不一致」が出ること(未対応・読込み失敗は検出とみなさない)。
# 変異ごとに C1 を作り直すので、検出を確かめる入力は変異ごとに絞ってある(登録簿: test/diff_sh3_host_mutations.rb)。
class SH3HostMutationTest < Minitest::Test
  H = DiffHarness
  S = SH3Helpers
  M = DiffSh3HostMutations
  LIST = M::LIST

  class << self
    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    def inputs_by_name
      all = S.host_valid_inputs + S.host_error_inputs + S.host_unsupported_inputs
      @inputs_by_name ||= all.to_h { |i| [i.name, i] }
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
        baseline
        H.parallel_map(LIST.map { |m| [m] }) { |m| [m[:name], evaluate(m)] }.to_h
      end
    end

    def evaluate(mutation)
      Dir.mktmpdir("luma-sh3h-mutant") do |dir|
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

  # 登録簿は、8個の組込みそれぞれの署名と命令、範囲の検査、名前の表、コード生成を覆う。
  def test_catalog_covers_each_host_builtin_and_the_required_kinds
    names = LIST.map { |m| m[:name] }
    assert_operator names.size, :>=, 30
    assert_equal names.uniq, names
    assert_equal %w[codegen.lm subset.lm symbols.lm], LIST.map { |m| m[:file] }.uniq.sort
    %w[open read write close args take-error take-bytes exit].each do |h|
      assert(names.any? { |n| n.start_with?("host-#{h}-") }, "host_#{h} の変異がない")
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

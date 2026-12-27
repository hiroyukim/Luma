# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "diff_sh3_mutations"

# Issue #75 受け入れ条件7: C1 の生成コード(型検査・コード生成・Serializer・範囲の検査・Resolver)にわざと誤りを入れると、全件が
# 差分テスト(C0 の `build` との比較)で検出される。根拠: docs/spec/self_hosting.md 8節(変異テスト)、ADR 0076 決定8・ADR 0088。
# 検出の定義は、変異前に全入力が一致していて、変異後に「不一致」が出ること(未対応・読込み失敗は検出とみなさない)。
# 変異ごとに C1 を作り直すので、検出を確かめる入力は変異ごとに絞ってある(登録簿: test/diff_sh3_mutations.rb)。
# 変異の評価は、変異どうしを並列に走らせる(別プロセスの待ち時間の重なり)。
class SH3CoreMutationTest < Minitest::Test
  H = DiffHarness
  S = SH3Helpers
  LIST = DiffSh3Mutations::LIST

  class << self
    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    # 名前 => 入力(範囲内の入力・診断の入力・範囲外の入力)。
    def inputs_by_name
      @inputs_by_name ||= (S.valid_inputs + S.error_inputs + S.unsupported_inputs).to_h { |i| [i.name, i] }
    end

    def compare(names, lbc, jobs:)
      inputs = names.map { |n| inputs_by_name.fetch(n) }
      H.compare(inputs, c0: c0, c1: H::Runners.memoize(S.c1_runner(lbc)), modes: [S::MODE], jobs: jobs)
    end

    def baseline
      @baseline ||= compare(DiffSh3Mutations.input_names, S.build_c1, jobs: H::JOBS)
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
      Dir.mktmpdir("luma-sh3-mutant") do |dir|
        H::Mutation.new(**mutation.slice(:name, :file, :from, :to)).apply(S::COMPILER, dir)
        report = compare(mutation[:inputs], S.build_c1(dir), jobs: 1)
        [report.count(:mismatch).positive? && report.count(:load_failure).zero?, report]
      end
    end
  end

  # 検査の土台: 変異前は、登録簿が使う全入力が C0 と一致する。
  def test_baseline_matches_c0_on_every_input_used_by_the_catalog
    baseline = self.class.baseline
    assert_equal DiffSh3Mutations.input_names.size, baseline.results.size
    assert_equal baseline.results.size, baseline.count(:match) + baseline.count(:out_of_scope), baseline.to_s
    assert_predicate baseline, :ok?, baseline.to_s
  end

  # 登録簿は、型検査(流れの解析・診断の文言と位置・署名・main)、Resolver、コード生成(短絡・評価順・slot・分岐・定数表・関数表・Span)、
  # Serializer(キー・数値・改行・null)、範囲の検査を覆う。
  def test_catalog_covers_the_required_kinds
    names = LIST.map { |m| m[:name] }
    assert_operator names.size, :>=, 35
    assert_equal names.uniq, names
    files = LIST.map { |m| m[:file] }.uniq
    %w[typecheck.lm resolver.lm codegen.lm bytecode.lm lbc.lm build.lm subset.lm ty.lm].each do |f|
      assert_includes files, f
    end
    %w[flow-join-keeps-union short-circuit-or-pushes-false binary-operands-emitted-right-first
       store-slot-allocated-before-value json-int-constant-as-number reassign-type-mismatch-allowed
       subset-allows-builtin-calls].each { |n| assert_includes names, n }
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

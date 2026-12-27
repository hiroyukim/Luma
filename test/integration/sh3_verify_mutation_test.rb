# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "diff_sh3_verify_inputs"
require "diff_sh3_verify_mutations"

# Issue #81 受け入れ条件4: C0 の Verifier にわざと緩い変更を入れる/C1 の Verifier(と読込み・入口)をわざと壊すと、差分テスト(C0 の `verify` と
# C1 の `verify` の比較)が全件を検出する。根拠: docs/spec/self_hosting.md 8節(変異テスト)、ADR 0076 決定8・ADR 0096。
# 検出の定義は、変異前に手がかりの入力が全件一致していて、変異後に「不一致」が出ること(未対応・読込み失敗は検出とみなさない)。
class SH3VerifyMutationTest < Minitest::Test
  H = DiffHarness
  S = SH3Helpers
  M = DiffSh3VerifyMutations
  MODE = ["verify"].freeze
  C0_VERIFIER_DIR = "lib/luma/bytecode/verifier"

  class << self
    def inputs_by_name
      @inputs_by_name ||= begin
        dir = Dir.mktmpdir("luma-sh3-vmut")
        at_exit { FileUtils.remove_entry(dir) if File.directory?(dir) }
        DiffSh3VerifyInputs.corpus.to_h do |c|
          path = File.join(dir, "#{c.name}.lbc")
          File.binwrite(path, c.text)
          [c.name, H::Input.new(name: c.name, path: path, kind: :sh3_verify, scope: c.scope)]
        end
      end
    end

    def c0 = @c0 ||= H::Runners.memoize(H::Runners.c0)

    def c1 = @c1 ||= H::Runners.memoize(H::Runners.c1(S.build_c1))

    def compare(names, base:, other:)
      H.compare(names.map { |n| inputs_by_name.fetch(n) }, c0: base, c1: other, modes: [MODE], jobs: 1)
    end

    def baseline = @baseline ||= compare(M.input_names, base: c0, other: c1)

    # 変異ごとの結果 { 名前 => [検出したか, 比較の報告] }。初回に全件を並列で評価する(変異どうしの待ち時間が重なる)。
    def outcomes
      @outcomes ||= begin
        baseline # 基準の結果を覚えさせてから、変異を並列に走らせる
        jobs = M::LIST.map { |m| [m, :c1] } + M::C0_LIST.map { |m| [m, :c0] }
        H.parallel_map(jobs) { |m, side| [m[:name], evaluate(m, side)] }.to_h
      end
    end

    def evaluate(mutation, side)
      report = side == :c1 ? evaluate_c1(mutation) : evaluate_c0(mutation)
      [report.count(:mismatch).positive? && report.count(:load_failure).zero?, report]
    end

    # C1 のソースのコピーに変異を入れ、C1 を作り直して、C0 と比べる。
    def evaluate_c1(mutation)
      Dir.mktmpdir("luma-sh3-vmutant") do |dir|
        H::Mutation.new(**mutation.slice(:name, :file, :from, :to)).apply(S::COMPILER, dir)
        compare(mutation[:inputs], base: c0, other: H::Runners.memoize(H::Runners.c1(S.build_c1(dir))))
      end
    end

    # C0 の lib と bin のコピーに変異を入れ、緩めた C0 と、変えていない C1 を比べる。
    def evaluate_c0(mutation)
      Dir.mktmpdir("luma-sh3-c0mutant") do |dir|
        FileUtils.cp_r(File.join(S::ROOT, "lib"), File.join(dir, "lib"))
        FileUtils.mkdir_p(File.join(dir, "bin"))
        FileUtils.cp(File.join(S::ROOT, "bin/luma"), File.join(dir, "bin/luma"))
        apply_c0(mutation, dir)
        compare(mutation[:inputs], base: mutated_c0(dir), other: c1)
      end
    end

    def apply_c0(mutation, dir)
      path = File.join(dir, C0_VERIFIER_DIR, mutation[:file])
      text = File.read(path)
      raise "#{mutation[:name]}: 変異の対象が見つからない" unless text.include?(mutation[:from])

      File.write(path, text.sub(mutation[:from]) { mutation[:to] })
    end

    def mutated_c0(dir)
      cmd = [RbConfig.ruby, "--disable-gems", File.join(dir, "bin/luma")]
      lambda do |mode, path|
        out, err, status = H::PROCESS_SLOTS.run { Open3.capture3(*cmd, mode.first, path, *mode.drop(1), chdir: S::ROOT) }
        [out, err, status.exitstatus]
      end
    end
  end

  # 検査の土台: 変異前は、登録簿が使う全入力で C0 と C1 が一致する。
  def test_baseline_matches_c0_on_every_input_used_by_the_catalog
    baseline = self.class.baseline
    assert_equal M.input_names.size, baseline.results.size
    assert_equal baseline.results.size, baseline.count(:match) + baseline.count(:out_of_scope), baseline.to_s
    assert_predicate baseline, :ok?, baseline.to_s
  end

  # 登録簿は、構造検査(分岐先・関数表・HALT/RETURN)、流れ検査(合流・型・初期化・CALL・RETURN)、読込み(B001〜B004)、入口(未対応・位置)を覆う。
  def test_catalog_covers_the_required_kinds
    names = (M::LIST + M::C0_LIST).map { |m| m[:name] }
    assert_operator M::LIST.size, :>=, 35
    assert_operator M::C0_LIST.size, :>=, 8
    assert_equal names.uniq, names
    assert_equal %w[cli.lm jread.lm lbc_read.lm rbinspect.lm verify.lm], M::LIST.map { |m| m[:file] }.uniq.sort
    assert_equal %w[effects.rb flow.rb function_table.rb operands.rb structure.rb value_effects.rb],
                 M::C0_LIST.map { |m| m[:file] }.uniq.sort
    %w[merge-ignores-stack-mismatch jump-may-target-the-region-end nesting-limit-off-by-one
       unsupported-reported-as-success c0-merge-ignores-stack-mismatch].each { |n| assert_includes names, n }
  end

  (M::LIST + M::C0_LIST).each do |mutation|
    define_method("test_mutation_#{mutation[:name].tr('-', '_')}_is_detected") do
      detected, report = self.class.outcomes.fetch(mutation[:name])
      assert detected, "未検出: #{mutation[:name]}\n#{report}"
    end
  end

  def test_registered_mutations_apply_to_current_sources
    M::LIST.each do |m|
      Dir.mktmpdir { |dir| H::Mutation.new(**m.slice(:name, :file, :from, :to)).apply(S::COMPILER, dir) }
    end
    M::C0_LIST.each do |m|
      text = File.read(File.join(S::ROOT, C0_VERIFIER_DIR, m[:file]))
      assert_equal 1, text.scan(m[:from]).size, m[:name]
    end
  end
end

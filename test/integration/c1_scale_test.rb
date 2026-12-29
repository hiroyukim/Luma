# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "c1_scale_programs"

# Issue #104(C1 の大入力でのメモリ・時間の調査と削減)の回帰テスト。
# 根拠: Issue #104 の受け入れ条件(段階2: C1 の出力を変えずに、増え方を抑える。通常のテストに入れられる大きさで、命令数・確保量で検査する)、
# docs/spec/self_hosting.md 7節 SH3・8節、ADR 0109(診断と削減)。
# 診断(bench/c1_scale.rb、docs/selfhost/c1-scale.md)の結論: 大入力のメモリの急増は、`.lbc` の書出し(compiler/json.lm の整形)が、
# 要素ごとに「それまでの全文 + 新しい要素」の文字列を作り直す(要素数 n に対して確保バイトが n^2)ことによる。自作 GC は確保の個数で
# 回収を決めるので、大きな文字列の確保バイトの累計が回収の前に積み上がる。
class C1ScaleTest < Minitest::Test
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  P = C1ScalePrograms

  class << self
    def scratch = @scratch ||= H::Scratch.dir("luma-c1-scale")

    def c1_lbc = @c1_lbc ||= S.build_c1
  end

  def json_run(count) = P.json_run(self.class.scratch, count)

  def const_table_run(count) = P.const_table_run(self.class.scratch, count)

  def c1_build_run(count) = P.c1_build_run(self.class.scratch, self.class.c1_lbc, count)

  # 受け入れ条件(段階2): 出力を変えずに増え方を抑える。JSON 整形の確保バイトが、要素数に対してほぼ線形(n log n)であること。
  # 要素数を4倍にしたとき、線形なら約4倍・n log n なら約5倍・二乗なら約16倍。
  def test_json_pretty_string_bytes_grow_nearly_linearly
    small = json_run(100)
    large = json_run(400)
    assert_equal 0, small.exit_code.to_i
    ratio = large.string_bytes.to_f / small.string_bytes
    assert_operator ratio, :<, 7.0, "確保バイトが要素数の二乗に近い増え方(4倍の入力で #{ratio.round(1)} 倍)"
  end

  # 定数表への追加(Luma::Bc.add_const)は、表の長さに対して線形でなく、定数1個ごとに表全体を走査していた(命令数が定数の数の二乗。
  # 全体の codegen 段階で 15 ファイル 4.3M 命令、41 ファイル 138.8M 命令。Issue #104)。索引(Map)を引くので、定数が4倍なら命令数は約4倍。
  # 同じ値を2回足しても、表は増えず、同じ添字を返す(定数の重複排除と順序は変えない。C0 の add_constant)。
  def test_const_table_instructions_grow_linearly_and_dedup_is_kept
    small = const_table_run(100)
    large = const_table_run(400)
    assert_equal "100 99\n", small.stdout
    assert_equal "400 399\n", large.stdout
    ratio = large.instructions.to_f / small.instructions
    assert_operator ratio, :<, 5.0, "定数が4倍で命令数が #{ratio.round(1)} 倍(二乗なら約16倍)"
  end

  # 同じ指標の絶対値: 整形結果の大きさ(バイト)の定数倍に収まる。
  def test_json_pretty_string_bytes_are_bounded_by_output_size
    run = json_run(400)
    output_bytes = run.stdout.to_i
    assert_operator output_bytes, :>, 5000
    assert_operator run.string_bytes, :<, output_bytes * 60, "確保バイト #{run.string_bytes} が出力 #{output_bytes} の60倍を超える"
  end

  # C1 の build 全体: 確保した文字列のバイト数が、出力の .lbc の大きさの定数倍に収まる(.lbc の書出しが二乗でないこと)。
  # 関数が2倍になっても、その比(確保バイト / .lbc)はほぼ変わらない(二乗なら、倍になるごとに約2倍に増える)。命令数は入力に対して線形。
  def test_c1_build_string_bytes_and_instructions_scale_linearly
    small, small_lbc = c1_build_run(8)
    large, large_lbc = c1_build_run(16)
    assert_equal ["", ""], [small.stderr, large.stderr]
    assert_operator small_lbc, :>, 10_000 # 8関数でも .lbc は約26KB
    [[small, small_lbc], [large, large_lbc]].each do |run, lbc_bytes|
      assert_operator run.string_bytes, :<, lbc_bytes * 60, "確保バイト #{run.string_bytes} が .lbc #{lbc_bytes} の60倍を超える"
    end
    assert_growth_below(small, large, :string_bytes, 2.4)
    assert_growth_below(small, large, :instructions, 2.4)
  end

  private

  def assert_growth_below(small, large, field, limit)
    growth = large.public_send(field).to_f / small.public_send(field)
    assert_operator growth, :<, limit, "入力の2倍で #{field} が #{growth.round(2)} 倍"
  end
end

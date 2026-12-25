# frozen_string_literal: true

require "m8_defer_helpers"
require "m8_block_programs"

# Issue #40 受け入れ条件5(`--via` 各経路が、参照評価器・AST経路VMと値・trapで一致する差分テスト。固定seed)。
# 根拠: ADR 0021(ブロックの意味)、ADR 0052(MIRの閉包)、compiler_blueprint 3節・12節 M8。
# 経路: 参照評価器 / AST経路VM / MIR→VM / MIRインタプリタ / SSA(VM・インタプリタ) / 最適化(VM・インタプリタ)。
# ランダム比較は正しさの証明ではない(固定seedで再現できる範囲の差分検出)。
class MIRBlockDifferentialM8Test < Minitest::Test
  include M8DeferHelpers

  M8BlockPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") { assert_equal expected, defer_value(text) }
  end

  # ADR 0021 6・11: trapはブロックの中の位置で報告され、全経路で同じ。呼出しの深さの上限(R002)は関数もブロックも1フレーム。
  def test_division_by_zero_in_a_block_is_reported_at_the_division
    text = M8BlockPrograms::TRAPS.fetch("division by zero in a block").first
    trap = defer_trap(text)
    assert_equal "LUMA-R001", trap.code
    assert_equal text.index("10 / (2 - i)"), trap.primary_span.start_byte
  end

  def test_index_out_of_range_in_each_is_reported_at_the_index
    text = M8BlockPrograms::TRAPS.fetch("index out of range in each").first
    trap = defer_trap(text)
    assert_equal "LUMA-R003", trap.code
    assert_equal text.index("a[5]"), trap.primary_span.start_byte
  end

  def test_recursion_through_a_block_overflows_with_r002_on_every_path
    text = M8BlockPrograms::TRAPS.fetch("recursion through a block").first
    trap = defer_trap(text)
    assert_equal "LUMA-R002", trap.code
  end

  # ブロックの中のtrapでも、blockを作った関数のdeferは実行される(資源は閉じる)。
  def test_trap_in_a_block_runs_the_creators_defers
    text = M8BlockPrograms::TRAPS.fetch("trap in a block with a resource in the creator").first
    reference = assert_defer_agrees(text)
    assert_equal "LUMA-R001", reference.result.trap.code
    assert_equal [1], reference.resources.closed
    assert_empty reference.resources.open_handles
  end

  # 深さの境界(ADR 0008-6): ブロックの呼出しが1フレーム増えるので、関数の深さ上限の手前で止まる/通るが全経路で一致する。
  def test_depth_boundary_through_blocks_agrees
    base = "def deep(n: Int, f: (Int) -> Int): Int\n  f(n)\nend\n" \
           "def go(n: Int): Int\n  if n == 0\n    0\n  else\n    deep(n - 1) do |k|\n      go(k)\n    end\n  end\nend\n"
    ok = defer_value(base + M8BlockPrograms.main("go(320)")) # mainが1、go・deep・ブロックで3フレームずつ(約961)
    assert_equal 0, ok
    assert_equal "LUMA-R002", defer_trap(base + M8BlockPrograms.main("go(400)")).code
  end

  def test_random_block_programs_fixed_seed
    rng = Random.new(20_261_241)
    results = Array.new(60) { assert_defer_agrees(M8BlockPrograms::Random.program(rng)).result }
    assert_operator results.count(&:trapped?), :>, 0, "trapする例も含まれる"
    assert_operator results.count { |result| !result.trapped? }, :>, 0, "正常に終わる例も含まれる"
  end
end

# frozen_string_literal: true

require "m8_helpers"
require "m8_block_programs"

# Issue #40 受け入れ条件4(SSA・最適化器の分類: ブロックの呼出しは呼出しとして副作用扱い)。
# 根拠: compiler_blueprint 6節(評価順・副作用・trapを保存。未使用の除算を消さない)、ADR 0028・0030 4節(Effects表)、ADR 0049、ADR 0052。
class MIRBlockSSAOptimizerM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  Effects = Luma::MIR::Optimizer::Effects
  TIMES = M8BlockPrograms::TIMES

  # 効果の分類(Effects表)。CallBlockは Call と同じ(何でも起こりうる)。MakeBlockは割当てだけ。ArrayLenは状態を読むだけ。
  def test_effect_classification_of_the_block_instructions
    assert_equal Effects::CALL, Effects::TABLE.fetch(M::CallBlock)
    refute Effects::TABLE.fetch(M::CallBlock).removable?
    assert Effects::TABLE.fetch(M::MakeBlock).removable?
    assert_equal [false, true, false, false, false], Effects::TABLE.fetch(M::ArrayLen).to_a
    assert Effects::TABLE.fetch(M::ArrayLen).removable?
  end

  def test_ssa_and_optimized_programs_pass_the_verifier
    [M8BlockPrograms::VALUES.values.map(&:first), M8Helpers::EACH_BLOCK].flatten.each do |text|
      assert_nothing_raised_in { M::Verifier.new.verify(ssa(text)) }
      assert_nothing_raised_in { M::Verifier.new.verify(optimized(text).program) }
    end
  end

  def assert_nothing_raised_in
    yield
    pass
  end

  # 共有していないローカル(仮引数・隠しローカル)はSSAの値になり、共有するローカルだけがメモリに残る(ADR 0052)。
  def test_only_shared_locals_stay_in_memory_in_ssa
    text = TIMES + M8BlockPrograms.main("total = 0", "k = 5", "times(4) do |i|", "  total = total + i + k", "end",
                                        "total + k")
    main = ssa_function(text)
    assert_equal %w[k total], main.locals.map(&:name).sort
    body = ssa(text).functions.find(&:block_body)
    assert_equal %w[i k total], body.locals.map(&:name).sort
    assert_equal 2, body.captures.length
  end

  # 呼出しの前後で、共有するローカルを定数として畳まない(ブロックが書き換える)。1 のまま 1 + 6 = 7 ではなく 0+1+2+3 + ... を返す。
  def test_a_shared_local_is_not_constant_propagated_across_the_block_call
    text = TIMES + M8BlockPrograms.main("x = 1", "times(4) do |i|", "  x = x + i", "end", "x")
    opt = optimized(text).program
    assert_equal 7, run_interp_of(opt).value
    assert_equal 7, run_vm_of(opt).value
    main = opt.functions.find { |f| f.name == "main" }
    assert(main.blocks.flat_map(&:instructions).any?(M::LoadLocal), "xの読み出しは畳まれない")
  end

  # 未使用でも、ブロックの呼出し(副作用・trap)と、ブロックの中のゼロ除算(Trap終端)は消えない。
  def test_a_call_block_and_a_trap_inside_the_block_are_kept
    text = TIMES + M8BlockPrograms.main("times(3) do |i|", "  unused = 10 / (2 - i)", "end", "0")
    opt = optimized(text).program
    assert(opt.functions.find { |f| f.name == "times" }.blocks.flat_map(&:instructions).any?(M::CallBlock))
    assert(opt.functions.find(&:block_body).blocks.any? { |b| b.terminator.is_a?(M::Trap) }, "0除算のTrap終端が残る")
  end

  def test_the_kept_trap_still_traps_in_both_executors
    text = TIMES + M8BlockPrograms.main("times(3) do |i|", "  unused = 10 / (2 - i)", "end", "0")
    opt = optimized(text).program
    assert_equal "LUMA-R001", run_interp_of(opt).trap.code
    assert_equal "LUMA-R001", run_vm_of(opt).trap.code
  end

  # 値を使わないeachのブロックも、呼出しとして残る(中のpushは観察できる副作用)。
  def test_each_with_an_unused_result_still_runs_its_block
    text = M8BlockPrograms.main("a = [1, 2, 3]", "out = [0]", "a.each do |v|", "  out.push(v)", "end", "out[3]")
    opt = optimized(text).program
    assert_equal 3, run_interp_of(opt).value
    assert_equal 3, run_vm_of(opt).value
  end

  # 最適化の前後で、値とtrapが同じ(optimizer は評価順・副作用・trapを保存する)。
  def test_optimization_preserves_values_and_traps
    (M8BlockPrograms::VALUES.values.map(&:first) + M8BlockPrograms::TRAPS.values.map(&:first)).each do |text|
      plain = run_interp_of(mir(text), fuel: 500_000)
      opt = run_interp_of(optimized(text).program, fuel: 500_000)
      assert_equal [plain.value, plain.trap], [opt.value, opt.trap], text
    end
  end
end

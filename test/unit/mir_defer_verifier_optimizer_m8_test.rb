# frozen_string_literal: true

require "ssa_verifier_helpers"
require "m8_defer_helpers"

# Issue #39 受け入れ条件4(MIR検証器・SSA・最適化器でdeferの実行を消さない・動かさない。io/writes_state分類)。
# 根拠: compiler_blueprint 6節(may_trap/reads_state/writes_state/io)、CLAUDE.md 第7節(最適化は評価順・副作用・trapを保存する)、
# ADR 0040(分類表)、ADR 0048(M017・M018)。
class MIRDeferVerifierOptimizerM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8DeferHelpers

  Effects = Luma::MIR::Optimizer::Effects

  # --- 分類表 ---

  # DeferPush: [may_trap, reads_state, writes_state, io, allocates]。ResourceOp は close がtrapしうるので may_trap。
  def test_defer_push_and_resource_op_write_state_and_do_io_so_they_are_never_removable
    assert_equal [false, false, true, true, false], Effects::TABLE.fetch(M::DeferPush).to_a
    assert_equal [true, false, true, true, false], Effects::TABLE.fetch(M::ResourceOp).to_a
    refute(Effects::TABLE.values_at(M::DeferPush, M::ResourceOp).any? do |effect|
      effect.removable? || effect.foldable?
    end)
  end

  # --- 検証器(手書きMIR) ---

  def unit = @types.id_of(:Unit)

  def defer_body(symbol, params: [], return_type: nil, instructions: nil)
    instructions ||= [M::Const.new(dest: value(0), type: unit, value: Luma::UNIT, span: @span)]
    last = instructions.last.dest.index
    M::Function.new(symbol: Luma::SymbolId.new(symbol), name: "main$defer1", params: params, locals: [],
                    return_type: return_type || unit, blocks: [block(0, instructions, ret(last))],
                    entry: id(0), span: @span, form: :ssa, defer_body: true)
  end

  def push(dest, callee, arguments = [], type: unit)
    M::DeferPush.new(dest: value(dest), type: type, callee: Luma::SymbolId.new(callee), name: "main$defer1",
                     arguments: arguments.map { |a| value(a) }, span: @span)
  end

  # main(0) は DeferPush で本体(1)を登録して値1を返す。
  def with_body(body, instructions)
    main = program([block(0, [const(0)] + instructions, ret(0))]).functions.first
    M::Program.new(types: @types, functions: [main, body], main: main.symbol, span: @span)
  end

  def test_well_formed_defer_push_passes
    prog = with_body(defer_body(1), [push(1, 1)])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_push_of_a_missing_function_is_m017
    assert_equal "LUMA-M017", code_of(with_body(defer_body(1), [push(1, 9)]))
  end

  def test_push_of_an_ordinary_function_is_m017
    ordinary = defer_body(1).with(defer_body: false)
    assert_equal "LUMA-M017", code_of(with_body(ordinary, [push(1, 1)]))
  end

  def test_push_with_the_wrong_argument_count_or_type_is_m017
    assert_equal "LUMA-M017", code_of(with_body(defer_body(1), [push(1, 1, [0])]))
    param = Luma::SymbolId.new(7)
    body = defer_body(1, params: [param]).with(locals: [Luma::HIR::Local.new(symbol: param, name: "p", type: @bool)])
    body = body.with(blocks: [block(0, [M::Param.new(dest: value(0), type: @bool, local: param, span: @span),
                                        M::Const.new(dest: value(1), type: unit, value: Luma::UNIT, span: @span)],
                                    ret(1))])
    assert_equal "LUMA-M017", code_of(with_body(body, [push(1, 1, [0])])) # 引数は Int だが、仮引数は Bool
  end

  def test_push_result_or_body_return_type_that_is_not_unit_is_m017
    assert_equal "LUMA-M017", code_of(with_body(defer_body(1), [push(1, 1, [], type: @int)]))
    int_body = defer_body(1, instructions: [const(0)], return_type: @int)
    assert_equal "LUMA-M017", code_of(with_body(int_body, [push(1, 1)]))
  end

  def test_calling_a_defer_body_directly_is_m018
    call = M::Call.new(dest: value(1), type: unit, callee: Luma::SymbolId.new(1), name: "x", arguments: [], span: @span)
    assert_equal "LUMA-M018", code_of(with_body(defer_body(1), [call]))
  end

  def test_nested_defer_push_inside_a_body_is_m018
    inner = push(1, 1, [])
    body = defer_body(1,
                      instructions: [inner, M::Const.new(dest: value(0), type: unit, value: Luma::UNIT, span: @span)])
    assert_equal "LUMA-M018", code_of(with_body(body, [push(1, 1)]))
  end

  # --- 最適化器: 実行を消さない・動かさない ---

  SRC = "def work(acc: Array[Int], n: Int): Int\n  x = 1 + 2\n  defer do\n    acc.set(0, acc[0] * 10 + x)\n  end\n  " \
        "unused = 7 * 6\n  defer do\n    acc.set(0, acc[0] * 10 + 2)\n  end\n  " \
        "h = open_resource(\"a\")\n  n / 1\nend\n" \
        "def main: Int\n  acc = [0]\n  r = work(acc, 5)\n  r * 1000 + acc[0]\nend\n"

  def pushes(function) = all_instructions(function).grep(M::DeferPush)

  def test_optimizer_keeps_every_defer_push_in_registration_order
    before = ssa_function(SRC, "work")
    after = opt_function(SRC, "work")
    assert_equal pushes(before).map(&:callee), pushes(after).map(&:callee)
    assert_equal 2, pushes(after).length
  end

  def test_optimizer_keeps_the_body_functions_even_though_nothing_calls_them
    result = optimized(SRC).program
    assert_equal ssa(SRC).functions.map(&:name), result.functions.map(&:name)
  end

  def test_unused_resource_open_is_not_removed
    after = opt_function(SRC, "work")
    assert_equal [:open], all_instructions(after).grep(M::ResourceOp).map(&:op) # 結果 h は未使用だが、Hostの状態を変える
  end

  def test_constant_arguments_are_still_passed_after_folding
    after = opt_function(SRC, "work")
    first = pushes(after).first
    defined = all_instructions(after).to_h { |i| [i.dest, i] }
    assert_instance_of M::Const, defined.fetch(first.arguments.last) # x = 1 + 2 は 3 に畳まれた
    assert_equal 3, defined.fetch(first.arguments.last).value
  end

  def test_optimized_program_gives_the_same_value_and_resources
    reference = assert_defer_agrees(SRC)
    assert_equal (5 * 1000) + 23, reference.result.value # 後に登録した方が先: acc = 2、次に 2 * 10 + 3
  end

  def test_defer_before_a_trapping_division_is_still_run_by_the_optimizer
    text = "def work(z: Int): Int\n  h = open_resource(\"a\")\n  defer do\n    close_resource(h)\n  end\n  " \
           "10 / z\nend\ndef main: Int\n  work(0)\nend\n"
    reference = assert_defer_agrees(text)
    assert_equal [1], reference.resources.closed
    assert_equal "LUMA-R001", reference.result.trap.code
  end
end

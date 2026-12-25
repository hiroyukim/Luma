# frozen_string_literal: true

require "m8_helpers"

# Issue #32 受け入れ条件1・2(MIRの配列命令とlowering)。根拠: ADR 0017(評価順: 対象・添字・値の順に左から右、すべて評価した
# 後で範囲を検査する)、ADR 0033 第1〜2節(NewArray/ArrayGet/ArrayPush/ArraySet、範囲外はCFGの辺にせず命令がtrap)、
# compiler_blueprint 6節(may_trap)・7節(ObjRefと即値の区別)。
class MIRArrayLoweringM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR

  def kinds(text) = all_instructions(mir_function(text)).map { |i| i.class.name.split("::").last }

  def test_literal_becomes_new_array_with_elements_in_order
    function = mir_function("def main: Int\n  a = [10, 20, 30]\n  a[0]\nend\n")
    new_array = all_instructions(function).grep(M::NewArray).first
    assert_equal 3, new_array.elements.length
    assert_equal new_array.elements, new_array.elements.sort_by(&:index), "要素の値は左から右の順に定義される"
    consts = all_instructions(function).grep(M::Const).select { |c| new_array.elements.include?(c.dest) }
    assert_equal [10, 20, 30], consts.map(&:value)
  end

  def test_new_array_dest_is_a_ref_type_and_elements_are_immediates
    program = mir("def main: Int\n  a = [1]\n  a[0]\nend\n")
    new_array = all_instructions(program.functions.first).grep(M::NewArray).first
    assert program.types.heap_ref?(new_array.type)
    assert_equal :"Array[Int]", program.types.name_of(new_array.type)
  end

  def test_empty_literal_is_new_array_without_elements
    function = mir_function("def main: Int\n  xs: Array[Int] = []\n  1\nend\n")
    assert_empty all_instructions(function).grep(M::NewArray).first.elements
  end

  def test_index_push_and_set_become_instructions_without_cfg_edges
    function = mir_function("def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 3)\n  a[1]\nend\n")
    assert_equal 1, all_instructions(function).grep(M::ArrayPush).length
    assert_equal 1, all_instructions(function).grep(M::ArraySet).length
    assert_equal 1, all_instructions(function).grep(M::ArrayGet).length
    assert_equal [M::Return], terminators(function).map(&:class), "範囲外はCFGの辺にしない(命令がtrapする、ADR 0033)"
  end

  def test_push_set_have_unit_results_and_get_has_the_element_type
    program = mir("def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 3)\n  a[1]\nend\n")
    instructions = all_instructions(program.functions.first)
    unit = program.types.id_of(:Unit)
    assert_equal unit, instructions.grep(M::ArrayPush).first.type
    assert_equal unit, instructions.grep(M::ArraySet).first.type
    assert_equal program.types.id_of(:Int), instructions.grep(M::ArrayGet).first.type
  end

  # 対象 → 添字 → 値の順に評価し、その後で命令が範囲を検査する。
  def test_set_evaluates_receiver_index_value_before_the_set
    function = mir_function("def main: Int\n  a = [1]\n  a.set(0 + 0, 2 + 3)\n  0\nend\n")
    names = all_instructions(function).map { |i| i.class.name.split("::").last }
    tail = names.drop_while { |k| k != "ArraySet" }
    assert_equal "ArraySet", tail.first
    last = names.index("ArraySet")
    assert_equal %w[LoadLocal Const Const Binary Const Const Binary ArraySet], names[(last - 7)..last]
  end

  def test_division_in_an_index_keeps_its_zero_check_before_the_array_instruction
    function = mir_function("def main: Int\n  a = [1]\n  z = 0\n  a[1 / z]\nend\n")
    assert_includes terminators(function).map(&:class), M::Trap
    names = all_instructions(function).map(&:class)
    assert_operator names.index(M::ArrayGet), :>, names.rindex(M::Binary)
  end

  def test_instruction_spans_are_the_expression_spans
    text = "def main: Int\n  a = [1, 2]\n  a[1]\nend\n"
    function = mir_function(text)
    assert_equal [text.index("[1, 2]"), text.index("[1, 2]") + 6], bytes_of(all_instructions(function).grep(M::NewArray).first.span)
    assert_equal [text.index("a[1]"), text.index("a[1]") + 4], bytes_of(all_instructions(function).grep(M::ArrayGet).first.span)
  end

  PICK = "def pick(c: Bool): Array[Int]\n  if c\n    [1]\n  else\n    [2, 3]\n  end\nend\n" \
         "def main: Int\n  pick(true)[0]\nend\n"

  def test_array_params_locals_and_if_join_have_ref_types
    program = mir(PICK)
    pick = program.functions.first
    assert program.types.heap_ref?(pick.return_type)
    assert(pick.locals.any? { |l| l.temp && program.types.heap_ref?(l.type) }, "ifの合流は隠しローカル(Ref型)")
    M::Verifier.new.verify(program)
  end

  def test_array_phi_in_ssa_has_a_ref_type
    M::Verifier.new.verify(ssa(PICK))
    phi = all_instructions(ssa_function(PICK, "pick")).grep(M::Phi).first
    assert ssa(PICK).types.heap_ref?(phi.type)
  end

  def test_array_mir_passes_the_verifier_in_all_forms
    text = "def main: Int\n  a = [[1], [2]]\n  a[0].push(3)\n  a[0][1]\nend\n"
    M::Verifier.new.verify(mir(text))
    M::Verifier.new.verify(ssa(text))
    M::Verifier.new.verify(optimized(text).program)
  end

  def test_printer_shows_array_instructions
    out = M::Printer.new.print(mir("def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 3)\n  a[1]\nend\n"))
    assert_match(/^    v\d+ = new_array v\d+ : Ref\[Array\[Int\]\]$/, out)
    assert_match(/^    v\d+ = array_push v\d+, v\d+ : Unit$/, out)
    assert_match(/^    v\d+ = array_set v\d+, v\d+, v\d+ : Unit$/, out)
    assert_match(/^    v\d+ = array_get v\d+, v\d+ : Int$/, out)
  end

  # Issue #40(ADR 0052)で、each のdoブロックもMIRになる(mir_block_lowering_m8_test.rb が詳しく検査する)。
  def test_each_block_is_lowered_at_mir_entry
    assert(all_instructions(mir_function(EACH_BLOCK)).any?(M::CallBlock))
  end
end

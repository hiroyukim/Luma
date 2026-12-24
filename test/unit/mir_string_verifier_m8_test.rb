# frozen_string_literal: true

require "ssa_verifier_helpers"

# Issue #31 受け入れ条件1・4(ヒープ命令の型検証、Ref型のphi・SSA)。根拠: compiler_blueprint 7節(ObjRefと即値の区別)、
# ADR 0030 第3節(LUMA-M013: Ref型と即値型の取り違え。値の型の不一致は従来どおり M008)。壊したMIRを手で組み立てる。
class MIRStringVerifierM8Test < Minitest::Test
  include SSAVerifierHelpers

  def setup
    super
    @str = @types.id_of(:String)
  end

  def new_string(dest, text = "a", type: @str)
    M::NewString.new(dest: value(dest), type: type, value: text, span: @span)
  end

  def concat(dest, parts, type: @str)
    M::Concat.new(dest: value(dest), type: type, parts: parts.map { |p| value(p) }, span: @span)
  end

  def to_s_of(dest, source, type: @str) = M::ToS.new(dest: value(dest), type: type, source: value(source), span: @span)

  def measure(dest, source, type: @int)
    M::StrMeasure.new(dest: value(dest), type: type, op: :bytesize, source: value(source), span: @span)
  end

  def binary(dest, left, right)
    M::Binary.new(dest: value(dest), type: @int, op: :add, left: value(left), right: value(right), span: @span)
  end

  def code_of(prog) = diagnostic_of { M::Verifier.new.verify(prog) }.code

  def test_well_formed_heap_instructions_pass
    prog = program([block(0, [new_string(0), const(1), to_s_of(2, 1), concat(3, [0, 2]), measure(4, 3)], ret(4))])
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_returning_a_ref_from_an_int_function_is_m008
    assert_equal "LUMA-M008", code_of(program([block(0, [new_string(0)], ret(0))]))
  end

  def test_const_with_a_ref_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0, type: @str, value: 1)], ret(0))]))
  end

  def test_new_string_with_a_non_string_type_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [new_string(0, type: @int)], ret(0))]))
  end

  def test_concat_of_an_int_part_is_m013
    prog = program([block(0, [new_string(0), const(1), concat(2, [0, 1]), measure(3, 2)], ret(3))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_concat_with_a_non_string_result_is_m013
    prog = program([block(0, [new_string(0), concat(1, [0], type: @int)], ret(1))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_to_s_with_a_non_string_result_is_m013
    prog = program([block(0, [const(0), to_s_of(1, 0, type: @int)], ret(1))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_str_measure_of_an_int_is_m013
    assert_equal "LUMA-M013", code_of(program([block(0, [const(0), measure(1, 0)], ret(1))]))
  end

  def test_arithmetic_on_a_ref_is_m013
    prog = program([block(0, [new_string(0), const(1), binary(2, 0, 1)], ret(2))])
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_branch_on_a_ref_is_m008
    prog = program([block(0, [new_string(0)], branch(0, 1, 1)), block(1, [const(1)], ret(1))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  # Ref型のphi(SSA): 入力の型がphiの型と一致しなければ M008。一致すれば通る。
  def ref_phi_program(second_type)
    cond = [const(0, type: @bool, value: true)]
    left = block(1, [new_string(1, "a")], jump(3))
    right = block(2, second_type == :ref ? [new_string(2, "b")] : [const(2)], jump(3))
    join = block(3, [phi(3, { 1 => 1, 2 => 2 }, type: @str), measure(4, 3)], ret(4))
    program([block(0, cond, branch(0, 1, 2)), left, right, join]).then do |prog|
      prog.with(functions: prog.functions.map { |f| f.with(form: :ssa) })
    end
  end

  def test_ref_phi_with_ref_inputs_passes
    prog = ref_phi_program(:ref)
    assert_same prog, M::Verifier.new.verify(prog)
  end

  def test_ref_phi_with_an_int_input_is_m008
    assert_equal "LUMA-M008", code_of(ref_phi_program(:int))
  end

  def test_heap_instruction_use_before_definition_is_m012
    prog = program([block(0, [concat(1, [0]), new_string(0)], ret(1))])
    assert_equal "LUMA-M012", code_of(prog)
  end

  def test_ssa_dominance_applies_to_ref_values
    # v1 は bb1 だけで定義され、bb3(合流)で直接使うと支配されない。
    left = block(1, [new_string(1, "a")], jump(3))
    right = block(2, [new_string(2, "b")], jump(3))
    join = block(3, [measure(3, 1)], ret(3))
    prog = program([block(0, [const(0, type: @bool, value: true)], branch(0, 1, 2)), left, right, join])
    prog = prog.with(functions: prog.functions.map { |f| f.with(form: :ssa) })
    assert_equal "LUMA-M012", code_of(prog)
  end
end

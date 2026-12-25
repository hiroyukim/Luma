# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "array_helpers"
require "lbc_helpers"
require "verifier_helpers"

# Issue #51 受け入れ条件: Verifier・.lbc の往復(新しい命令 ARRAY_POP)。根拠: ADR 0059、ADR 0015(.lbcの互換追加)、
# ADR 0017(Verifierの配列規則 V002/V003/V012)。
class ArrayLenPopVerifierTest < Minitest::Test
  include ArrayHelpers
  include LbcHelpers
  include VerifierM4Helpers

  # --- 命令・Verifier(ADR 0059。ARRAY_LEN は既存、ARRAY_POP を追加) ---
  def test_len_uses_the_existing_array_len_and_pop_uses_array_pop
    assert_includes opcodes(main_of("[1].len()")), :ARRAY_LEN
    assert_includes opcodes(main_of("xs = [1]\nxs.pop()\n0")), :ARRAY_POP
  end

  AINT = :"Array[Int]"
  OPT = [["Option[Int]", [["Some", [:Int]], ["None", []]]]].freeze

  def pop_code(body, enums: OPT, ret: :"Option[Int]", operand: 0, tables: [AINT])
    enum_types = enums.map { |name, variants| Luma::Bytecode::EnumType.new(name: name, variants: variants) }
    prog = program(body + [ins(:ARRAY_POP, operand), ins(:RETURN)], constants: [1, true, "s"],
                                                                    functions: [fn(2, ret: ret)])
    prog = Luma::Bytecode::Program.new(**prog.to_h, array_types: tables, enums: enum_types)
    code_of(prog)
  end

  def two = [ins(:CONST, 0), ins(:CONST, 0), ins(:NEW_ARRAY, [0, 2])]

  def test_verifier_accepts_pop_of_array_into_matching_option
    assert_nil pop_code(two)
  end

  def test_verifier_rejects_pop_of_non_array_with_v012
    assert_equal "LUMA-V012", pop_code([ins(:CONST, 0)])
  end

  def test_verifier_rejects_pop_on_empty_stack_with_v003
    assert_equal "LUMA-V003", pop_code([])
  end

  def test_verifier_rejects_operand_outside_enum_table_with_v002
    assert_equal "LUMA-V002", pop_code(two, operand: 5)
    assert_equal "LUMA-V002", pop_code(two, operand: nil)
    assert_equal "LUMA-V002", pop_code(two, operand: [0, 0])
  end

  def test_verifier_rejects_enum_that_is_not_option_of_the_element_with_v002
    other = [["Option[String]", [["Some", [:String]], ["None", []]]]]
    assert_equal "LUMA-V002", pop_code(two, enums: other, ret: :"Option[String]")
    shaped = [["Option[Int]", [["None", []], ["Some", [:Int]]]]] # 変種の並びが違う
    assert_equal "LUMA-V002", pop_code(two, enums: shaped)
    plain = [["Pair", [["A", [:Int]], ["B", []]]]]
    assert_equal "LUMA-V002", pop_code(two, enums: plain, ret: :Pair)
  end

  def test_verifier_result_type_is_the_option
    assert_equal "LUMA-V012", pop_code(two, ret: :Int) # Option を Int として返せない
  end

  # --- .lbc の往復(ADR 0015) ---
  LBC_SOURCE = LbcHelpers::PROGRAMS[:array_pop]

  def test_lbc_round_trips_array_pop_and_runs
    program, src, text = lbc_of(LBC_SOURCE)
    assert_includes program.instructions.map(&:opcode), :ARRAY_POP
    assert_includes JSON.parse(text)["instructions"].map { |i| i["op"] }, "ARRAY_POP"
    loaded, = Luma::Bytecode::Serializer.load(text)
    assert same_program?(program, loaded)
    assert_equal 32, Luma::VM.new.run(loaded).value
    assert_equal Luma::Bytecode::Serializer.dump(loaded, source: src), text
  end

  def test_lbc_with_a_bad_array_pop_operand_is_rejected_by_the_verifier
    doc = JSON.parse(lbc_of(LBC_SOURCE)[2])
    doc["instructions"].each { |i| i["operand"] = 99 if i["op"] == "ARRAY_POP" }
    assert_equal "LUMA-V002", load_error(JSON.generate(doc)).code
  end
end

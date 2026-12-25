# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "array_helpers"
require "lbc_helpers"
require "verifier_helpers"
require "bytes_builtins_programs"

# Issue #53 受け入れ条件: Verifier・.lbc の往復(新しい命令 BYTES_GET・BYTES_SLICE・BYTES_CONCAT・BYTES_FROM_ARRAY・
# STR_FROM_BYTES)。根拠: ADR 0062、ADR 0015(.lbcの互換追加)、ADR 0017(Verifierの規則 V002/V003/V012)。
class BytesBuiltinsVerifierTest < Minitest::Test
  include ArrayHelpers
  include LbcHelpers
  include VerifierM4Helpers

  OPT_STRING = [["Option[String]", [["Some", [:String]], ["None", []]]]].freeze
  OPT_INT = [["Option[Int]", [["Some", [:Int]], ["None", []]]]].freeze

  # 定数: 0=1(Int)、1=true、2="sb"(String)。Bytes の定数は無いので、`to_bytes` 相当の STR_TO_BYTES で作る。
  def build(body, ret: :Int, enums: OPT_STRING)
    body = body.flatten
    enum_types = enums.map { |name, variants| Luma::Bytecode::EnumType.new(name: name, variants: variants) }
    consts = [1, true, "sb"]
    prog = program(body + [ins(:RETURN)], constants: consts, functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, enums: enum_types, array_types: [:"Array[Int]"])
  end

  def code(body, **) = code_of(build(body, **))

  def int = ins(:CONST, 0)
  def bytes = [ins(:CONST, 2), ins(:STR_TO_BYTES)]
  def str = ins(:CONST, 2)
  def array = [int, ins(:NEW_ARRAY, [0, 1])]

  # --- コンパイラが出す命令 ---
  def test_the_compiler_emits_the_new_opcodes
    text = "def main: Int\n  b = bytes_concat(bytes_slice(bytes_from_array([1, 2]), 0, 1), to_bytes(\"x\"))\n  " \
           "case string_from_utf8(b)\n  in Some(s)\n    bytes_get(b, 0)\n  in None\n    0\n  end\nend\n"
    ops = opcodes(text)
    %i[BYTES_FROM_ARRAY BYTES_SLICE BYTES_CONCAT STR_FROM_BYTES BYTES_GET].each { |op| assert_includes ops, op }
  end

  # --- 正しい列は通り、型の流れを検査する ---
  def test_accepts_each_instruction_with_the_right_operand_types
    [[bytes, int, ins(:BYTES_GET)], [bytes, int, int, ins(:BYTES_SLICE), ins(:BYTES_SIZE)],
     [bytes, bytes, ins(:BYTES_CONCAT), ins(:BYTES_SIZE)], array + [ins(:BYTES_FROM_ARRAY), ins(:BYTES_SIZE)],
     [bytes, ins(:STR_FROM_BYTES, 0), ins(:POP), int]].each { |body| assert_nil code(body) }
  end

  def test_result_types_are_tracked
    assert_equal "LUMA-V012", code([bytes, int, ins(:BYTES_GET), ins(:BYTES_SIZE)]) # Int は Bytes ではない
    assert_equal "LUMA-V012", code([bytes, int, int, ins(:BYTES_SLICE)]) # 結果は Bytes で、main の戻り型は Int
    assert_equal "LUMA-V012", code([bytes, ins(:STR_FROM_BYTES, 0)]) # 結果は Option[String]
    assert_equal "LUMA-V012", code([bytes, ins(:STR_FROM_BYTES, 0), ins(:STR_BYTESIZE)])
  end

  BAD_OPERANDS = {
    "string for the bytes" => ->(t) { [t.str, t.int, t.ins(:BYTES_GET)] },
    "bytes for the position" => ->(t) { [t.bytes, t.bytes, t.ins(:BYTES_GET)] },
    "bytes for the slice start" => ->(t) { [t.bytes, t.bytes, t.int, t.ins(:BYTES_SLICE), t.ins(:BYTES_SIZE)] },
    "bytes for the slice length" => ->(t) { [t.bytes, t.int, t.bytes, t.ins(:BYTES_SLICE), t.ins(:BYTES_SIZE)] },
    "string for concat" => ->(t) { [t.bytes, t.str, t.ins(:BYTES_CONCAT), t.ins(:BYTES_SIZE)] },
    "int for from_array" => ->(t) { [t.int, t.ins(:BYTES_FROM_ARRAY), t.ins(:BYTES_SIZE)] },
    "string for from_bytes" => ->(t) { [t.str, t.ins(:STR_FROM_BYTES, 0), t.ins(:POP), t.int] }
  }.freeze

  BAD_OPERANDS.each do |name, builder|
    define_method("test_operand_type_is_checked_with_v012_#{name.tr(' ', '_')}") do
      assert_equal "LUMA-V012", code(builder.call(self))
    end
  end

  def test_stack_underflow_is_v003
    assert_equal "LUMA-V003", code([int, ins(:BYTES_GET)])
    assert_equal "LUMA-V003", code([bytes, int, ins(:BYTES_SLICE)])
    assert_equal "LUMA-V003", code([bytes, ins(:BYTES_CONCAT)])
    assert_equal "LUMA-V003", code([ins(:BYTES_FROM_ARRAY)])
    assert_equal "LUMA-V003", code([ins(:STR_FROM_BYTES, 0)])
  end

  # --- オペランド ---
  def test_only_string_from_utf8_takes_an_operand
    assert_equal "LUMA-V002", code([bytes, int, ins(:BYTES_GET, 0)])
    assert_equal "LUMA-V002", code([bytes, bytes, ins(:BYTES_CONCAT, 0), ins(:BYTES_SIZE)])
    assert_equal "LUMA-V002", code([bytes, ins(:STR_FROM_BYTES), ins(:POP), int]) # 列挙型表の添字が要る
  end

  def test_string_from_utf8_operand_must_be_option_of_string
    assert_equal "LUMA-V002", code([bytes, ins(:STR_FROM_BYTES, 5), ins(:POP), int]) # 表の範囲外
    assert_equal "LUMA-V002", code([bytes, ins(:STR_FROM_BYTES, -1), ins(:POP), int])
    assert_equal "LUMA-V002", code([bytes, ins(:STR_FROM_BYTES, 0), ins(:POP), int], enums: OPT_INT)
    reversed = [["Option[String]", [["None", []], ["Some", [:String]]]]]
    assert_equal "LUMA-V002", code([bytes, ins(:STR_FROM_BYTES, 0), ins(:POP), int], enums: reversed)
  end

  # --- 手書きの列でも実行できる(検証を通れば) ---
  def test_hand_written_program_runs
    prog = build([bytes, ins(:STR_FROM_BYTES, 0), ins(:POP), bytes, ins(:CONST, 0), ins(:BYTES_GET)])
    assert_equal 98, Luma::VM.new.run(prog).value
  end
end

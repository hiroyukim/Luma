# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_programs"
require "verifier_helpers"
require "lbc_helpers"

# Issue #16(Option/Result・try)の受け入れ条件: Verifier(RETURN_UNWIND、単相化された列挙型表)と .lbc の型名。
# 根拠: compiler_blueprint 5節(Verifier)、ADR 0015(互換追加)、ADR 0019 暫定2(型名にカンマ)。
class GenericVerifierLbcM6Test < Minitest::Test
  include GenericPrograms
  include VerifierM4Helpers
  include LbcHelpers

  # LbcHelpers::PROGRAMS と GenericPrograms::PROGRAMS が衝突するので、ここでは名前を明示する。
  GENERIC = GenericPrograms::PROGRAMS

  # --- RETURN_UNWIND(ADR 0019): 戻り値の下に残った値を捨てて関数から戻る ---

  def test_return_unwind_accepts_extra_values_below_the_return_value
    assert_nil code_of(program([ins(:CONST, 0), ins(:CONST, 0), ins(:RETURN_UNWIND)]))
  end

  def test_return_unwind_rejects_empty_stack
    assert_equal "LUMA-V003", code_of(program([ins(:RETURN_UNWIND)]))
  end

  def test_return_unwind_rejects_wrong_return_type
    assert_equal "LUMA-V012", code_of(program([ins(:CONST, 0), ins(:CONST, 1), ins(:RETURN_UNWIND)]))
  end

  def test_return_unwind_is_only_valid_inside_a_function
    top = [ins(:CONST, 0), ins(:RETURN_UNWIND), ins(:HALT)]
    assert_equal "LUMA-V011", code_of(program([ins(:CONST, 0), ins(:RETURN)], top: top))
  end

  def test_plain_return_still_rejects_extra_values
    assert_equal "LUMA-V004", code_of(program([ins(:CONST, 0), ins(:CONST, 0), ins(:RETURN)]))
  end

  # --- 単相化された列挙型表 ---

  def test_option_instance_in_enum_table_is_accepted_by_the_verifier
    enums = [Luma::Bytecode::EnumType.new(name: "Option[Int]", variants: [["Some", [:Int]], ["None", []]])]
    body = [ins(:CONST, 0), ins(:NEW_VARIANT, [0, 0]), ins(:RETURN)]
    base = program(body, constants: [1, true], functions: [fn(2, ret: :"Option[Int]")])
    assert_nil code_of(Luma::Bytecode::Program.new(**base.to_h, enums: enums))
  end

  def test_unknown_instance_type_is_rejected
    enums = [Luma::Bytecode::EnumType.new(name: "Option[Int]", variants: [["Some", [:"Option[Bool]"]]])]
    body = [ins(:CONST, 0), ins(:RETURN)]
    base = program(body, constants: [1, true], functions: [fn(2)])
    assert_equal "LUMA-V015", code_of(Luma::Bytecode::Program.new(**base.to_h, enums: enums))
  end

  # --- .lbc ---

  def doc(text) = JSON.parse(lbc_of(text)[2])

  def test_lbc_type_names_allow_comma_separated_type_arguments
    document = doc(GENERIC["result ok and err"].first)
    names = document["enums"].map { |e| e["name"] }
    assert_equal ["Result[Int,String]"], names
    assert_equal %w[Int], document["enums"][0]["variants"][0]["fields"]
    assert_equal %w[String], document["enums"][0]["variants"][1]["fields"]
    assert_includes document["functions"].map { |f| f["return_type"] }, "Result[Int,String]"
  end

  def test_lbc_format_version_is_unchanged
    assert_equal 1, doc(GENERIC["option some and none"].first)["format_version"]
  end

  def test_lbc_round_trip_runs_generic_programs_with_the_same_value
    GENERIC.each do |name, (text, expected)|
      _, _, lbc = lbc_of(text)
      program, = Luma::Bytecode::Serializer.load(lbc)
      assert_equal expected, Luma::VM.new.run(program).value, name
    end
  end

  def test_lbc_with_unbalanced_brackets_in_a_type_name_is_rejected_by_the_verifier
    document = doc(GENERIC["option some and none"].first)
    document["enums"][0]["variants"][0]["fields"] = ["Option[Int"]
    assert_equal "LUMA-V015", load_error(JSON.generate(document)).code
  end

  def test_lbc_type_name_with_invalid_character_is_b004
    document = doc(GENERIC["option some and none"].first)
    document["enums"][0]["variants"][0]["fields"] = ["Result[Int;String]"]
    assert_equal "LUMA-B004", load_error(JSON.generate(document)).code
  end
end

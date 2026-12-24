# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"
require "verifier_helpers"

# Issue #16 受け入れ条件: コンパイラが出す列挙型表・命令列と、VMの実行時の振る舞い(R004)。
# 根拠: compiler_blueprint 4節・5節、ADR 0018。
class EnumVMM6Test < Minitest::Test
  include EnumHelpers
  include VerifierM4Helpers

  ET = Luma::Bytecode::EnumType

  def shape
    ET.new(name: "Shape", variants: [["Circle", [:Int]], ["Rect", %i[Int Int]], ["Empty", []]])
  end

  # 関数0は ret を返す。constants: 0 => 1
  def build(body, ret: :Int)
    prog = program(body + [ins(:RETURN)], constants: [1], functions: [fn(2, ret: ret)])
    Luma::Bytecode::Program.new(**prog.to_h, enums: [shape])
  end

  def circle = [ins(:CONST, 0), ins(:NEW_VARIANT, [0, 0])]

  # 検証を通っても、実行時に別の変種の欄を読めば、VMはtrap LUMA-R004 にする(コンパイラは出さない列)。
  def test_vm_traps_when_reading_a_field_of_another_variant
    prog = build([ins(:CONST, 0), ins(:CONST, 0), ins(:NEW_VARIANT, [0, 1]), ins(:GET_VARIANT_FIELD, [0, 0, 0])])
    result = Luma::VM.new.run(prog)
    assert result.trapped?
    assert_equal "LUMA-R004", result.trap.code
    assert_equal prog.spans[5], result.trap.primary_span
  end

  def test_vm_is_variant_distinguishes_variants
    yes = Luma::VM.new.run(build(circle + [ins(:IS_VARIANT, [0, 0])], ret: :Bool))
    no = Luma::VM.new.run(build(circle + [ins(:IS_VARIANT, [0, 2])], ret: :Bool))
    assert_equal [true, false], [yes.value, no.value]
  end

  # コンパイラの出力は検証を通り、列挙型表が宣言順に並ぶ。
  def test_compiler_emits_enum_table_and_new_opcodes
    program = compile("#{SHAPE}#{AREA}def main: Int\n  area(Circle(2))\nend\n")
    assert_equal "Shape", program.enums.first.name
    assert_equal [["Circle", [:Int]], ["Rect", %i[Int Int]], ["Empty", []]], program.enums.first.variants
    ops = program.instructions.map(&:opcode)
    assert_includes ops, :NEW_VARIANT
    assert_includes ops, :IS_VARIANT
    assert_includes ops, :GET_VARIANT_FIELD
    assert_nil code_of(program)
  end

  # 網羅済みで else の無い case は、最後の腕の判定を省く(到達しない分岐を作らない)。
  def test_exhaustive_case_tests_all_but_the_last_arm
    program = compile("#{SHAPE}#{AREA}def main: Int\n  0\nend\n")
    assert_equal(2, program.instructions.count { |i| i.opcode == :IS_VARIANT })
  end

  def test_else_arm_tests_every_constructor_arm
    text = "#{SHAPE}def main: Int\n  case Empty\n  in Circle(r)\n    r\n  in Empty\n    1\n  else\n    2\n  end\nend\n"
    assert_equal(2, compile(text).instructions.count { |i| i.opcode == :IS_VARIANT })
  end
end

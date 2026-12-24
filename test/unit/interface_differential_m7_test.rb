# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "interface_programs"
require "interface_io_programs"
require "lbc_helpers"

# Issue #22 の受け入れ条件「Reader/Writer契約を表現できる」と、参照評価器とVMの一致。
# 根拠: compiler_blueprint 9節(Reader: `def read(max: Int): Result[Option[Bytes], IoError]`、
# Writer: `def write(bytes: Bytes): Result[Int, IoError]`)・7節・13節(参照評価器と非最適化VMの比較)、ADR 0016 第3節、ADR 0026。
class InterfaceDifferentialM7Test < Minitest::Test
  include InterfacePrograms
  include InterfaceIoPrograms
  include LbcHelpers

  CASES = {
    "two types implementing one interface" => [PROGRAM, PROGRAM_VALUE],
    "Reader and Writer contract with one type implementing both" => [IO_PROGRAM, IO_VALUE],
    "method result feeds another method call" => [
      "#{SHAPE}#{RECT}#{InterfacePrograms.main_text("Rect.new(w: 2, h: 3).scale(Rect.new(w: 1, h: 4).area())\n")}", 24
    ],
    "method call in a loop with an argument evaluated left to right" => [
      "#{SHAPE}#{RECT}#{InterfacePrograms.main_text(
        "r = Rect.new(w: 1, h: 1)\ni = 0\ns = 0\nwhile i < 4\n  s = s + r.scale(i)\n  i = i + 1\nend\ns\n"
      )}", 6
    ],
    "impl method calls a module function and a generic function" => [
      "module M\n  def inc(x: Int): Int\n    x + 1\n  end\nend\ndef id[T](x: T): T\n  x\nend\n" \
      "interface I\n  def go(x: Int): Int\nend\nstruct S\n  v: Int\nend\n" \
      "impl I for S\n  def go(x: Int): Int\n    M::inc(id[Int](x)) + self.v\n  end\nend\n" \
      "#{InterfacePrograms.main_text("S.new(v: 10).go(5)\n")}", 16
    ],
    "recursive method through self" => [
      "interface C\n  def down(n: Int): Int\nend\nstruct S\n  k: Int\nend\n" \
      "impl C for S\n  def down(n: Int): Int\n    if n == 0\n      self.k\n    else\n      self.down(n - 1) + 1\n    " \
      "end\n  end\nend\n" \
      "#{InterfacePrograms.main_text("S.new(k: 7).down(10)\n")}", 17
    ]
  }.freeze

  def self.slug(name) = name.tr(" ", "_")

  CASES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      ref, vm = both(text)
      refute ref.trapped?, name
      refute vm.trapped?, name
      assert_equal expected, ref.value
      assert_equal expected, vm.value
      stressed = Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(compile(text))
      assert_equal expected, stressed.value, "GC stress changed the result"
    end
  end

  def test_trap_in_a_method_agrees_in_code_and_position
    text = "interface D\n  def div(d: Int): Int\nend\nstruct S\n  v: Int\nend\n" \
           "impl D for S\n  def div(d: Int): Int\n    self.v / d\n  end\nend\n#{main_of('S.new(v: 5).div(0)')}"
    ref, vm = both(text)
    assert ref.trapped?
    assert vm.trapped?
    assert_equal "LUMA-R001", ref.trap.code
    assert_equal ref.trap.code, vm.trap.code
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end

  def test_stack_overflow_in_a_recursive_method_agrees
    text = "interface C\n  def loop_forever(n: Int): Int\nend\nstruct S\n  k: Int\nend\n" \
           "impl C for S\n  def loop_forever(n: Int): Int\n    self.loop_forever(n + 1)\n  end\nend\n" \
           "#{main_of('S.new(k: 1).loop_forever(0)')}"
    ref, vm = both(text)
    assert_equal "LUMA-R002", ref.trap.code
    assert_equal ref.trap.code, vm.trap.code
  end

  def test_compiled_functions_carry_the_method_names
    names = compile(PROGRAM).functions.map(&:name)
    assert_equal ["Circle@Shape.area", "Circle@Shape.scale", "Rect@Shape.area", "Rect@Shape.scale", "main"], names.sort
  end

  def test_interface_program_passes_the_verifier_and_round_trips_through_lbc
    program = compile(IO_PROGRAM)
    Luma::Bytecode::Verifier.new.verify(program)
    again, = Luma::Bytecode::Serializer.load(Luma::Bytecode::Serializer.dump(program))
    assert_equal program.functions.map(&:name), again.functions.map(&:name)
    assert_equal IO_VALUE, Luma::VM.new.run(again).value
  end

  def test_evaluator_runs_the_unchecked_ast_directly
    assert_equal PROGRAM_VALUE, Luma::Evaluator.new.evaluate(parse(PROGRAM)).value
  end

  def test_dispatch_is_static_in_the_bytecode
    # 呼出しは通常の CALL で、実行時の型検索の命令は無い(解決は静的。ADR 0016 第3節)。
    program = compile(PROGRAM)
    assert_includes program.instructions.map(&:opcode), :CALL
  end
end

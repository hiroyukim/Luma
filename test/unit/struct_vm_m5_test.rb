# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"
require "stringio"

# Issue #14(構造体)受け入れ条件: コード生成とVM。根拠: compiler_blueprint 3.4、3.6(評価順)、5節(命令・Verifier)、ADR 0013。
class StructVMM5Test < Minitest::Test
  include StructHelpers

  def test_constructor_and_field_access_compute_values
    assert_equal 20, run_vm(with_user("u = User.new(name: \"A\", age: 20)\nu.age")).value
    assert_equal 1, run_vm(with_user("bytesize(User.new(name: \"A\", age: 20).name)")).value
  end

  def test_struct_table_and_instructions
    prog = compile(with_user('User.new(name: "A", age: 20).age'))
    table = prog.structs.map { |s| [s.name, s.fields] }
    assert_equal [["User", [["name", :String], ["age", :Int]]]], table
    ops = prog.instructions.map(&:opcode)
    assert_equal %i[CONST CONST NEW_STRUCT GET_FIELD], ops[ops.index(:NEW_STRUCT) - 2, 4]
    assert_equal [0, 1], prog.instructions.find { |i| i.opcode == :GET_FIELD }.operand
    assert_equal 0, prog.instructions.find { |i| i.opcode == :NEW_STRUCT }.operand
  end

  def test_struct_values_are_immutable
    value = Luma::StructValue.new("User", ["A", 1])
    assert value.frozen?
    assert value.fields.frozen?
    assert_raises(FrozenError) { value.fields << 1 }
  end

  def test_struct_as_argument_return_and_local
    text = <<~LUMA
      struct Point
        x: Int
        y: Int
      end
      def shift(p: Point, d: Int): Point
        Point.new(x: p.x + d, y: p.y)
      end
      def main: Int
        p = Point.new(x: 1, y: 2)
        i = 0
        while i < 3
          p = shift(p, 10)
          i = i + 1
        end
        p.x * 100 + p.y
      end
    LUMA
    assert_equal 3102, run_vm(text).value
  end

  # 値は不変なので、同じ構造体を複数のローカルが共有しても書き換わらない。
  def test_sharing_is_unobservable
    text = with_user("a = User.new(name: \"A\", age: 1)\nb = a\na = User.new(name: \"B\", age: 2)\nb.age * 10 + a.age")
    assert_equal 12, run_vm(text).value
  end

  # 3.6: 評価順は左から右。引数の中のtrapは最初のものが勝つ。
  def test_constructor_arguments_evaluate_left_to_right
    text = with_user("User.new(name: \"\#{1 / 0}\", age: 2 % 0).age")
    result = run_vm(text)
    assert_equal "LUMA-R001", result.trap.code
    assert_equal text.index("1 / 0"), result.trap.primary_span.start_byte
  end

  def test_trap_in_field_access_object
    text = with_user("f(1 / 0).age").sub("def main",
                                         "def f(x: Int): User\n  User.new(name: \"\", age: x)\nend\ndef main")
    assert_equal "LUMA-R001", run_vm(text).trap.code
  end

  def test_trace_shows_struct_instructions
    io = StringIO.new
    Luma::VM.new(trace: io).run(compile(with_user('User.new(name: "A", age: 20).age')))
    assert_match(/NEW_STRUCT 0 +=> \[User\("A", 20\)\]/, io.string)
    assert_includes io.string, "GET_FIELD 0,1"
  end
end

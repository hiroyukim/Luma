# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"

# Issue #14(構造体)受け入れ条件: 参照評価器とVMの値・trapが一致する。
# 根拠: compiler_blueprint 13節(差分検証)、3.4、3.6(評価順)、ADR 0013。
class StructDifferentialM5Test < Minitest::Test
  include StructHelpers

  POINT = "struct Point\n  x: Int\n  y: Int\nend\n"

  PROGRAMS = {
    "basic" => ["#{USER}def main: Int\n  User.new(name: \"A\", age: 20).age\nend\n", 20],
    "string field" => ["#{USER}def main: Int\n  bytesize(User.new(name: \"日本\", age: 1).name)\nend\n", 6],
    "nested" => ["#{POINT}struct Line\n  a: Point\n  b: Point\nend\ndef main: Int\n  " \
                 "l = Line.new(a: Point.new(x: 1, y: 2), b: Point.new(x: 30, y: 40))\n  l.a.x + l.b.y\nend\n", 41],
    "function round trip" => ["#{POINT}def swap(p: Point): Point\n  Point.new(x: p.y, y: p.x)\nend\n" \
                              "def main: Int\n  q = swap(Point.new(x: 1, y: 2))\n  q.x * 10 + q.y\nend\n", 21],
    "loop rebuilds" => ["#{POINT}def main: Int\n  p = Point.new(x: 0, y: 0)\n  i = 0\n  while i < 5\n    " \
                        "p = Point.new(x: p.x + i, y: p.y + 1)\n    i = i + 1\n  end\n  p.x * 10 + p.y\nend\n", 105],
    "field in condition and interpolation" => [
      "#{USER}def main: Int\n  u = User.new(name: \"Z\", age: 3)\n  s = \"\#{u.name}\#{u.age}\"\n  " \
      "if u.age > 2\n    bytesize(s)\n  else\n    0\n  end\nend\n", 2
    ],
    "struct from if" => [
      "#{POINT}def main: Int\n  p = if 1 < 2\n    Point.new(x: 5, y: 6)\n  else\n    Point.new(x: 0, y: 0)\n  end\n  " \
      "p.y\nend\n", 6
    ],
    "arguments evaluated in order with side-effect free calls" => [
      "#{POINT}def id(n: Int): Int\n  n\nend\ndef main: Int\n  Point.new(x: id(1), y: id(2) + id(3)).y\nend\n", 5
    ],
    "bool and unit fields" => [
      "struct Flags\n  on: Bool\n  nothing: Unit\nend\ndef main: Int\n  f = Flags.new(on: true, nothing: ())\n  " \
      "if f.on\n    1\n  else\n    2\n  end\nend\n", 1
    ],
    "bytes field" => [
      "struct B\n  data: Bytes\nend\ndef main: Int\n  byte_length(B.new(data: to_bytes(\"héllo\")).data)\nend\n", 6
    ]
  }.freeze

  TRAPS = {
    "division in argument" => "#{POINT}def main: Int\n  Point.new(x: 1 / 0, y: 2).x\nend\n",
    "first trap wins in argument order" => "#{POINT}def main: Int\n  Point.new(x: 1 % 0, y: 2 / 0).y\nend\n",
    "trap in receiver of field access" =>
      "#{POINT}def f(n: Int): Point\n  Point.new(x: 10 / n, y: 0)\nend\ndef main: Int\n  f(0).x\nend\n",
    "trap in nested constructor" =>
      "#{POINT}struct L\n  a: Point\nend\ndef main: Int\n  L.new(a: Point.new(x: 0, y: 5 / 0)).a.x\nend\n",
    "stack overflow while building" =>
      "#{POINT}def f(p: Point): Point\n  f(Point.new(x: p.x + 1, y: 0))\nend\n" \
      "def main: Int\n  f(Point.new(x: 0, y: 0)).x\nend\n"
  }.freeze

  PROGRAMS.each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_').tr('-', '_')}") do
      ref, vm = both(text)
      refute ref.trapped?, name
      assert_equal expected, ref.value
      assert_equal expected, vm.value
    end
  end

  TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{name.tr(' ', '_')}") do
      ref, vm = both(text)
      assert ref.trapped?, name
      assert_equal ref.trap, vm.trap
      assert vm.trapped?
    end
  end

  def test_trap_span_is_first_in_source_order
    text = TRAPS["first trap wins in argument order"]
    ref, vm = both(text)
    assert_equal text.index("1 % 0"), ref.trap.primary_span.start_byte
    assert_equal ref.trap.primary_span, vm.trap.primary_span
  end
end

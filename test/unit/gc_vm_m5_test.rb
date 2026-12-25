# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"

# Issue #15 受け入れ条件: VMが自作ヒープを使い、--gc-stress(毎割当て回収)でも通常実行・参照評価器と同じ結果になる。
# 根拠: compiler_blueprint 7節(安全点・ルート)、13節(差分検証)、ADR 0014。
class GCVMM5Test < Minitest::Test
  include StructHelpers

  POINT = "struct Point\n  x: Int\n  y: Int\nend\n"
  LINE = "struct Line\n  a: Point\n  b: Point\n  tag: String\nend\n"

  PROGRAMS = {
    "string concat in loop" => "def main: Int\n  s = \"a\"\n  i = 0\n  while i < 20\n    " \
                               "s = \"\#{s}b\"\n    i = i + 1\n  end\n  bytesize(s)\nend\n",
    "nested structs" => "#{POINT}#{LINE}def main: Int\n  l = Line.new(a: Point.new(x: 1, y: 2), " \
                        "b: Point.new(x: 30, y: 40), tag: \"t\")\n  l.a.x + l.b.y + bytesize(l.tag)\nend\n",
    "struct rebuilt in loop" => "#{POINT}def main: Int\n  p = Point.new(x: 0, y: 0)\n  i = 0\n  while i < 50\n    " \
                                "p = Point.new(x: p.x + i, y: p.y + 1)\n    i = i + 1\n  end\n  p.x * 100 + p.y\nend\n",
    "args and return" => "#{POINT}def shift(p: Point, d: Int): Point\n  Point.new(x: p.x + d, y: p.y)\nend\n" \
                         "def main: Int\n  p = Point.new(x: 1, y: 2)\n  i = 0\n  while i < 10\n    " \
                         "p = shift(p, 3)\n    i = i + 1\n  end\n  p.x\nend\n",
    "bytes and to_s" => "def main: Int\n  b = to_bytes(\"日本\#{1 + 2}\")\n  " \
                        "byte_length(b) + scalar_count(\"日本\")\nend\n",
    "struct result value" => "#{USER}def main: Int\n  u = User.new(name: \"Ada\", age: 30)\n  " \
                             "v = User.new(name: \"\#{u.name}!\", age: u.age + 1)\n  bytesize(v.name) + v.age\nend\n",
    "trap with live objects" => "#{POINT}def main: Int\n  p = Point.new(x: 1, y: 0)\n  s = \"live\"\n  " \
                                "p.x / p.y + bytesize(s)\nend\n"
  }.freeze

  def stress_vm = Luma::VM.new(heap: Luma::Heap.new(stress: true), record_history: true)

  def run_all(text)
    ast = parse(text)
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(ast))
    [Luma::Evaluator.new.evaluate(ast), Luma::VM.new(record_history: true).run(program), stress_vm.run(program)]
  end

  def outcome(result) = [result.value, result.trap ? result.trap.code : "none"]

  # 受け入れ条件: --gc-stress で通常実行と同じ結果(値・trap・値スタック履歴)。参照評価器とも一致。
  def test_stress_matches_normal_run_and_reference_evaluator
    PROGRAMS.each do |name, text|
      reference, normal, stress = run_all(text)
      assert_equal outcome(reference), outcome(normal), name
      assert_equal outcome(normal), outcome(stress), name
      assert_equal normal.stack_history, stress.stack_history, name
    end
  end

  def test_stress_actually_collects_at_every_allocation
    vm = stress_vm
    vm.run(compile(PROGRAMS.fetch("struct rebuilt in loop")))
    stats = vm.heap.stats
    assert_operator stats.allocations, :>, 50
    assert_equal stats.allocations, stats.collections
    assert_operator stats.reclaimed, :>, 0
  end

  # 小さいしきい値でも通常のGCが生存値(スタック・ローカル・引数)を壊さない。
  def test_threshold_gc_reclaims_garbage_and_keeps_live_values
    text = PROGRAMS.fetch("args and return")
    vm = Luma::VM.new(heap: Luma::Heap.new(threshold: 4))
    result = vm.run(compile(text))
    assert_equal 31, result.value
    assert_operator vm.heap.stats.reclaimed, :>, 0
    assert_operator vm.heap.size, :<, vm.heap.stats.allocations
  end

  # 値の結果は実行後にRubyの値へ戻して返す(ObjRefを外へ漏らさない)。
  def test_result_value_is_materialized
    text = "#{USER}def make(n: Int): User\n  User.new(name: \"Ada\", age: n)\nend\ndef main: Int\n  make(1).age\nend\n"
    assert_equal 1, run_vm(text).value
    result = run_vm("def main: Int\n  1\nend\n")
    refute_kind_of Luma::ObjRef, result.value
    prog = compile("\"héllo\"")
    assert_equal "héllo", Luma::VM.new.run(prog).value
    assert_equal "héllo", stress_vm.run(prog).value
  end

  # Host一時ルート(VM内で割当て中に使う)が実行後に残らない。
  def test_vm_leaves_no_temp_roots
    vm = stress_vm
    vm.run(compile(PROGRAMS.fetch("bytes and to_s")))
    assert_equal 0, vm.heap.temp_root_count
  end

  def test_trace_output_is_the_same_under_stress
    text = PROGRAMS.fetch("nested structs")
    a = StringIO.new
    b = StringIO.new
    Luma::VM.new(trace: a).run(compile(text))
    Luma::VM.new(trace: b, heap: Luma::Heap.new(stress: true)).run(compile(text))
    assert_equal a.string, b.string
    refute_empty a.string
  end
end

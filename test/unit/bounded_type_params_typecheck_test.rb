# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "m8_helpers"
require "interface_programs"

# Issue #74: 境界つき型パラメータ `[T: Iface]` の型検査と単相化時の境界検査(C0)。
# 根拠: ADR 0080 決定 #36、ADR 0085、ADR 0087(暫定)、ADR 0022(上限)、ADR 0026(静的解決・T001・T060)。
# 受け入れ条件の節番号は Issue #74 本文の項目 1〜6。
module BoundedProgramHelpers
  include M8Helpers
  include InterfacePrograms

  AREA_OF = "def area_of[T: Shape](x: T): Int\n  x.area()\nend\n"
  SCALED = "def scaled[T: Shape](x: T, k: Int): Int\n  x.scale(k) + x.area()\nend\n"

  def program(decls, body) = "#{SHAPE}#{RECT}#{CIRCLE}#{decls}#{InterfacePrograms.main_text(body)}"
end

# 項目1〜3(検査と診断)。
class BoundedTypeParamsTypecheckTest < Minitest::Test
  include BoundedProgramHelpers

  # --- 項目1: 境界のメソッド呼出しは通り、境界にないメソッドは T001 ---

  def test_bounded_method_call_type_checks
    text = program(AREA_OF, "area_of[Rect](Rect.new(w: 2, h: 3))\n")
    assert_equal :Int, check(text).children.find { |c| c.node.name == "main" }.type
  end

  def test_bounded_method_with_arguments_and_result_type
    text = program(SCALED, "scaled[Circle](Circle.new(r: 1), 2)\n")
    assert_equal ["scaled[Circle]"], check(text).children.map { |c| c.node.name }.grep(/scaled/)
  end

  def test_method_outside_the_bound_is_t001
    text = program("def bad[T: Shape](x: T): Int\n  x.perimeter()\nend\n", "0\n")
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "x", span_text(text, diag)
  end

  def test_method_of_another_interface_is_t001
    text = "#{SHAPE}interface Other\n  def go: Int\nend\n" \
           "def bad[T: Shape](x: T): Int\n  x.go()\nend\n#{main_of('0')}"
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_bound_method_argument_type_is_checked_t001
    text = program("def bad[T: Shape](x: T): Int\n  x.scale(true)\nend\n", "0\n")
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_bound_method_argument_count_is_t009
    text = program("def bad[T: Shape](x: T): Int\n  x.scale()\nend\n", "0\n")
    assert_equal "LUMA-T009", error_of(text).code
  end

  def test_unbounded_parameter_still_cannot_call_methods
    text = program("def bad[T](x: T): Int\n  x.area()\nend\n", "0\n")
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_body_is_validated_even_when_never_used
    text = program("def bad[T: Shape](x: T): Int\n  x + 1\nend\n", "0\n")
    assert_equal "LUMA-T001", error_of(text).code
  end

  def test_each_parameter_has_its_own_bound
    text = "interface Reader\n  def read: Int\nend\ninterface Writer\n  def write(v: Int): Int\nend\n" \
           "struct Src\n  n: Int\nend\nstruct Dst\n  n: Int\nend\n" \
           "impl Reader for Src\n  def read: Int\n    self.n\n  end\nend\n" \
           "impl Writer for Dst\n  def write(v: Int): Int\n    self.n + v\n  end\nend\n" \
           "def copy[R: Reader, W: Writer](r: R, w: W): Int\n  w.write(r.read())\nend\n" \
           "#{main_of('copy[Src, Dst](Src.new(n: 5), Dst.new(n: 100))')}"
    assert_equal 105, run_reference(text).value
    assert_equal 105, run_vm(text).value
    swapped = text.sub("copy[Src, Dst](Src.new(n: 5), Dst.new(n: 100))",
                       "copy[Dst, Src](Dst.new(n: 5), Src.new(n: 100))")
    assert_equal "LUMA-T071", error_of(swapped).code
  end

  def test_bounded_function_can_call_another_bounded_function_with_its_own_parameter
    decls = "#{AREA_OF}def twice[T: Shape](x: T): Int\n  area_of[T](x) * 2\nend\n"
    text = program(decls, "twice[Rect](Rect.new(w: 2, h: 3))\n")
    assert_equal 12, run_vm(text).value
  end

  def test_unbounded_parameter_cannot_be_passed_to_a_bounded_function
    text = program("#{AREA_OF}def bad[U](x: U): Int\n  area_of[U](x)\nend\n", "0\n")
    assert_equal "LUMA-T071", error_of(text).code
  end

  # --- 項目2: 境界の名前がインターフェースでない・未定義 ---

  def test_undefined_bound_is_t060_at_the_bound_name
    text = "def f[T: Nope](x: T): Int\n  1\nend\n#{main_of('0')}"
    diag = assert_diag("LUMA-T060", text, "Nope")
    assert_includes diag.message, "Nope"
  end

  def test_struct_name_as_bound_is_t060
    text = "#{RECT_ONLY}def f[T: Rect](x: T): Int\n  1\nend\n#{main_of('0')}"
    assert_diag("LUMA-T060", text, "Rect")
  end

  def test_builtin_type_as_bound_is_t060
    assert_diag("LUMA-T060", "def f[T: Int](x: T): Int\n  1\nend\n#{main_of('0')}", "Int")
  end

  RECT_ONLY = "struct Rect\n  w: Int\nend\n"

  # --- 項目3: 型引数が境界を impl していなければ呼出し位置で T071 ---

  def test_type_without_impl_is_t071_at_the_call
    text = program(AREA_OF, "area_of[Rect](Rect.new(w: 1, h: 1)) + area_of[Plain](Plain.new(v: 1))\n")
    text = "struct Plain\n  v: Int\nend\n#{text}"
    diag = assert_diag("LUMA-T071", text, "area_of[Plain](Plain.new(v: 1))")
    assert_includes diag.message, "Plain"
    assert_includes diag.message, "Shape"
  end

  def test_builtin_type_argument_is_t071
    text = program(AREA_OF, "area_of[Int](1)\n")
    assert_diag("LUMA-T071", text, "area_of[Int](1)")
  end

  def test_array_type_argument_is_t071
    text = program(AREA_OF, "area_of[Array[Int]]([1])\n")
    assert_equal "LUMA-T071", error_of(text).code
  end

  def test_type_implementing_another_interface_only_is_t071
    other = "interface Other\n  def go: Int\nend\nstruct O\n  v: Int\nend\n" \
            "impl Other for O\n  def go: Int\n    1\n  end\nend\n"
    text = other + program(AREA_OF, "area_of[O](O.new(v: 1))\n")
    assert_equal "LUMA-T071", error_of(text).code
  end

  def test_unused_bounded_function_does_not_check_bounds
    assert_equal 0, run_vm(program(AREA_OF, "0\n")).value
  end
end

# 項目4〜6(単相化後の解決・実行系の一致・上限)。
class BoundedTypeParamsExecutionTest < Minitest::Test
  include BoundedProgramHelpers

  # --- 項目4: 単相化後は具体型の impl メソッドへ静的に解決。バイトコード形式は不変 ---

  def test_specialized_body_calls_the_concrete_impl_function
    text = program(AREA_OF, "area_of[Rect](Rect.new(w: 2, h: 3)) + area_of[Circle](Circle.new(r: 1))
")
    instances = check(text).children.select { |c| c.node.name.start_with?("area_of[") }
    calls = instances.to_h { |c| [c.node.name, find_calls(c)] }
    assert_equal({ "area_of[Rect]" => ["Rect@Shape.area"], "area_of[Circle]" => ["Circle@Shape.area"] }, calls)
    assert_equal 9, run_vm(text).value
  end

  def test_bytecode_has_only_ordinary_functions
    text = program(AREA_OF, "area_of[Rect](Rect.new(w: 2, h: 3))\n")
    names = compile(text).functions.map(&:name)
    assert_includes names, "area_of[Rect]"
    assert_includes names, "Rect@Shape.area"
    refute(names.any? { |n| n.include?("Shape]") })
  end

  def find_calls(typed)
    found = []
    walk = lambda do |node|
      found << node.node.name if node.node.is_a?(Luma::AST::Call) && node.node.name.include?("@")
      node.children.each { |child| walk.call(child) if child.respond_to?(:children) }
    end
    walk.call(typed)
    found
  end

  # --- 項目5: 参照評価器・VM・MIR/SSA/opt・gc-stress の一致 ---

  CASES = {
    "one bound" => [
      "#{AREA_OF}#{SCALED}", "area_of[Rect](Rect.new(w: 3, h: 4)) + scaled[Circle](Circle.new(r: 2), 5)", 41
    ],
    "loop calling bound method" => [
      AREA_OF, "i = 0\ns = 0\nwhile i < 5\n  s = s + area_of[Rect](Rect.new(w: i, h: 2))\n  i = i + 1\nend\ns", 20
    ],
    "bound function calling bound function" => [
      "#{AREA_OF}def twice[T: Shape](x: T): Int\n  area_of[T](x) * 2\nend\n", "twice[Circle](Circle.new(r: 2))", 24
    ]
  }.freeze

  def all_results(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    opt = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    {
      "evaluator" => run_reference(text), "ast-vm" => run_ast_vm(text), "mir-vm" => run_vm_of(plain),
      "ssa-vm" => run_vm_of(ssa_program), "opt-vm" => run_vm_of(opt), "mir-interp" => run_interp_of(plain),
      "gc-stress-vm" => Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(compile(text))
    }
  end

  def assert_agree(text, expected)
    all_results(text).each do |name, result|
      refute result.trapped?, name
      assert_equal expected, result.value, name
    end
  end

  CASES.each do |name, (decls, body, expected)|
    define_method("test_all_executors_agree_#{name.tr(' ', '_')}") do
      assert_agree(program(decls, "#{body}\n"), expected)
    end
  end

  def test_trap_inside_a_bound_method_agrees
    decls = "struct Z\n  d: Int\nend\nimpl Shape for Z\n  def area: Int\n    10 / self.d\n  end\n  " \
            "def scale(k: Int): Int\n    k\n  end\nend\n#{AREA_OF}"
    text = program(decls, "area_of[Z](Z.new(d: 0))\n")
    results = all_results(text)
    results.each_value { |r| assert r.trapped?, r }
    assert_equal ["LUMA-R001"], results.values.map { |r| r.trap.code }.uniq
  end

  # 固定seedの擬似ランダム比較(正しさの証明ではない)。
  def random_term(rng)
    type, init = rng.rand(2).zero? ? ["Rect", "w: #{rng.rand(5)}, h: #{rng.rand(5)}"] : ["Circle", "r: #{rng.rand(5)}"]
    value = "#{type}.new(#{init})"
    rng.rand(2).zero? ? "area_of[#{type}](#{value})" : "scaled[#{type}](#{value}, #{rng.rand(6)})"
  end

  def test_seeded_random_programs_agree
    rng = Random.new(74)
    10.times do
      text = program("#{AREA_OF}#{SCALED}", "#{Array.new(3) { random_term(rng) }.join(' + ')}
")
      results = all_results(text)
      reference = results.fetch("evaluator").value
      results.each { |name, r| assert_equal reference, r.value, "#{name}: #{text}" }
    end
  end

  # --- 項目6: 単相化の上限(深さ8)の既存診断が保たれる ---

  def test_nesting_deeper_than_eight_is_t022
    fns = (1..9).map do |i|
      body = i == 9 ? "x.area()" : "g#{i + 1}[T](x)"
      "def g#{i}[T: Shape](x: T): Int\n  #{body}\nend\n"
    end.join
    text = program(fns, "g1[Rect](Rect.new(w: 1, h: 1))\n")
    assert_equal "LUMA-T022", error_of(text).code
  end

  def test_nesting_of_eight_is_allowed
    fns = (1..8).map do |i|
      body = i == 8 ? "x.area()" : "g#{i + 1}[T](x)"
      "def g#{i}[T: Shape](x: T): Int\n  #{body}\nend\n"
    end.join
    assert_equal 1, run_vm(program(fns, "g1[Rect](Rect.new(w: 1, h: 1))\n")).value
  end
end

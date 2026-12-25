# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "array_helpers"

# Issue #14(Array)受け入れ条件: 型検査。根拠: compiler_blueprint 3.4(単一要素型)、ADR 0016 第1節
# (添字はInt式、名前解決で区別)、ADR 0017(型・リテラル・メソッド・診断code T024/T025)。
class ArrayTypecheckM5Test < Minitest::Test
  include ArrayHelpers

  def type_of(text) = Luma::TypeChecker.new.check(parse(text)).type

  def span_text(text, diag) = text.byteslice(diag.primary_span.start_byte...diag.primary_span.end_byte)

  def code_of_body(body) = error_of(main_of(body)).code

  def test_literal_type_is_array_of_element_type
    assert_equal :"Array[Int]", type_of("[1, 2, 3]")
    assert_equal :"Array[String]", type_of('["a"]')
    assert_equal :"Array[Array[Int]]", type_of("[[1], [2]]")
  end

  def test_index_and_methods_types
    assert_equal :Int, type_of("[1, 2][0]")
    assert_equal :Unit, type_of("[1].push(2)")
    assert_equal :Unit, type_of("[1].set(0, 2)")
  end

  def test_declared_empty_array_is_accepted
    typed = Luma::TypeChecker.new.check(parse(main_of("xs: Array[Int] = []\n0")))
    declare = typed.children.first.children.first.children.first
    assert_equal :"Array[Int]", declare.children.first.type
  end

  def test_array_types_in_params_returns_and_struct_fields
    text = "struct S\n  items: Array[Int]\nend\ndef f(xs: Array[Int]): Array[Int]\n  xs\nend\n" \
           "def main: Int\n  s = S.new(items: f([1, 2]))\n  s.items[1]\nend\n"
    typed = Luma::TypeChecker.new.check(parse(text))
    assert_equal :Int, typed.children.last.children.first.children.last.type
  end

  def test_mixed_element_types_are_rejected_at_the_offending_element
    text = main_of("[1, true]")
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "true", span_text(text, diag)
  end

  def test_index_must_be_int
    text = main_of("xs = [1]\nxs[true]")
    diag = error_of(text)
    assert_equal "LUMA-T001", diag.code
    assert_equal "true", span_text(text, diag)
  end

  def test_index_target_must_be_array
    assert_equal "LUMA-T001", code_of_body("n = 1\nn[0]")
    assert_equal "LUMA-T001", code_of_body("s = \"abc\"\ns[0]")
  end

  # ADR 0016 第1節: 関数名への添字は、ローカルの配列ではないので未定義の変数(型適用そのものはジェネリクスの単位)
  def test_index_on_a_function_name_is_an_undefined_variable
    assert_equal "LUMA-T002", error_of("def f(x: Int): Int\n  x\nend\ndef main: Int\n  f[0]\nend\n").code
  end

  def test_push_and_set_element_types
    assert_equal "LUMA-T001", code_of_body("xs = [1]\nxs.push(true)")
    assert_equal "LUMA-T001", code_of_body("xs = [1]\nxs.set(0, \"a\")")
    assert_equal "LUMA-T001", code_of_body("xs = [1]\nxs.set(false, 1)")
  end

  def test_method_errors
    assert_equal "LUMA-T009", code_of_body("xs = [1]\nxs.push()")
    assert_equal "LUMA-T009", code_of_body("xs = [1]\nxs.set(0)")
    # `pop` は ADR 0058・0059 で定義された。未知のメソッドの例は別の名前にする(仕様の変更による期待値の更新)。
    assert_equal "LUMA-T002", code_of_body("xs = [1]\nxs.size()")
    assert_equal "LUMA-T001", code_of_body("n = 1\nn.push(1)")
  end

  # ADR 0017: 空配列の型は宣言からだけ決まる
  def test_empty_literal_needs_a_declared_type
    text = main_of("xs = []\n0")
    diag = error_of(text)
    assert_equal "LUMA-T025", diag.code
    assert_equal "[]", span_text(text, diag)
    assert_equal "LUMA-T025", code_of_body("[].push(1)\n0")
  end

  def test_declared_type_must_match
    assert_equal "LUMA-T001", code_of_body("xs: Array[Int] = [true]")
    assert_equal "LUMA-T001", code_of_body("xs: Array[Int] = [\"a\"]\n0")
    assert_equal "LUMA-T001", code_of_body("xs: Int = []")
  end

  def test_array_types_are_not_interchangeable
    assert_equal "LUMA-T001", code_of_body("xs: Array[Int] = [1]\nys: Array[Bool] = xs\n0")
    assert_equal "LUMA-T004", code_of_body("xs = [1]\nxs = [true]\n0")
  end

  def test_type_argument_errors
    assert_equal "LUMA-T024", error_of("def f(xs: Array): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
    assert_equal "LUMA-T024", error_of("def f(xs: Int[Int]): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
    assert_equal "LUMA-T002", error_of("def f(xs: Array[Nope]): Int\n  0\nend\ndef main: Int\n  0\nend\n").code
  end

  def test_array_is_a_reserved_type_name
    assert_equal "LUMA-T005", error_of("struct Array\n  x: Int\nend\ndef main: Int\n  0\nend\n").code
  end

  def test_arrays_cannot_be_compared_interpolated_or_used_as_conditions
    assert_equal "LUMA-T001", code_of_body("[1] == [1]")
    assert_equal "LUMA-T001", code_of_body("\"\#{[1]}\"")
    assert_equal "LUMA-T006", code_of_body("if [true]\n  1\nelse\n  2\nend")
  end

  def test_array_main_return_is_rejected
    error = assert_raises(Luma::CompileError) { Luma::Entry.find_main(parse("def main: Array[Int]\n  [1]\nend\n")) }
    assert_equal "LUMA-T012", error.diagnostic.code
  end
end

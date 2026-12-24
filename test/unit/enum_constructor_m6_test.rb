# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_helpers"

# Issue #16 受け入れ条件: コンストラクタ(標準preludeに相当する宣言)の型検査と名前の規則。
# 根拠: compiler_blueprint 3.4(列挙型は公称型)、3.3(裸の識別子はローカル参照)、ADR 0018。
class EnumConstructorM6Test < Minitest::Test
  include EnumHelpers

  # ADR 0018: コンストラクタの引数の個数と型。引数を取るコンストラクタは裸の名前では使えない。
  def test_constructor_argument_count_and_types
    assert_equal "LUMA-T009", error_of(with_shape("area(Circle(1, 2))")).code
    assert_equal "LUMA-T009", error_of(with_shape("area(Rect(1))")).code
    assert_equal "LUMA-T009", error_of(with_shape("area(Empty(1))")).code
    assert_equal "LUMA-T001", error_of(with_shape("area(Circle(true))")).code
    assert_equal "LUMA-T009", error_of(with_shape("area(Circle)")).code
  end

  def test_constructor_type_does_not_convert
    assert_equal "LUMA-T007", error_of(with_shape("Circle(1)")).code # main は Int を返す
    assert_equal "LUMA-T001", error_of(with_shape("area(1)")).code
  end

  # 3.1: 等値比較は Int と Bool だけ。列挙型は条件・補間にも使えない(表示変換と等値比較は未対応)。
  def test_enum_values_do_not_support_equality_condition_or_interpolation
    assert_equal "LUMA-T001", error_of(with_shape("if Empty == Empty\n  1\nelse\n  2\nend")).code
    assert_equal "LUMA-T006", error_of(with_shape("if Empty\n  1\nelse\n  2\nend")).code
    assert_equal "LUMA-T001", error_of(with_shape("bytesize(\"\#{Empty}\")")).code
  end

  # ADR 0018: 型名とコンストラクタ名は全体で一意。組込み型名・構造体名・関数名とも衝突させない。
  def test_t005_duplicate_names
    assert_equal "LUMA-T005", error_of("enum E\n  A\nend\nenum E\n  B\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("enum E\n  A\n  A(Int)\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("enum E\n  A\nend\nenum F\n  A\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("enum E\n  A\nend\nstruct E\n  n: Int\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("enum Int\n  A\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("enum E\n  A\nend\ndef A: Int\n  0\nend\n#{main_of('0')}").code
  end

  def test_t005_local_with_a_constructor_name
    assert_equal "LUMA-T005", error_of("enum E\n  A\nend\n#{main_of("A = 1\n0")}").code
    assert_equal "LUMA-T005", error_of("enum E\n  A\nend\ndef f(A: Int): Int\n  0\nend\n#{main_of('0')}").code
  end

  def test_t002_undefined_enum_type_in_declaration_and_annotation
    assert_equal "LUMA-T002", error_of("enum E\n  A(Missing)\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T002", error_of("def f(x: Nope): Int\n  0\nend\n#{main_of('0')}").code
  end

  # 式モード(def の無いプログラム)でも、列挙型が無ければ case の対象は列挙型でないとして拒否する。
  def test_case_in_single_expression_program_without_enum_is_t018
    assert_equal "LUMA-T018", error_of("case 1\nin Foo\n  0\nelse\n  1\nend").code
  end
end

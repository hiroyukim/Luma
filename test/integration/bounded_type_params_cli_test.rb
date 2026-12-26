# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"
require "json"

# Issue #73: 境界つき型パラメータの CLI(別プロセス、--disable-gems)。根拠: ADR 0080、ADR 0085(暫定)。
class BoundedTypeParamsCLITest < Minitest::Test
  include EnumCLIHelpers

  BOUNDED = "def f[T: Shape](x: T): Int\n  1\nend\n"

  def test_ast_json_has_bounds_and_exits_zero
    out, err, status = run_text(BOUNDED, "ast", "--json")
    assert_equal [0, ""], [status, err]
    definition = JSON.parse(out)["children"].first
    assert_equal({ "T" => "Shape" }, definition["bounds"])
    assert_equal "TypeRef", definition["children"].first["type"]
  end

  def test_ast_text_shows_the_bound
    out, err, status = run_text(BOUNDED, "ast")
    assert_equal [0, ""], [status, err]
    assert_includes out, "Shape"
  end

  def test_multiple_bounds_are_reported_with_position
    out, err, status = run_text("def f[T: A + B](x: T): Int\n  1\nend\n", "ast")
    assert_equal [2, ""], [status, out]
    assert_match(/prog\.lm:1:12: error\[LUMA-P008\]/, err)
  end

  # Issue #74: 境界の名前が未定義なら T060(T070 の「未対応」ではなくなった)。
  def test_run_reports_an_undefined_bound_name
    out, err, status = run_text("#{BOUNDED}def main: Int\n  f[Int](1)\nend\n", "run")
    assert_equal [2, ""], [status, out]
    assert_match(/prog\.lm:1:10: error\[LUMA-T060\]/, err)
  end

  # Issue #74 項目3・5: impl が無い型引数は T071。実行系は --via と --gc-stress で同じ値(別プロセス、--disable-gems)。
  # test/**/*.lm は C0/C1 の差分テストが全件読むので、境界つきの例(C1 は未対応)は .lm ファイルにせず文字列で持つ。
  EXAMPLE_TEXT = <<~LUMA
    # 境界つき型パラメータ(ADR 0080・0087)。T は Shape の impl を持つ型だけ。型引数は明示する。
    interface Shape
      def area: Int
    end

    struct Rect
      w: Int
      h: Int
    end

    struct Circle
      r: Int
    end

    impl Shape for Rect
      def area: Int
        self.w * self.h
      end
    end

    impl Shape for Circle
      def area: Int
        self.r * self.r * 3
      end
    end

    def double_area[T: Shape](x: T): Int
      x.area() * 2
    end

    def main: Int
      double_area[Rect](Rect.new(w: 2, h: 3)) + double_area[Circle](Circle.new(r: 1))
    end
  LUMA

  def test_run_with_every_executor_gives_the_same_value
    vias = %w[ast mir mir-interp ssa ssa-interp opt opt-interp].map { |v| ["--via", v] }
    [[], %w[--gc-stress], *vias].each do |flags|
      out, err, status = run_text(EXAMPLE_TEXT, "run", *flags)
      assert_equal [0, "", 18], [status, err, out.to_i], flags.join(" ")
    end
  end

  def test_run_reports_a_missing_impl_at_the_call
    text = EXAMPLE_TEXT.sub("double_area[Circle](Circle.new(r: 1))", "double_area[Int](1)")
    out, err, status = run_text(text, "run")
    assert_equal [2, ""], [status, out]
    assert_match(/error\[LUMA-T071\].*'Int'.*'Shape'/, err)
  end

  # 境界のない既存の ast 出力は変わらない(Issue #73 受け入れ条件2)。全 examples のバイト比較は実装時に手元で行い
  # (報告に記載)、ここでは、ジェネリックな関数を含む例に `bounds` が現れないことだけを軽く検査する。
  def test_generic_example_ast_json_has_no_bounds_key
    out, _err, status = run_luma("ast", File.join(ROOT, "examples/generics.lm"), "--json")
    assert_equal 0, status
    refute_includes out, "\"bounds\""
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "interface_programs"
require "interface_io_programs"

# Issue #22 の受け入れ条件「個別仕様確定後の構文・型検査」「未実装メソッドの診断」。
# 根拠: ADR 0016 第3節(明示的実装のみ・構造的一致では満たさない・型とインターフェースの組ごとに1つ・解決は静的)、
# ADR 0026 第2〜3節(診断 T060〜T068)、compiler_blueprint 3.6節。
class InterfaceTypecheckM7Test < Minitest::Test
  include InterfacePrograms
  include InterfaceIoPrograms

  def test_valid_program_type_checks_and_method_call_has_the_return_type
    typed = check(PROGRAM)
    assert_equal :Unit, typed.type
    main = typed.children.find { |d| d.node.name == "main" }
    assert_equal :Int, main.type
  end

  def test_lowered_methods_are_checked_as_functions_with_an_implicit_self
    names = check(PROGRAM).children.map { |d| d.node.name }
    assert_includes names, "Rect@Shape.area"
    self_param = check(PROGRAM).children.find { |d| d.node.name == "Rect@Shape.scale" }.node.params.first
    assert_equal %w[self Rect], [self_param.name, self_param.type.name]
  end

  def test_declaration_order_does_not_matter
    text = "#{main_of('Rect.new(w: 1, h: 2).area()')}#{RECT}#{SHAPE}"
    assert_equal 2, both(text).last.value
  end

  def test_enum_can_implement_an_interface
    text = <<~LUMA
      interface Named
        def code: Int
      end
      enum Color
        Red
        Green
      end
      impl Named for Color
        def code: Int
          case self
          in Red
            1
          in Green
            2
          end
        end
      end
      #{main_of('Green.code() + Red.code()')}
    LUMA
    assert_equal 3, both(text).last.value
  end

  def test_empty_interface_and_empty_impl
    assert_equal 0, both("interface M\nend\nstruct S\n  x: Int\nend\nimpl M for S\nend\n#{main_of('0')}").last.value
  end

  def test_two_interfaces_may_share_a_type_when_method_names_differ
    assert_equal 2122, both(IO_PROGRAM).first.value
  end

  def test_t064_missing_method_lists_every_missing_name_at_the_impl
    impl = "impl Shape for Rect\n  def area: Int\n    1\n  end\nend\n"
    text = "#{SHAPE}struct Rect\n  w: Int\nend\n#{impl}#{main_of('0')}"
    diag = assert_diag("LUMA-T064", text, impl.chomp)
    assert_includes diag.message, "scale"
    refute_includes diag.message, "area"
  end

  def test_t064_missing_all_methods
    impl = "impl Shape for Rect\nend\n"
    diag = assert_diag("LUMA-T064", "#{SHAPE}struct Rect\n  w: Int\nend\n#{impl}#{main_of('0')}", impl.chomp)
    assert_includes diag.message, "area"
    assert_includes diag.message, "scale"
  end

  def test_structural_match_does_not_satisfy_an_interface
    # Rect は area/scale を持つ関数を定義していても、impl が無ければ呼べない(明示的実装のみ)。
    text = "#{SHAPE}struct Rect\n  w: Int\nend\n#{main_of('Rect.new(w: 1).area()')}"
    assert_diag("LUMA-T001", text, "Rect.new(w: 1)")
  end

  def test_t063_method_not_in_the_interface
    extra = "  def volume: Int\n    1\n  end\n"
    text = "interface I\n  def a: Int\nend\nstruct S\n  x: Int\nend\n" \
           "impl I for S\n  def a: Int\n    1\n  end\n#{extra}end\n#{main_of('0')}"
    assert_diag("LUMA-T063", text, extra.strip)
  end

  def test_t065_signature_mismatch_in_parameter_return_and_arity
    base = "interface I\n  def a(x: Int): Int\nend\nstruct S\n  v: Int\nend\n"
    {
      "def a(x: Bool): Int\n    1\n  end" => "param type",
      "def a(x: Int): Bool\n    true\n  end" => "return type",
      "def a: Int\n    1\n  end" => "arity",
      "def a(x: Int, y: Int): Int\n    1\n  end" => "arity+"
    }.each do |method, label|
      text = "#{base}impl I for S\n  #{method}\nend\n#{main_of('0')}"
      diag = error_of(text)
      assert_equal "LUMA-T065", diag.code, label
      assert_equal method, span_text(text, diag), label
    end
  end
end

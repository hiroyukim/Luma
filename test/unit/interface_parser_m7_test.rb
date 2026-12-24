# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "interface_programs"

# Issue #22 の受け入れ条件「個別仕様確定後の構文」(Lexer/Parser/AST)。
# 根拠: ADR 0016 第3節(`interface Name ... end` 本体なしのシグネチャ、`impl Iface for Type ... end`、`self` は暗黙)、
# ADR 0026 第1節。
class InterfaceParserM7Test < Minitest::Test
  include InterfacePrograms

  # --- Lexer: interface / impl は予約語、for は文脈で読む識別子(ADR 0026 第1節) ---

  def test_interface_and_impl_are_keywords_and_for_is_an_identifier
    tokens = lex("interface R\nend\nimpl R for T\nend\n")
    expected = %i[interface identifier newline end newline impl identifier identifier identifier newline end newline
                  eof]
    assert_equal expected, tokens.map(&:type)
    assert_equal "for", tokens[7].lexeme
  end

  # --- Parser / AST ---

  def test_interface_def_holds_signatures_without_bodies
    interface = items(SHAPE).first
    assert_instance_of Luma::AST::InterfaceDef, interface
    assert_equal "Shape", interface.name
    assert_equal %w[area scale], interface.signatures.map(&:name)
    assert_equal 0, interface.span.start_byte
    assert_equal SHAPE.chomp.bytesize, interface.span.end_byte
  end

  def test_method_signature_has_params_and_return_type
    scale = items(SHAPE).first.signatures.last
    assert_instance_of Luma::AST::MethodSig, scale
    assert_equal [%w[k], "Int"], [scale.params.map(&:name), scale.return_type.name]
  end

  def test_signature_span_covers_def_through_the_return_type
    text = "interface R\n  def read(max: Int): Result[Int, String]\nend\n"
    sig = items(text).first.signatures.first
    assert_equal "def read(max: Int): Result[Int, String]", span_text(text, Struct.new(:primary_span).new(sig.span))
  end

  def test_empty_interface_is_allowed
    assert_empty items("interface Marker\nend\n").first.signatures
  end

  def test_impl_def_holds_interface_type_and_methods
    text = "#{SHAPE}#{RECT}"
    impl = items(text).last
    assert_instance_of Luma::AST::ImplDef, impl
    assert_equal ["Shape", "Rect", %w[area scale]], [impl.interface, impl.type.name, impl.defs.map(&:name)]
    assert_instance_of Luma::AST::Def, impl.defs.first
    assert_equal "Shape", span_text(text, Struct.new(:primary_span).new(impl.interface_span))
    assert_equal "Rect", span_text(text, Struct.new(:primary_span).new(impl.type.span))
  end

  def test_definitions_mix_in_any_order_at_top_level
    kinds = items("#{RECT}#{SHAPE}#{main_of('0')}").map { |i| i.class.name.split("::").last }
    assert_equal(%w[StructDef ImplDef InterfaceDef Def], kinds.sort_by do |k|
      %w[StructDef ImplDef InterfaceDef Def].index(k)
    end)
    assert_equal 4, kinds.length
  end

  def test_method_call_on_self_is_a_method_call_node
    impl = items("#{SHAPE}#{RECT}").last
    call = impl.defs.last.body.statements.first.left
    assert_instance_of Luma::AST::MethodCall, call
    assert_equal "area", call.name
    assert_instance_of Luma::AST::Var, call.object
    assert_equal "self", call.object.name
  end

  def test_ast_text_form
    assert_equal "Interface(Shape, [Sig(area, [], Int), Sig(scale, [Param(k, Int)], Int)])", items(SHAPE).first.to_s
    assert_match(/\AImpl\(Shape, Rect, \[Def\(area/, items("#{SHAPE}#{RECT}").last.to_s)
  end

  # --- 構文エラー ---

  def test_p006_method_with_a_body_in_an_interface
    text = "interface R\n  def f: Int\n    1\n  end\nend\n"
    diag = parse_error_of(text)
    assert_equal "LUMA-P006", diag.code
    assert_equal "1", span_text(text, diag)
  end

  def test_p006_non_def_item_in_an_interface
    assert_equal "LUMA-P006", parse_error_of("interface R\n  x: Int\nend\n").code
  end

  def test_p006_non_def_item_in_an_impl
    assert_equal "LUMA-P006", parse_error_of("impl R for T\n  x = 1\nend\n").code
  end

  def test_p004_interface_without_end
    assert_equal "LUMA-P004", parse_error_of("interface R\n  def f: Int\n").code
  end

  def test_p004_impl_without_end
    assert_equal "LUMA-P004", parse_error_of("impl R for T\n  def f: Int\n    1\n  end\n").code
  end

  def test_p005_impl_without_for
    text = "impl R T\nend\n"
    diag = parse_error_of(text)
    assert_equal "LUMA-P005", diag.code
    assert_equal "T", span_text(text, diag)
  end

  def test_p005_lowercase_interface_name
    assert_equal "LUMA-P005", parse_error_of("interface reader\nend\n").code
  end

  def test_p005_interface_signature_without_return_type
    assert_equal "LUMA-P005", parse_error_of("interface R\n  def f(x: Int)\nend\n").code
  end
end

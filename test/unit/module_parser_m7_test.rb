# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "module_programs"

# Issue #19 の受け入れ条件「module ... end のLexer/Parser/AST」。
# 根拠: compiler_blueprint 3.6節(モジュール行: `module App` / 定義 / `end`、名前解決は `App::name(...)`)、ADR 0023。
class ModuleParserM7Test < Minitest::Test
  include ModulePrograms

  def first_statement(body) = items(main_of(body)).first.body.statements.first

  # --- Lexer(3.6節: `::` は修飾名の区切り) ---

  def test_double_colon_is_one_token_and_module_is_a_keyword
    tokens = lex("module App\nApp::f(1)\n")
    assert_equal %i[module identifier newline identifier colon_colon identifier lparen integer rparen newline eof],
                 tokens.map(&:type)
    assert_equal "::", tokens[4].lexeme
    assert_equal [14, 16], [tokens[4].span.start_byte, tokens[4].span.end_byte]
  end

  def test_single_colon_is_still_a_colon
    assert_equal %i[identifier colon identifier], lex("x: Int").map(&:type).first(3)
  end

  # --- Parser / AST(ADR 0023 第1節) ---

  def test_module_def_holds_its_functions
    mod = items(GEOMETRY).first
    assert_instance_of Luma::AST::ModuleDef, mod
    assert_equal "Geometry", mod.name
    assert_equal %w[square hyp2], mod.defs.map(&:name)
    assert_equal 0, mod.span.start_byte
    assert_equal GEOMETRY.chomp.bytesize, mod.span.end_byte
  end

  def test_empty_module_is_allowed
    assert_empty items("module Empty\nend\n").first.defs
  end

  def test_modules_and_other_definitions_mix_at_top_level
    kinds = items("#{GEOMETRY}struct P\n  x: Int\nend\n#{TOP_SQUARE}").map { |i| i.class.name.split("::").last }
    assert_equal %w[ModuleDef StructDef Def], kinds
  end

  def test_qualified_call_is_a_call_named_with_the_module
    call = first_statement("Geometry::square(3)")
    assert_instance_of Luma::AST::Call, call
    assert_equal "Geometry::square", call.name
    assert_equal 1, call.arguments.length
    text = main_of("Geometry::square(3)")
    assert_equal "Geometry::square(3)", text.byteslice(call.span.start_byte, call.span.end_byte - call.span.start_byte)
  end

  def test_qualified_call_with_block_and_type_arguments
    call = first_statement("Util::id[Int](1)")
    assert_equal "Util::id", call.name
    assert_equal ["Int"], call.type_args.map(&:name)
    blocked = first_statement("Util::each_twice(xs) do |x| x end")
    assert_equal "Util::each_twice", blocked.name
    refute_nil blocked.block
  end

  def test_ast_to_s_shows_module_and_qualified_call
    assert_equal "Program(Module(Geometry, [Def(square, [Param(x, Int)], Int, Block(Mul(Var(x), Var(x)))), " \
                 "Def(hyp2, [Param(a, Int), Param(b, Int)], Int, " \
                 "Block(Add(Call(square, Var(a)), Call(square, Var(b)))))]))", parse(GEOMETRY).to_s
    assert_equal "Call(Geometry::square, Int(3))", first_statement("Geometry::square(3)").to_s
  end

  # --- 構文エラー(ADR 0023 第1節) ---

  def test_p005_module_name_must_be_capitalized
    text = "module geometry\nend\n"
    diag = parse_error_of(text)
    assert_equal "LUMA-P005", diag.code
    assert_equal "geometry", span_text(text, diag)
  end

  def test_p005_module_name_is_required
    assert_equal "LUMA-P005", parse_error_of("module\nend\n").code
  end

  def test_p004_missing_end
    assert_equal "LUMA-P004", parse_error_of("module App\n  def f: Int\n    1\n  end\n").code
  end

  def test_p006_only_def_is_allowed_inside_a_module
    ["struct P\n    x: Int\n  end", "module Inner\n  end", "enum E\n    A\n  end"].each do |inner|
      assert_equal "LUMA-P006", parse_error_of("module App\n  #{inner}\nend\n").code, inner
    end
  end

  def test_p005_qualified_name_needs_a_call
    assert_equal "LUMA-P005", parse_error_of(main_of("Geometry::square")).code
  end

  def test_p005_qualified_name_needs_a_member
    assert_equal "LUMA-P005", parse_error_of(main_of("Geometry::(3)")).code
  end

  def test_p005_no_space_around_double_colon
    assert_equal "LUMA-P005", parse_error_of(main_of("Geometry :: square(3)")).code
    assert_equal "LUMA-P005", parse_error_of(main_of("Geometry:: square(3)")).code
  end
end

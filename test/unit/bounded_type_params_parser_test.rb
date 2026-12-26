# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"
require "json"

# Issue #73: 境界つき型パラメータ `[T: Iface]` の Parser・AST・型検査の拒否(C0)。
# 根拠: ADR 0080「決定 #36」(型パラメータごとに境界1つ)、ADR 0085(暫定)。受け入れ条件は Issue #73 本文の6項目。
class BoundedTypeParamsParserTest < Minitest::Test
  include StructHelpers

  def def_of(text) = parse(text).items.first

  def header(params, source_tail = "(x: T): Int\n  1\nend\n") = "def f[#{params}]#{source_tail}"

  # --- 受け入れ条件1: 型パラメータごとに境界を1つ書ける。境界なしは従来どおり ---

  def test_single_bound
    definition = def_of(header("T: Shape"))
    assert_equal ["T"], definition.type_params
    assert_equal ["Shape"], definition.bounds.map(&:name)
  end

  def test_two_parameters_each_with_a_bound
    definition = def_of("def copy[R: Reader, W: Writer](r: R, w: W): Int\n  1\nend\n")
    assert_equal %w[R W], definition.type_params
    assert_equal %w[Reader Writer], definition.bounds.map(&:name)
  end

  def test_bounded_and_unbounded_parameters_when_unbounded_come_first
    definition = def_of("def f[U, T: Shape](x: T, y: U): Int\n  1\nend\n")
    assert_equal %w[U T], definition.type_params
    assert_equal([nil, "Shape"], definition.bounds.map { |bound| bound&.name })
  end

  def test_unbounded_parameters_have_no_bounds
    definition = def_of("def f[T, U](x: T, y: U): Int\n  1\nend\n")
    assert_equal %w[T U], definition.type_params
    assert_equal [nil, nil], definition.bounds
    assert_empty def_of("def g(x: Int): Int\n  x\nend\n").bounds
  end

  # --- 受け入れ条件2: AST は不変で、境界は Span を保つ ---

  def test_bound_keeps_its_span_and_the_ast_is_frozen
    text = header("T: Shape")
    definition = def_of(text)
    bound = definition.bounds.first
    assert_equal "Shape", text.byteslice(bound.span.start_byte, bound.span.end_byte - bound.span.start_byte)
    assert_predicate definition, :frozen?
    assert_predicate definition.bounds, :frozen?
  end

  def test_ast_json_shows_the_bound_as_a_child_and_a_bounds_field
    hash = ast_hash(header("T: Shape"))
    definition = hash["children"].first
    assert_equal({ "T" => "Shape" }, definition["bounds"])
    assert_equal %w[TypeRef Param TypeRef Block], types_of(definition["children"])
    bound = definition["children"].first
    assert_equal "Shape", bound["name"]
    assert_equal [9, 14], [bound["span"]["start_byte"], bound["span"]["end_byte"]]
  end

  def test_ast_json_without_bounds_has_no_bounds_key
    definition = ast_hash("def f[T](x: T): T\n  x\nend\n")["children"].first
    refute definition.key?("bounds")
    assert_equal %w[Param TypeRef Block], types_of(definition["children"])
  end

  def test_to_s_shows_the_bound
    assert_includes def_of(header("T: Shape")).to_s, "T: Shape"
    assert_includes def_of("def f[T](x: T): Int\n  1\nend\n").to_s, "Def(f, T,"
  end

  # --- 受け入れ条件5: 型検査は「未対応」と明示して拒否する(成功するスタブにしない) ---

  def test_type_checker_rejects_bounded_declaration_as_unsupported
    text = header("T: Shape")
    error = assert_raises(Luma::CompileError) { Luma::TypeChecker.new.check(parse(text)) }
    assert_equal "LUMA-T070", error.diagnostic.code
    assert_includes error.diagnostic.message, "not supported yet"
    assert_equal text.index("Shape](x"), error.diagnostic.primary_span.start_byte
  end

  def test_type_checker_still_accepts_unbounded_generics
    Luma::TypeChecker.new.check(parse("def id[T](x: T): T\n  x\nend\ndef main: Int\n  id[Int](1)\nend\n"))
  end

  private

  def types_of(nodes) = nodes.map { |node| node["type"] }

  def ast_hash(text)
    printer = Luma::ASTPrinter.new(source(text))
    JSON.parse(JSON.generate(printer.to_h(parse(text))))
  end
end

# 受け入れ条件3・4: 複数の境界の拒否と、境界の位置のエラー。
class BoundedTypeParamsErrorsTest < Minitest::Test
  include StructHelpers

  def header(params) = "def f[#{params}](x: T): Int\n  1\nend\n"

  # --- 受け入れ条件3: 複数の境界は明示的に拒否する(ADR 0080 未決1) ---

  def test_plus_form_is_rejected_at_the_plus
    text = header("T: A + B")
    diag = parse_error_of(text)
    assert_equal "LUMA-P008", diag.code
    assert_equal text.index("+"), diag.primary_span.start_byte
  end

  def test_comma_form_after_a_bound_is_rejected_at_the_next_name
    text = header("T: A, B")
    diag = parse_error_of(text)
    assert_equal "LUMA-P008", diag.code
    assert_equal text.index("B"), diag.primary_span.start_byte
  end

  def test_unbounded_after_bounded_is_also_rejected_because_it_is_ambiguous
    assert_equal "LUMA-P008", parse_error_of(header("T: A, U")).code
  end

  # --- 受け入れ条件4: 境界の位置のエラーに安定した code と位置 ---

  def test_missing_bound_after_colon
    text = header("T: ")
    diag = parse_error_of(text)
    assert_equal "LUMA-P005", diag.code
    assert_equal text.index("]"), diag.primary_span.start_byte
  end

  def test_missing_parameter_name_before_colon
    text = header(": Shape")
    diag = parse_error_of(text)
    assert_equal "LUMA-P005", diag.code
    assert_equal text.index(":"), diag.primary_span.start_byte
  end

  def test_bound_that_is_a_literal
    text = header("T: 1")
    diag = parse_error_of(text)
    assert_equal "LUMA-P005", diag.code
    assert_equal text.index("1"), diag.primary_span.start_byte
  end

  def test_bound_with_type_arguments_or_function_type_is_rejected
    text = header("T: Array[Int]")
    diag = parse_error_of(text)
    assert_equal "LUMA-P009", diag.code
    assert_equal text.index("Array"), diag.primary_span.start_byte
    assert_equal "LUMA-P009", parse_error_of(header("T: (Int) -> Int")).code
  end

  def test_unclosed_list_after_a_bound_is_still_p002
    assert_equal "LUMA-P002", parse_error_of("def f[T: Shape(x: T): Int\n  1\nend\n").code
  end

  def test_enum_type_parameters_do_not_accept_bounds
    assert_equal "LUMA-P002", parse_error_of("enum E[T: Shape]\n  A\nend\n").code
  end
end

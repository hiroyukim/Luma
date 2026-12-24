# frozen_string_literal: true

require "m8_helpers"

# Issue #31 受け入れ条件2(HIRの文字列lowering)。根拠: compiler_blueprint 4節(IR境界)、ADR 0012(文字列・補間・
# 組込みbytesize/scalar_count)、ADR 0030 第1・2節。Bytes・他の組込みは引き続き LUMA-H001。
class HIRStringM8Test < Minitest::Test
  include M8Helpers

  SOURCE = "def greet(name: String): String\n  \"hi \#{name}\"\nend\n" \
           "def main: Int\n  s = greet(\"w\")\n  bytesize(s) + scalar_count(s)\nend\n"

  # ADR 0030 第1節: 型表に String(t4)を追加。Int/Bool/Unit/Never の割当ては変えない。
  def test_type_table_has_string_as_t4_and_keeps_existing_ids
    types = hir(SOURCE).types
    assert_equal([0, 1, 2, 3, 4], %i[Int Bool Unit Never String].map { |n| types.id_of(n).index })
    assert types.heap_ref?(types.id_of(:String))
    refute types.heap_ref?(types.id_of(:Int))
    assert_equal "Ref[String]", types.display_name(types.id_of(:String))
    assert_equal "Int", types.display_name(types.id_of(:Int))
  end

  # ADR 0012: 文字列リテラルは型 String の HIR::Const(値は復号済みUTF-8)。Spanはリテラル全体。
  def test_string_literal_is_a_string_const_with_its_span
    text = "def main: Int\n  bytesize(\"a\\nb\")\nend\n"
    program = hir(text)
    const = find_node(program.functions.first.body, Luma::HIR::Const)
    assert_equal "a\nb", const.value
    assert_equal :String, program.types.name_of(const.type)
    assert_equal [text.index('"a'), text.index('")') + 1], bytes_of(const.span)
  end

  # ADR 0012・設計書3.6: 補間は部分を左から右に持つ。テキストの部分は String の Const。
  def test_interpolation_keeps_parts_in_source_order
    program = hir("def main: Int\n  x = 5\n  bytesize(\"a\#{x}b\")\nend\n")
    node = find_node(program.functions.first.body, Luma::HIR::Interp)
    assert_equal(%w[Const LocalGet Const], node.parts.map { |part| part.class.name.split("::").last })
    assert_equal %w[a b], node.parts.grep(Luma::HIR::Const).map(&:value)
    assert_equal(%i[String Int], [node.type, node.parts[1].type].map { |t| program.types.name_of(t) })
  end

  def test_string_locals_params_and_return_types
    program = hir(SOURCE)
    greet = program.functions.first
    assert_equal([:String], greet.locals.map { |l| program.types.name_of(l.type) })
    assert_equal :String, program.types.name_of(greet.return_type)
    main = program.functions.last
    assert_equal :String, program.types.name_of(main.locals.first.type)
  end

  # ADR 0012: bytesize / scalar_count は String -> Int。
  def test_supported_builtins_become_builtin_call_nodes
    program = hir(SOURCE)
    calls = []
    each_node(program.functions.last.body) { |n| calls << n if n.is_a?(Luma::HIR::BuiltinCall) }
    assert_equal %w[bytesize scalar_count], calls.map(&:name)
    assert_equal(%i[Int Int], calls.map { |c| program.types.name_of(c.type) })
    assert_equal 1, calls.first.arguments.length
  end

  def test_expression_program_may_have_a_string_value
    program = Luma::HIR::Lowering.new.lower(typed("\"abc\""))
    assert_equal :String, program.types.name_of(program.functions.first.return_type)
  end

  # 範囲外(Bytes・他の組込み・配列)は引き続き H001。黙って成功させない。
  def test_to_bytes_is_rejected_at_the_call
    text = "def main: Int\n  b = to_bytes(\"a\")\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    assert_equal text.index("to_bytes"), diagnostic.primary_span.start_byte
  end

  def test_bytes_typed_parameter_is_rejected
    text = "def f(b: Bytes): Int\n  byte_length(b)\nend\ndef main: Int\n  1\nend\n"
    assert_equal "LUMA-H001", diagnostic_of { hir(text) }.code
  end

  def test_host_builtins_and_arrays_are_still_rejected
    ["def main: Int\n  open_resource(\"x\")\nend\n", "def main: Int\n  a = [1]\n  1\nend\n"].each do |text|
      assert_equal "LUMA-H001", diagnostic_of { hir(text) }.code, text
    end
  end
end

# frozen_string_literal: true

require "m8_helpers"
require "m8_generic_programs"

# Issue #41 受け入れ条件1〜3・5(単相化結果のHIR型表・関数表、上限の診断、範囲外のH001)。根拠: compiler_blueprint 6節、
# ADR 0022(実体名 `f[Int]`・上限256/深さ8・T022)、ADR 0039 第1節(型表・RejectedDeclarations)、ADR 0044。
class HIRGenericM8Test < Minitest::Test
  include M8Helpers

  G = M8GenericPrograms

  def names(program) = program.functions.map(&:name)

  # 受け入れ条件1: 単相化済みの関数が関数表に載る(実体名はADR 0022の `f[Int]`、複数は `f[Int,Bool]`)。
  def test_specializations_are_in_the_function_table_by_instance_name
    program = hir(G::ID + G::FIRST + G.main("id[Int](1) + first[Int, Bool](2, true) + bytesize(id[String](\"a\"))"))
    assert_equal ["id[Int]", "id[String]", "first[Int,Bool]"].sort, (names(program) - ["main"]).sort
  end

  def test_the_generic_template_itself_is_not_lowered
    program = hir(G::ID + G.main("id[Int](1)"))
    refute_includes names(program), "id"
  end

  def test_an_unused_generic_function_adds_no_function
    program = hir(G::ID + G.main("1"))
    assert_equal ["main"], names(program)
  end

  def collect_callees(node, out = [])
    out << node.callee if node.is_a?(Luma::HIR::Call)
    node.to_h.each_value { |v| Array(v).each { |c| collect_callees(c, out) if c.is_a?(Data) } }
    out
  end

  def test_calls_target_the_specialized_symbol
    program = hir(G::ID + G.main("id[Int](1) + bytesize(id[String](\"a\"))"))
    by_name = program.functions.to_h { |f| [f.name, f.symbol] }
    callees = collect_callees(program.functions.find { |f| f.name == "main" }.body)
    assert_includes callees, by_name.fetch("id[Int]")
    assert_includes callees, by_name.fetch("id[String]")
  end

  def test_specialized_signatures_use_concrete_types
    program = hir(G::ID + G.main("bytesize(id[String](\"a\")) + id[Int](1)"))
    function = program.functions.find { |f| f.name == "id[String]" }
    assert_equal :String, program.types.name_of(function.return_type)
    assert_equal :String, program.types.name_of(function.locals.first.type)
  end

  # 受け入れ条件2: 利用者宣言のジェネリックな列挙型が、単相化後に型表へ載る。
  def test_generic_enum_instances_are_in_the_type_table
    program = hir(G::BOX + G.main("unbox[Int](Full(1), 0) + bytesize(unbox[String](Full(\"a\"), \"\"))"))
    enums = program.types.enum_ids.map { |id| program.types.name_of(id) }
    assert_includes enums, :"Box[Int]"
    assert_includes enums, :"Box[String]"
    refute_includes enums, :Box
    id = program.types.entries.find { |_i, name| name == :"Box[Int]" }.first
    assert_equal [["Full", [Luma::TypeId.new(0)]], ["Empty", []]], program.types.variants_of(id)
    assert program.types.heap_ref?(id)
  end

  def test_generic_enum_with_two_parameters_is_in_the_type_table
    program = hir(G::PAIR + G.main("p: Pair[Int, String] = Neither", "1"))
    assert_includes program.types.enum_ids.map { |id| program.types.name_of(id) }, :"Pair[Int,String]"
  end

  # RejectedDeclarations: 単相化した宣言の中身が範囲外(Bytes)なら、その具体化だけがH001(使用位置のSpan)。
  def test_generic_enum_instance_with_bytes_is_rejected_where_it_is_used
    text = "#{G::BOX}def f(b: Box[Bytes]): Int\n  1\nend\ndef main: Int\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    assert_equal text.index("b: Box[Bytes]"), diagnostic.primary_span.start_byte
  end

  def test_generic_enum_instance_in_scope_is_not_rejected_for_another_instance_with_bytes
    text = "#{G::BOX}def main: Int\n  unbox[Int](Full(1), 0)\nend\n"
    assert hir(text)
  end

  # 受け入れ条件3: 上限超過はT022のまま(H001にすり替えない)。HIRの前の型検査で止まる。
  def test_polymorphic_recursion_is_t022_not_h001
    text = "def grow[T](x: T): Int\n  grow[Array[T]]([x])\nend\ndef main: Int\n  grow[Int](1)\nend\n"
    assert_equal "LUMA-T022", diagnostic_of { hir(text) }.code
  end

  def test_instance_count_limit_is_t022_not_h001
    count = Luma::TypeChecker::Specialization::MAX_FUNCTION_INSTANCES + 1
    calls = Array.new(count) { |i| "  id[#{'Array[' * i}Int#{']' * i}](#{'[' * i}1#{']' * i})\n" }
    text = "#{G::ID}def main: Int\n#{calls.join}  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-T022", diagnostic.code
  end

  def test_limit_diagnostic_is_the_same_on_the_ast_path
    text = "def grow[T](x: T): Int\n  grow[Array[T]]([x])\nend\ndef main: Int\n  grow[Int](1)\nend\n"
    assert_equal diagnostic_of { typed(text) }.code, diagnostic_of { hir(text) }.code
  end

  # 受け入れ条件5: 範囲外はH001のまま(`try` は #38 のマージ後は対象。単相化した実体ごとに下げられる)。
  def test_try_inside_a_generic_function_is_lowered_per_instance_after_merge_of_try
    text = "def lift[T, E](r: Result[T, E]): Result[T, E]\n  v = try(r)\n  Ok(v)\nend\n" \
           "def main: Int\n  case lift[Int, String](Ok(6))\n  in Ok(v)\n    v\n  in Err(e)\n    0\n  end\nend\n"
    assert_includes hir(text).functions.map(&:name), "lift[Int,String]"
    assert_equal 6, run_mir_vm(text).value
  end

  # Issue #40(ADR 0052)で、doブロックは対象になった。ジェネリックな関数へのブロックも、単相化した実体ごとに下げられる。
  def test_generic_function_with_a_block_is_lowered_per_instance
    text = "def times[T](n: Int, x: T, f: (T) -> Int): Int\n  f(x)\nend\n" \
           "def main: Int\n  times[Int](3, 5) do |x|\n    x * 2\n  end\nend\n"
    assert_includes hir(text).functions.map(&:name), "times[Int]"
    assert_equal 10, run_mir_vm(text).value
  end

  # #92(ADR 0130)で、ジェネリックな構造体は受け付ける。HIRの型表には、雛形ではなく使われた具体化だけが載る。
  def test_generic_struct_is_accepted_and_only_used_instances_are_in_the_type_table
    text = "struct Box[T]\n  v: T\nend\ndef main: Int\n  b = Box[Int].new(v: 1)\n  b.v\nend\n"
    names = hir(text).types.entries.map { |_id, name| name }
    assert_equal %i[Int Bool Unit Never String Box[Int]], names
    unused = hir("struct Box[T]\n  v: T\nend\ndef main: Int\n  1\nend\n")
    names = unused.types.entries.map { |_id, name| name }
    assert_equal %i[Int Bool Unit Never String], names
  end

  # #42(ADR 0050)で、interfaceの宣言は通る(型パラメータ制約・既定メソッド・継承は前段が拒否する)。
  def test_interface_is_now_accepted
    text = "interface Named\n  def tag: Int\nend\ndef main: Int\n  1\nend\n"
    assert_equal ["main"], hir(text).functions.map(&:name)
  end
end

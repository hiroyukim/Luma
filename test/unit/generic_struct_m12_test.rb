# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_struct_helpers"

# Issue #92(ジェネリックな構造体 `struct Name[T]`)の受け入れ条件。根拠: Issue #92 の受け入れ条件1〜6、ADR 0130(暫定)、
# ADR 0013(構造体)・0016・0019(単相化・T022〜T024)・0022・0087。
# 構文は「宣言 `struct Pair[A, B]`、生成 `Pair[Int, String].new(...)`(型引数は明示。生成式からの推論はしない)」(ADR 0130 決定1)。
class GenericStructM12Test < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include GenericStructHelpers

  FUEL = 400_000

  def items(text) = parse(text).items

  def span_text(text, diag) = text.byteslice(diag.primary_span.start_byte...diag.primary_span.end_byte)

  def program_error(text) = error_of(text)

  # --- 受け入れ条件1: 構文 ---

  def test_declaration_has_type_params
    struct = items("#{PAIR}#{main_of('0')}").first
    assert_instance_of Luma::AST::StructDef, struct
    assert_equal %w[A B], struct.params
    assert_equal %w[first second], struct.fields.map(&:name)
    assert_equal(%w[A B], struct.fields.map { |f| f.type.name })
  end

  def test_plain_struct_has_no_type_params
    assert_equal [], items(with_user("0")).first.params
  end

  def test_constructor_has_type_args_and_span_covers_them
    text = with_pair('p = Pair[Int, String].new(first: 1, second: "a")')
    node = items(text).last.body.statements.first.value
    assert_instance_of Luma::AST::StructNew, node
    assert_equal "Pair", node.name
    assert_equal %w[Int String], node.type_args.map(&:name)
    start = text.index("Pair[Int")
    assert_equal [start, text.index(")", start) + 1], [node.span.start_byte, node.span.end_byte]
  end

  def test_plain_constructor_has_no_type_args
    node = items(with_user('u = User.new(name: "A", age: 1)')).last.body.statements.first.value
    assert_equal [], node.type_args
  end

  def test_nested_type_arguments_parse
    text = with_pair("p = Pair[Array[Int], Pair[Int, Int]].new(first: [1], second: q)")
    node = items(text).last.body.statements.first.value
    assert_equal %w[Array Pair], node.type_args.map(&:name)
    assert_equal %w[Int Int], node.type_args[1].args.map(&:name)
  end

  def test_index_then_method_call_named_new_is_not_a_constructor
    node = items("def main: Int\n  xs[0].new(1)\nend\n").first.body.statements.first
    refute_instance_of Luma::AST::StructNew, node
  end

  def test_empty_type_parameter_list_is_a_parse_error
    diag = parse_error_of("struct P[]\n  a: Int\nend\n#{main_of('0')}")
    assert_match(/\ALUMA-P/, diag.code)
  end

  # --- 受け入れ条件2: 型検査 ---

  def type_of_first_local(text) = check(text).children.last.children.first.children.first.children.first.type

  def test_constructor_type_is_the_monomorphic_name
    assert_equal :"Pair[Int,String]",
                 type_of_first_local(with_pair("p = Pair[Int, String].new(first: 1, second: \"a\")\n0"))
    assert_equal :"Pair[Int,Pair[Int,Bool]]",
                 type_of_first_local(with_pair("p = Pair[Int, Pair[Int, Bool]].new(first: 1, " \
                                               "second: Pair[Int, Bool].new(first: 2, second: true))\n0"))
  end

  # 2番目の文(`x = ...`)の右辺の型。
  def second_local_type(text) = check(text).children.last.children.first.children[1].children.first.type

  def test_field_types_substitute_the_type_parameters
    body = 'p = Pair[Int, String].new(first: 1, second: "a")'
    assert_equal :Int, second_local_type(with_pair("#{body}\nx = p.first\n0"))
    assert_equal :String, second_local_type(with_pair("#{body}\nx = p.second\n0"))
    assert_equal :"Array[Int]",
                 second_local_type("#{BOX}#{main_of("b = Box[Int].new(items: [1], size: 1)\nx = b.items\n0")}")
  end

  ERRORS.each do |name, (body, code, covered)|
    define_method("test_diagnostic_#{name.tr(' ', '_')}") do
      text = "#{USER}#{PAIR}#{main_of(body)}"
      diag = error_of(text)
      assert_equal code, diag.code, name
      assert_equal covered, span_text(text, diag), name
    end
  end

  def test_duplicate_type_parameters_are_t005
    diag = error_of("struct P[T, T]\n  a: T\nend\n#{main_of('0')}")
    assert_equal "LUMA-T005", diag.code
  end

  def test_more_than_four_type_parameters_is_t023
    diag = error_of("struct P[A, B, C, D, E]\n  a: A\nend\n#{main_of('0')}")
    assert_equal "LUMA-T023", diag.code
  end

  def test_type_parameter_named_like_a_builtin_is_t005
    assert_equal "LUMA-T005", error_of("struct P[Int]\n  a: Int\nend\n#{main_of('0')}").code
  end

  def test_undefined_type_in_a_generic_template_is_t002_even_when_unused
    diag = error_of("struct P[T]\n  a: Missing\nend\n#{main_of('0')}")
    assert_equal "LUMA-T002", diag.code
  end

  def test_struct_name_clash_with_a_generic_struct_is_t005
    assert_equal "LUMA-T005", error_of("#{PAIR}struct Pair\n  a: Int\nend\n#{main_of('0')}").code
    assert_equal "LUMA-T005", error_of("#{PAIR}enum Pair\n  A\nend\n#{main_of('0')}").code
  end

  def test_unknown_field_is_t015_with_the_instance_name
    text = with_pair("p = Pair[Int, Int].new(first: 1, second: 2)\np.third")
    diag = error_of(text)
    assert_equal "LUMA-T015", diag.code
    assert_includes diag.message, "Pair[Int,Int]"
  end

  def test_missing_and_misordered_fields_are_t014
    assert_equal "LUMA-T014", error_of(with_pair("Pair[Int, Int].new(first: 1)\n0")).code
    assert_equal "LUMA-T014", error_of(with_pair("Pair[Int, Int].new(second: 1, first: 2)\n0")).code
  end

  # --- 受け入れ条件3: 単相化と上限 ---

  def test_each_distinct_instance_becomes_one_struct_and_repeats_share_it
    text = PAIR + <<~LUMA
      def main: Int
        a = Pair[Int, Int].new(first: 1, second: 2)
        b = Pair[Int, Int].new(first: 3, second: 4)
        c = Pair[Int, Bool].new(first: 3, second: true)
        a.first + b.first
      end
    LUMA
    names = compile(text).structs.map(&:name)
    assert_equal ["Pair[Int,Int]", "Pair[Int,Bool]"], names
  end

  def test_plain_structs_stay_in_declaration_order_before_instances
    text = "#{PAIR}#{USER}def main: Int\n  p = Pair[Int, Int].new(first: 1, second: 2)\n  0\nend\n"
    assert_equal ["User", "Pair[Int,Int]"], compile(text).structs.map(&:name)
  end

  def test_instance_field_types_are_substituted_in_the_struct_table
    text = "#{PAIR}def main: Int\n  p = Pair[Int, String].new(first: 1, second: \"a\")\n  0\nend\n"
    assert_equal([%w[first Int], %w[second String]], compile(text).structs.first.fields.map { |n, t| [n, t.to_s] })
  end

  def test_generic_instances_in_a_generic_function_specialize_per_call
    text = "#{PAIR}#{SWAP}def main: Int\n  a = swap[Int, Bool](Pair[Int, Bool].new(first: 1, second: true))\n  " \
           "b = swap[Int, Int](Pair[Int, Int].new(first: 1, second: 2))\n  b.first\nend\n"
    assert_equal ["Pair[Int,Bool]", "Pair[Bool,Int]", "Pair[Int,Int]"], compile(text).structs.map(&:name)
  end

  # 多相再帰(自分を別の型引数で含む)は、上限(ADR 0016・0022)で T022 になる。
  def test_polymorphic_recursion_hits_the_instance_limit_t022
    text = "struct Grow[T]\n  inner: Option[Grow[Array[T]]]\n  v: T\nend\n" \
           "def main: Int\n  g = Grow[Int].new(inner: None, v: 1)\n  0\nend\n"
    assert_equal "LUMA-T022", error_of(text).code
  end

  def test_self_reference_with_the_same_arguments_through_option_is_allowed
    text = "struct Node[T]\n  v: T\n  next: Option[Node[T]]\nend\n" \
           "def main: Int\n  n = Node[Int].new(v: 1, next: Some(Node[Int].new(v: 2, next: None)))\n  n.v\nend\n"
    assert_equal 1, run_vm(text).value
  end

  # --- 受け入れ条件4: 参照評価器・VM・MIR・SSA・最適化・GC stress で値が一致 ---

  def results(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    opt_program = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    {
      "evaluator" => run_reference(text), "ast-vm" => run_ast_vm(text),
      "gc-stress" => Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(compile(text)),
      "mir-vm" => run_vm_of(plain), "mir-interp" => run_interp_of(plain, fuel: FUEL),
      "ssa-vm" => run_vm_of(ssa_program), "ssa-interp" => run_interp_of(ssa_program, fuel: FUEL),
      "opt-vm" => run_vm_of(opt_program), "opt-interp" => run_interp_of(opt_program, fuel: FUEL)
    }
  end

  def assert_all_agree(text, label)
    all = results(text)
    reference = all.fetch("evaluator")
    all.each do |name, result|
      assert_equal reference.trapped?, result.trapped?, "#{label}: #{name}"
      assert_equal(reference.trapped? ? reference.trap : reference.value, result.trapped? ? result.trap : result.value,
                   "#{label}: #{name}")
    end
    reference
  end

  VALUE_PROGRAMS.each do |name, (text, expected)|
    define_method("test_value_agrees_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_all_agree(text, name).value
    end
  end

  def test_trap_inside_a_generic_struct_field_agrees
    text = "#{PAIR}def main: Int\n  p = Pair[Int, Int].new(first: 1, second: 0)\n  10 / p.second\nend\n"
    result = assert_all_agree(text, "division by zero")
    assert result.trapped?
    assert_equal "LUMA-R001", result.trap.code
  end

  def test_array_index_trap_through_a_generic_struct_agrees
    text = "#{BOX}def main: Int\n  b = Box[Int].new(items: [1], size: 1)\n  b.items[b.size]\nend\n"
    result = assert_all_agree(text, "index out of range")
    assert result.trapped?
  end

  # 実行結果の表示は、型引数を持たない構造体名(参照評価器は雛形名。VMのヒープの値は具体名から型引数を落とす)。
  def test_heap_materializes_an_instance_without_type_arguments
    heap = Luma::Heap.new
    ref = heap.allocate_struct("Pair[Int,String]", [1, 2])
    assert_equal Luma::StructValue.new("Pair", [1, 2]), heap.materialize(ref)
    assert_equal "Pair(1, 2)", heap.materialize(ref).to_s
  end

  def test_gc_stress_collects_instances_during_a_loop
    text = PAIR + <<~LUMA
      def main: Int
        i = 0
        total = 0
        while i < 20
          p = Pair[Int, Array[Int]].new(first: i, second: [i, i])
          total = total + p.first + p.second[1]
          i = i + 1
        end
        total
      end
    LUMA
    heap = Luma::Heap.new(stress: true)
    stressed = Luma::VM.new(heap: heap).run(compile(text))
    assert_equal run_reference(text).value, stressed.value
  end

  # --- 受け入れ条件5: .lbc の表現と Verifier ---

  LBC_TEXT = (PAIR + <<~LUMA).freeze
    def main: Int
      p = Pair[Int, String].new(first: 4, second: "ab")
      p.first + bytesize(p.second)
    end
  LUMA

  def lbc_document(text = LBC_TEXT)
    program = compile(text)
    Luma::Bytecode::Serializer.dump(program, source: source(text))
  end

  def test_lbc_has_a_plain_struct_entry_named_after_the_instance_and_format_version_is_unchanged
    doc = JSON.parse(lbc_document)
    assert_equal 1, doc["format_version"]
    assert_equal(["Pair[Int,String]"], doc["structs"].map { |s| s["name"] })
    assert_equal [{ "name" => "first", "type" => "Int" }, { "name" => "second", "type" => "String" }],
                 doc["structs"][0]["fields"]
  end

  def test_lbc_round_trips_and_verifies_and_runs_the_same
    program = compile(LBC_TEXT)
    loaded, = Luma::Bytecode::Serializer.load(lbc_document)
    assert_equal program.structs, loaded.structs
    Luma::Bytecode::Verifier.new.verify(loaded)
    assert_equal 6, Luma::VM.new.run(loaded).value
  end

  def test_verifier_rejects_a_field_type_naming_an_unknown_instance
    doc = JSON.parse(lbc_document)
    doc["structs"][0]["fields"][0]["type"] = "Pair[Int,Bool]"
    diag = begin
      Luma::Bytecode::Serializer.load(JSON.generate(doc)) # 読込みはVerifierを通す
      flunk "expected a CompileError"
    rescue Luma::CompileError => e
      e.diagnostic
    end
    assert_equal "LUMA-V013", diag.code
  end

  def test_verifier_accepts_an_instance_field_naming_another_instance
    text = PAIR + <<~LUMA
      def main: Int
        q = Pair[Int, Pair[Int, Int]].new(first: 1, second: Pair[Int, Int].new(first: 2, second: 3))
        q.second.second
      end
    LUMA
    loaded, = Luma::Bytecode::Serializer.load(lbc_document(text))
    assert_equal 3, Luma::VM.new.run(loaded).value
  end

  # --- 受け入れ条件: ast の観察出力 ---

  def test_ast_json_shows_params_only_for_generic_structs
    src = source("#{PAIR}#{USER}#{main_of('0')}")
    tree = Luma::Parser.new(Luma::Lexer.new(src).tokens).parse
    printer = Luma::ASTPrinter.new(src)
    pair, user = tree.items.first(2).map { |n| printer.to_h(n) }
    assert_equal %w[A B], pair[:params]
    refute user.key?(:params), "non-generic struct output must stay byte-identical (C1 differential)"
  end
end

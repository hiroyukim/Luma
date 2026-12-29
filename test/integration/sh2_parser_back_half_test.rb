# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"
require "diff_parser_inputs"
require "json"

# Issue #66 後半(SH2): C1 の Parser(compiler/parser.lm・ast.lm・ast_print.lm)の、後半の構文の手で決めた期待値。
# 後半 = struct・enum・module・require・interface・impl の定義、case/in、defer、do ブロック、修飾名 A::b、構造体の生成 Name.new(...)。
# 期待値は C0 の出力のコピーではなく、仕様(ADR 0013 構造体、0016・0018 列挙型と case/in、0020 defer、0021 do ブロック、0023・0025 モジュールと
# 修飾名、0024 require、0026 interface/impl、0007・0009 `ast --json`)と C0 の Parser のソースから導いた値。C0 との全件比較は
# sh2_parser_corpus_test.rb。根拠: docs/spec/self_hosting.md 7節 SH2、Issue #66、ADR 0084(暫定)。
#
# 実行時間: 入力ごとに C1 を1プロセス動かすので(約0.3秒)、全入力を1回だけ並列(固定の6本)で走らせて覚え、各テストは覚えた結果を読む。
class SH2ParserBackHalfTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper
  include SH2LexerHelpers

  P = DiffParserInputs

  # --- 正常系: `ast` の表示(根拠は各行の ADR) ---
  TEXT_CASES = {
    # 構造体(ADR 0013): 宣言と、フィールドの型
    "struct P\n  x: Int\n  y: Array[Int]\nend" =>
      "Program(StructDef(P, [FieldDecl(x, Int), FieldDecl(y, Array[Int])]))",
    "struct E\nend" => "Program(StructDef(E, []))",
    "struct P; x: Int; end" => "Program(StructDef(P, [FieldDecl(x, Int)]))",
    # 構造体の生成(ADR 0013): `Name.new(field: expr)`。`new` は予約語ではなく、`.new(` の並びのときだけ生成式
    "P.new(x: 1, y: 2 + 3)" => "Program(StructNew(P, x: Int(1), y: Add(Int(2), Int(3))))",
    "P.new()" => "Program(StructNew(P))",
    "P.new(x: 1).x" => "Program(FieldGet(StructNew(P, x: Int(1)), x))",
    "P.new(a: Q.new(b: 1))" => "Program(StructNew(P, a: StructNew(Q, b: Int(1))))",
    "P.new" => "Program(FieldGet(Var(P), new))",
    # 列挙型(ADR 0016・0018・0019)
    "enum E\n  A\n  B(Int, String)\nend" => "Program(EnumDef(E, [VariantDecl(A), VariantDecl(B, Int, String)]))",
    "enum Opt[T]\n  Nothing\n  Just(T)\nend" =>
      "Program(EnumDef(Opt, T, [VariantDecl(Nothing), VariantDecl(Just, T)]))",
    "enum R[T, E]\n  Ok(T)\n  Err(E)\nend" => "Program(EnumDef(R, T, E, [VariantDecl(Ok, T), VariantDecl(Err, E)]))",
    "enum E\nend" => "Program(EnumDef(E, []))",
    # case/in(ADR 0018): 腕・束縛・`_`・else・式としての値
    "case e\nin A\n  1\nin B(x, _)\n  x\nelse\n  2\nend" =>
      "Program(Case(Var(e), CaseArm(Pattern(A), Block(Int(1))), CaseArm(Pattern(B, Binding(x), Binding(_)), " \
      "Block(Var(x))), CaseArm(else, Block(Int(2)))))",
    "case e\nin A\nend" => "Program(Case(Var(e), CaseArm(Pattern(A), Block())))",
    "f(case e\nin A\n  1\nend, 2)" => "Program(Call(f, Case(Var(e), CaseArm(Pattern(A), Block(Int(1)))), Int(2)))",
    "case f(1) + 2\nin A\n  1\nend" =>
      "Program(Case(Add(Call(f, Int(1)), Int(2)), CaseArm(Pattern(A), Block(Int(1)))))",
    # defer(ADR 0020)
    "def f: Unit\n  defer do\n    g()\n  end\nend" => "Program(Def(f, [], Unit, Block(Defer(Block(Call(g))))))",
    "def f: Unit\n  defer do\n  end\nend" => "Program(Def(f, [], Unit, Block(Defer(Block()))))",
    # do ブロック(ADR 0021): 呼出し・メソッド呼出しの末尾。引数なしのメソッドは MethodCall になる
    "f(1) do |x, y|\n  x\nend" => "Program(Call(f, Int(1), DoBlock([BlockParam(x), BlockParam(y)], Block(Var(x)))))",
    "f() do\n  1\nend" => "Program(Call(f, DoBlock([], Block(Int(1)))))",
    "xs.each do |x|\n  x\nend" => "Program(MethodCall(Var(xs), each, DoBlock([BlockParam(x)], Block(Var(x)))))",
    "xs.each do\n  1\nend" => "Program(MethodCall(Var(xs), each, DoBlock([], Block(Int(1)))))",
    "xs.fold(0) do |a, x|\n  a\nend" =>
      "Program(MethodCall(Var(xs), fold, Int(0), DoBlock([BlockParam(a), BlockParam(x)], Block(Var(a)))))",
    "f(g(1) do |x|\n  x\nend)" => "Program(Call(f, Call(g, Int(1), DoBlock([BlockParam(x)], Block(Var(x))))))",
    # モジュールと修飾名(ADR 0023・0025): 修飾名は入れ子にせず、書かれたとおりの1つの名前
    "module M\n  def f: Int\n    1\n  end\nend" => "Program(Module(M, [Def(f, [], Int, Block(Int(1)))]))",
    "module Std::IO\nend" => "Program(Module(Std::IO, []))",
    "Std::IO.puts(\"a\")" => "Program(Call(Std::IO.puts, Str(\"a\")))",
    "M::f(1, 2)" => "Program(Call(M::f, Int(1), Int(2)))",
    "Std::IO::f(1)" => "Program(Call(Std::IO::f, Int(1)))",
    "M::f[Int](x)" => "Program(Call(M::f, Int, Var(x)))",
    "try(M::f(1))" => "Program(Try(Call(M::f, Int(1))))",
    # require(ADR 0024): パスは文字列リテラルの値(エスケープ復号済み)
    "require \"std/io\"" => "Program(Require(\"std/io\"))",
    "require \"a\\nb\"\nrequire \"c\"" => "Program(Require(\"a\\nb\"), Require(\"c\"))",
    # interface / impl(ADR 0026)
    "interface Shape\n  def area: Int\n  def scale(k: Int): Shape\nend" =>
      "Program(Interface(Shape, [Sig(area, [], Int), Sig(scale, [Param(k, Int)], Shape)]))",
    "interface I\nend" => "Program(Interface(I, []))",
    "impl Shape for Sq\n  def area: Int\n    1\n  end\nend" =>
      "Program(Impl(Shape, Sq, [Def(area, [], Int, Block(Int(1)))]))",
    "impl I for Array[Int]\nend" => "Program(Impl(I, Array[Int], []))",
    # 定義の列(ADR 0013・0018): 種類を混ぜて任意の順
    "require \"a\"\nstruct P\n  x: Int\nend\ndef main: Int\n  0\nend" =>
      "Program(Require(\"a\"), StructDef(P, [FieldDecl(x, Int)]), Def(main, [], Int, Block(Int(0))))"
  }.freeze

  # --- 異常系: 構文エラー。名前 => [code, 行:列, メッセージの正規表現]。位置は1始まりの行・Unicode スカラー値の列 ---
  ERROR_CASES = {
    "struct_missing_name" => ["LUMA-P005", "1:7", /expected struct name but found newline/],
    "struct_no_separator" => ["LUMA-P005", "1:10",
                              /expected newline or ';' after the struct name but found identifier "x"/],
    "struct_field_missing_colon" => ["LUMA-P005", "2:5", /expected ':' and a field type but found identifier "Int"/],
    "struct_field_no_separator" => ["LUMA-P005", "2:10", /expected newline or ';' after a field/],
    "struct_missing_end" => ["LUMA-P004", "3:1", /expected 'end' to close 'struct' at byte 0 but found end of input/],
    "enum_missing_name" => ["LUMA-P005", "1:5", /expected enum name/],
    "enum_lowercase_type_param" => ["LUMA-P005", "1:8",
                                    /a type parameter name must start with an uppercase letter, got 't'/],
    "enum_variant_no_separator" => ["LUMA-P005", "2:5", /expected newline or ';' after a constructor/],
    "enum_unclosed_variant_args" => ["LUMA-P002", "3:1", /expected '\)' to close constructor arguments/],
    "enum_empty_variant_args" => ["LUMA-P005", "2:5", /expected type name but found rparen/],
    "enum_missing_end" => ["LUMA-P004", "3:1", /expected 'end' to close 'enum'/],
    "module_lowercase_name" => ["LUMA-P005", "1:8",
                                /module name must start with an uppercase letter but found identifier "m"/],
    "module_space_before_colons" => ["LUMA-P005", "1:10", /no spaces are allowed around '::' in a module name/],
    "module_dangling_colons" => ["LUMA-P005", "1:11", /expected a module name right after '::' \(no spaces\)/],
    "module_non_def_member" => ["LUMA-P006", "2:3", /only 'def' is allowed inside a module, found struct "struct"/],
    "module_missing_end" => ["LUMA-P004", "5:1", /expected 'end' to close 'module'/],
    "require_non_string" => ["LUMA-P005", "1:9",
                             /expected a string literal path after 'require' but found integer "1"/],
    "require_interpolated" => ["LUMA-P005", "1:9", /the path of 'require' must not use interpolation/],
    "require_no_separator_after" => ["LUMA-P005", "1:13", /expected newline or ';' after 'end' but found integer "1"/],
    "interface_lowercase_name" => ["LUMA-P005", "1:11", /interface name must start with an uppercase letter/],
    "interface_non_def_member" => ["LUMA-P006", "2:3",
                                   /only 'def' signatures \(without a body\) are allowed inside an interface/],
    "interface_member_with_body" => ["LUMA-P006", "3:5", /only 'def' signatures/],
    "interface_sig_missing_colon" => ["LUMA-P005", "2:8", /expected ':' and a return type but found newline/],
    "impl_missing_for" => ["LUMA-P005", "1:8", /expected 'for' after the interface name but found identifier "Q"/],
    "impl_non_def_member" => ["LUMA-P006", "2:3", /only 'def' is allowed inside an impl, found struct "struct"/],
    "impl_header_no_separator" => ["LUMA-P005", "1:14", /expected newline or ';' after the impl header/],
    "case_missing_end" => ["LUMA-P004", "2:3", /expected 'end' to close 'case' at byte 0 but found integer "1"/],
    "case_subject_no_separator" => ["LUMA-P005", "1:8",
                                    /expected newline or ';' after the case subject but found in "in"/],
    "case_underscore_pattern" => ["LUMA-P005", "2:4",
                                  /a pattern must start with a constructor name; use 'else' to match anything/],
    "case_nested_pattern" => ["LUMA-P005", "2:7",
                              /expected '\)' to close the pattern \(nested and literal patterns are not supported\)/],
    "case_literal_pattern" => ["LUMA-P005", "2:6",
                               /expected a name or '_' \(nested and literal patterns are not supported\)/],
    "case_pattern_not_identifier" => ["LUMA-P005", "2:4", /expected constructor name after 'in' but found integer "1"/],
    "case_arm_no_separator" => ["LUMA-P005", "2:6", /expected newline or ';' after the pattern/],
    "defer_without_do" => ["LUMA-P005", "2:9", /expected 'do' after 'defer' but found integer "1"/],
    "defer_missing_end" => ["LUMA-P004", "4:1", /expected 'end' to close 'defer' at byte 14 but found end of input/],
    "defer_at_top_level" => ["LUMA-P001", "1:1", /expected expression but found defer "defer"/],
    "do_unclosed_params" => ["LUMA-P005", "1:14", /expected '\|' to close the block parameters but found newline/],
    "do_param_not_identifier" => ["LUMA-P005", "1:13", /expected block parameter name but found integer "1"/],
    "do_missing_end" => ["LUMA-P004", "3:1", /expected 'end' to close 'do' at byte 8 but found end of input/],
    "do_block_on_next_line_is_not_attached" => ["LUMA-P003", "2:1", /unexpected do "do" after expression/],
    "qualified_without_call" => ["LUMA-P005", "1:13", /expected '\(' after Std::IO\.puts/],
    "qualified_without_call_double_colon" => ["LUMA-P005", "1:5", /expected '\(' after M::f/],
    "qualified_space_after_colons" => ["LUMA-P005", "1:7",
                                       /expected a function name right after '::' \(no spaces\) but found identifier/],
    "qualified_space_around_dot" => ["LUMA-P005", "1:10", /expected a function name right after '\.' \(no spaces\)/],
    "struct_new_missing_colon" => ["LUMA-P005", "1:9", /expected ':' after the field name but found integer "1"/],
    "struct_new_positional" => ["LUMA-P005", "1:7", /expected field name \('name: value'\) but found integer "1"/],
    "struct_new_unclosed" => ["LUMA-P002", "2:1", /expected '\)' to close constructor call but found end of input/],
    "struct_new_trailing_comma" => ["LUMA-P005", "1:12", /expected field name/],
    "def_inside_case_arm" => ["LUMA-P006", "3:3", /'def' is only allowed at top level/],
    "enum_inside_def_is_p006" => ["LUMA-P006", "2:3", /'enum' is only allowed at top level/],
    "require_inside_def" => ["LUMA-P001", "2:3", /expected expression but found require "require"/]
  }.freeze

  # C1 を、全入力・指定の形態で1回ずつ、並列に走らせて覚える(クラス内で共有)。
  def self.outputs
    @outputs ||= begin
      jobs = TEXT_CASES.keys.map { |text| [:text, text, ["ast"]] } +
             ERROR_CASES.keys.map { |name| [:error, name, ["ast"]] } +
             JSON_JOBS.map { |key, text| [:json, key, ["ast", "--json"], text] }
      runner = H::Runners.c1(lbc)
      results = H.parallel_map(jobs) { |kind, key, mode, text| run_one(runner, kind, key, mode, text) }
      jobs.zip(results).to_h { |(kind, key, *), res| [[kind, key], res] }
    end
  end

  def self.run_one(runner, kind, key, mode, text)
    source = case kind
             when :text then "#{key}\n"
             when :error then P::SOURCES.fetch(key)
             else text
             end
    Dir.mktmpdir do |dir|
      path = File.join(dir, "in.lm")
      File.binwrite(path, source)
      out, err, code = runner.call(mode, path)
      [out, err.gsub(path, "in.lm"), code]
    end
  end

  def outputs = self.class.outputs

  TEXT_CASES.each_with_index do |(input, expected), i|
    define_method("test_ast_text_#{i}_#{input.gsub(/\W+/, '_')[0, 24]}") do
      out, err, code = outputs.fetch([:text, input])
      assert_equal [expected, "", 0], [out.chomp, err, code], input
    end
  end

  # 後半の構文は、もう「未対応」と表示されない(前半では全部を未対応と明示していた)。
  def test_back_half_constructs_are_no_longer_reported_as_unsupported
    TEXT_CASES.each_key do |input|
      _out, err, code = outputs.fetch([:text, input])
      refute_match(/未対応/, err, input)
      assert_equal 0, code, input
    end
  end

  ERROR_CASES.each do |name, (diag_code, position, message)|
    define_method("test_diagnostic_#{name}") do
      out, err, code = outputs.fetch([:error, name])
      assert_equal ["", 2], [out, code], name
      assert_match(/\Ain\.lm:#{position}: error\[#{diag_code}\]: /, err, name)
      assert_match(message, err, name)
      assert_equal 1, err.lines.size, name
    end
  end

  # --- `ast --json`(ADR 0007・0009。キー順 type, span, line, column, [value|params|interface], [name], children) ---
  JSON_JOBS = {
    "enum" => "enum Opt[T]\n  Nothing\n  Just(T)\nend\n",
    "impl" => "impl Shape for Sq\n  def area: Int\n    1\n  end\nend\n",
    "require" => "require \"std/io\"\n",
    "case" => "case e\nin A\nelse\n  1\nend\n",
    "case_paren" => "(case e\nin A\n  1\nend)\n",
    "struct" => "struct P\n  x: Int\nend\n",
    "struct_new" => "def f: Int\n  P.new(x: 1)\nend\n",
    "do_block" => "xs.each do |x|\n  x\nend\n",
    "call_block" => "f(1) do |x|\n  x\nend\n",
    "qualified" => "Std::IO.puts(\"あ\")\n",
    "module_interface" => "module M\n  def f: Int\n    1\n  end\nend\ninterface I\n  def g(a: Int): Int\nend\n",
    "defer" => "def f: Int\n  defer do\n    1\n  end\n  0\nend\n",
    "empty_arm" => "case e\nin A\nend\n"
  }.freeze

  def json(key) = JSON.parse(outputs.fetch([:json, key]).first)

  def first_item(key) = json(key)["children"].first

  def types(node) = node["children"].map { |c| c["type"] }

  def test_json_enum_has_params_then_name_and_variant_children
    node = first_item("enum")
    assert_equal %w[type span line column params name children], node.keys
    assert_equal ["EnumDef", ["T"], "Opt"], [node["type"], node["params"], node["name"]]
    assert_equal %w[VariantDecl VariantDecl], types(node)
    nothing, just = node["children"]
    assert_equal [%w[type span line column name children], "Nothing", []],
                 [nothing.keys, nothing["name"], nothing["children"]]
    assert_equal ["Just", ["TypeRef"]], [just["name"], types(just)]
  end

  def test_json_impl_has_interface_and_no_name
    node = first_item("impl")
    assert_equal %w[type span line column interface children], node.keys
    assert_equal %w[ImplDef Shape], [node["type"], node["interface"]]
    assert_equal %w[TypeRef Def], types(node)
    assert_equal "Sq", node["children"].first["name"]
  end

  def test_json_require_has_value_and_no_children
    node = first_item("require")
    assert_equal %w[type span line column value children], node.keys
    assert_equal ["Require", "std/io", []], [node["type"], node["value"], node["children"]]
    assert_equal({ "source_id" => 0, "start_byte" => 0, "end_byte" => 16 }, node["span"])
  end

  def test_json_case_arm_else_has_only_the_body_and_pattern_has_name
    node = first_item("case")
    assert_equal %w[type span line column children], node.keys
    assert_equal %w[Var CaseArm CaseArm], types(node)
    pattern_arm, else_arm = node["children"].drop(1)
    assert_equal %w[Pattern Block], types(pattern_arm)
    assert_equal "A", pattern_arm["children"].first["name"]
    assert_equal %w[Block], types(else_arm)
    assert_equal %w[type span line column children], else_arm.keys
  end

  # 空の腕の範囲は、見出し(パターン)の終わりまで(本体の Span が空区間のため。C0 の body_end)。
  def test_json_empty_case_arm_span_ends_at_the_pattern
    arm = first_item("empty_arm")["children"].last
    assert_equal ["CaseArm", 7, 11], [arm["type"], arm["span"]["start_byte"], arm["span"]["end_byte"]]
    assert_equal %w[Pattern Block], types(arm)
  end

  # 括弧の Span は括弧を含める(case でも同じ)。
  def test_json_parenthesized_case_span_includes_parens
    node = first_item("case_paren")
    assert_equal ["Case", 0, 21], [node["type"], node["span"]["start_byte"], node["span"]["end_byte"]]
  end

  def test_json_struct_def_has_field_decls_with_names_and_types
    struct_def = first_item("struct")
    assert_equal %w[type span line column name children], struct_def.keys
    assert_equal %w[StructDef P], [struct_def["type"], struct_def["name"]]
    field = struct_def["children"].first
    assert_equal %w[FieldDecl x], [field["type"], field["name"]]
    assert_equal %w[TypeRef], types(field)
  end

  def test_json_struct_new_has_field_inits_with_names_and_values
    struct_new = first_item("struct_new")["children"].last["children"].first
    assert_equal %w[StructNew P], [struct_new["type"], struct_new["name"]]
    init = struct_new["children"].first
    assert_equal %w[FieldInit x], [init["type"], init["name"]]
    assert_equal %w[Int], types(init)
    assert_equal [2, 3], struct_new.values_at("line", "column")
  end

  def test_json_do_block_children_and_spans
    call = first_item("do_block")
    assert_equal %w[MethodCall each], [call["type"], call["name"]]
    assert_equal %w[Var DoBlock], types(call)
    block = call["children"].last
    assert_equal %w[type span line column children], block.keys
    assert_equal %w[BlockParam Block], types(block)
    # 引数なしのブロック付きメソッド呼出しの Span は、対象の開始からブロックの `end` の終端まで。
    assert_equal [0, 22], call["span"].values_at("start_byte", "end_byte")
  end

  def test_json_block_param_has_a_name_and_no_children
    param = first_item("do_block")["children"].last["children"].first
    assert_equal ["BlockParam", "x", []], [param["type"], param["name"], param["children"]]
  end

  def test_json_call_with_block_has_block_as_last_child
    call = first_item("call_block")
    assert_equal %w[Call f], [call["type"], call["name"]]
    assert_equal %w[Int DoBlock], types(call)
    assert_equal [0, call["children"].last["span"]["end_byte"]], call["span"].values_at("start_byte", "end_byte")
  end

  def test_json_qualified_call_name_and_span
    call = first_item("qualified")
    assert_equal ["Call", "Std::IO.puts"], [call["type"], call["name"]]
    # `Std::IO.puts("あ")` は 17 文字、「あ」が3バイトなので 19 バイト。
    assert_equal [0, 19], call["span"].values_at("start_byte", "end_byte")
  end

  def test_json_module_and_interface_children
    mod, iface = json("module_interface")["children"]
    assert_equal %w[ModuleDef M], [mod["type"], mod["name"]]
    assert_equal %w[Def], types(mod)
    assert_equal %w[InterfaceDef I], [iface["type"], iface["name"]]
    sig = iface["children"].first
    assert_equal %w[MethodSig g], [sig["type"], sig["name"]]
    assert_equal %w[Param TypeRef], types(sig)
  end

  def test_json_defer_has_the_body_as_only_child
    body = first_item("defer")["children"].last
    defer = body["children"].first
    assert_equal %w[Defer], [defer["type"]]
    assert_equal %w[Block], types(defer)
    assert_equal %w[type span line column children], defer.keys
  end

  # 既知の制約(ADR 0084): VM の呼出し深さ(1000)の上限があり、case は約61段・do ブロックは約54段まで。超えたら誤った出力ではなく
  # trap LUMA-R002 で終了コード非0(成功を装わない)。C0 は Ruby のスタックの範囲で、もっと深く読める。
  def test_nesting_beyond_the_vm_call_depth_traps_instead_of_succeeding
    [["case e\nin A\n", "end\n"], ["f() do\n", "end\n"]].each do |open, close|
      out, err, code = c1_on("#{open * 150}1\n#{close * 150}", "ast")
      assert_equal "", out, open
      refute_equal 0, code, open
      assert_match(/LUMA-R002/, err, open)
    end
  end

  # 30段の入れ子は読める(上限の手前)。
  def test_moderate_nesting_of_case_and_do_parses
    [P::NESTED_CASE, P::NESTED_DO].each do |text|
      out, err, code = c1_on(text, "ast")
      assert_equal [0, ""], [code, err]
      assert_equal 30, out.scan(/\bBlock\(/).size
    end
  end

  # --- 前半の制約・方針を後半のコードにも適用する(受け入れ条件5): フィールド書込み・型パラメータ制約・with を使わない ---
  def test_ast_declares_the_back_half_variants_as_spanned_enum_variants
    text = File.read(File.join(COMPILER, "ast.lm"))
    %w[NStructDef NFieldDecl NStructNew NFieldInit NEnumDef NVariantDecl NCase NCaseArm NPattern NBinding NDefer
       NDoBlock NBlockParam NModuleDef NRequire NInterfaceDef NMethodSig NImplDef].each do |variant|
      assert_match(/^\s+#{variant}\(.*Span\)/, text, variant)
    end
  end

  # 未対応の目印は、ジェネリックな構造体 `struct Name[T]`(Issue #92、ADR 0130 決定7。C1 への移植は別 Issue)の1か所だけ。
  # 後半の構文はすべて読める(ほかに目印が増えたら、このテストが落ちる)。
  def test_parser_has_only_the_generic_struct_unsupported_marker_left
    text = File.read(File.join(COMPILER, "parser.lm"))
    refute_match(/\bunsupported\(/, text)
    assert_equal 1, text.scan("C1-UNSUPPORTED").size
    assert_match(/def parse_struct\b.*?C1-UNSUPPORTED.*?\n  end\n/m, text)
  end
end

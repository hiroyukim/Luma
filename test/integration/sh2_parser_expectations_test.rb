# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"
require "diff_parser_inputs"
require "json"

# Issue #66(SH2): C1 の Parser(compiler/parser.lm・ast.lm・ast_print.lm)の、手で決めた期待値。C0 の出力のコピーではなく、
# 仕様(ADR 0005 優先順位・結合、ADR 0007 `ast --json`、ADR 0008・0009 文・def・診断)から導いた値。C0 との全件比較は
# sh2_parser_corpus_test.rb。根拠: docs/spec/self_hosting.md 7節 SH2、Issue #66 の受け入れ条件。
class SH2ParserExpectationsTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper
  include SH2LexerHelpers

  P = DiffParserInputs

  def ast(text) = c1_on(text, "ast")

  # --- 受け入れ条件2: 優先順位・結合規則・括弧・単項・短絡演算・NEWLINEによる継続・末尾式(ADR 0005、設計書3.2・3.3) ---
  TEXT_CASES = {
    "1 + 2 * 3" => "Program(Add(Int(1), Mul(Int(2), Int(3))))",
    "1 - 2 - 3" => "Program(Sub(Sub(Int(1), Int(2)), Int(3)))",
    "8 / 2 % 3" => "Program(Rem(Div(Int(8), Int(2)), Int(3)))",
    "- 2 * 3" => "Program(Mul(Neg(Int(2)), Int(3)))",
    "- - 1" => "Program(Neg(Neg(Int(1))))",
    "+ 1" => "Program(Pos(Int(1)))",
    "a || b && c" => "Program(Or(Var(a), And(Var(b), Var(c))))",
    "a && b || c" => "Program(Or(And(Var(a), Var(b)), Var(c)))",
    "a || b || c" => "Program(Or(Or(Var(a), Var(b)), Var(c)))",
    "1 < 2 == 3 < 4" => "Program(Eq(Lt(Int(1), Int(2)), Lt(Int(3), Int(4))))",
    "1 + 2 < 3 * 4" => "Program(Lt(Add(Int(1), Int(2)), Mul(Int(3), Int(4))))",
    "(1 + 2) * 3" => "Program(Mul(Add(Int(1), Int(2)), Int(3)))",
    "((1))" => "Program(Int(1))",
    "()" => "Program(Unit)",
    "true && false" => "Program(And(Bool(true), Bool(false)))",
    "a != b" => "Program(Ne(Var(a), Var(b)))",
    "a <= b" => "Program(Le(Var(a), Var(b)))",
    "a >= b" => "Program(Ge(Var(a), Var(b)))",
    "a > b" => "Program(Gt(Var(a), Var(b)))",
    "1 +\n  2" => "Program(Add(Int(1), Int(2)))",
    "(1\n  +\n  2\n)" => "Program(Add(Int(1), Int(2)))",
    "[1, [2]]" => "Program(ArrayLit(Int(1), ArrayLit(Int(2))))",
    "[]" => "Program(ArrayLit())",
    "a[1][2]" => "Program(Index(Index(Var(a), Int(1)), Int(2)))",
    "f()" => "Program(Call(f))",
    "f(1, g(2))" => "Program(Call(f, Int(1), Call(g, Int(2))))",
    "f[Int](x)" => "Program(Call(f, Int, Var(x)))",
    "xs.push(1)" => "Program(MethodCall(Var(xs), push, Int(1)))",
    "p.x" => "Program(FieldGet(Var(p), x))",
    "- p.x" => "Program(Neg(FieldGet(Var(p), x)))",
    "try(f(1))" => "Program(Try(Call(f, Int(1))))",
    "\"a\\n\"" => "Program(Str(\"a\\n\"))",
    "\"a\#{1}b\"" => "Program(Interp(Str(\"a\"), Int(1), Str(\"b\")))",
    "123456789012345678901234567890 + 007" => "Program(Add(Int(123456789012345678901234567890), Int(7)))",
    "if a\n  1\nelsif b\n  2\nelse\n  3\nend" =>
      "Program(If(Var(a), Block(Int(1)), Block(If(Var(b), Block(Int(2)), Block(Int(3))))))",
    "if a\n  1\nend" => "Program(If(Var(a), Block(Int(1))))",
    "def f(a: Int): Int\n  a\nend" => "Program(Def(f, [Param(a, Int)], Int, Block(Var(a))))",
    "def id[T](x: T): T\n  x\nend" => "Program(Def(id, T, [Param(x, T)], T, Block(Var(x))))",
    "def f(g: (Int) -> Bool): Array[Int]\n  []\nend" =>
      "Program(Def(f, [Param(g, (Int) -> Bool)], Array[Int], Block(ArrayLit())))",
    "def f: Unit\n  return\nend" => "Program(Def(f, [], Unit, Block(Return())))",
    "def f: Int\n  x: Int = 1\n  x = x + 1\n  while x < 3\n    x = x + 1\n  end\n  x\nend" =>
      "Program(Def(f, [], Int, Block(Declare(x, Int, Int(1)), Assign(x, Add(Var(x), Int(1))), " \
      "While(Lt(Var(x), Int(3)), Block(Assign(x, Add(Var(x), Int(1))))), Var(x))))"
  }.freeze

  TEXT_CASES.each_with_index do |(input, expected), i|
    define_method("test_ast_text_#{i}_#{input.gsub(/\W+/, '_')[0, 24]}") do
      out, err, code = ast("#{input}\n")
      assert_equal [expected, "", 0], [out.chomp, err, code], input
    end
  end

  # 受け入れ条件2: 深い入れ子でも落ちず、C0 と同じ木になる(括弧60段)。
  def test_deep_nesting_parses
    out, err, code = ast("#{P::NESTED}\n")
    assert_equal ["Program(Int(1))\n", "", 0], [out, err, code]
  end

  # 既知の制約(ADR 0083): C1 は VM の呼出し深さの上限(1000)があり、括弧の入れ子は約85段まで。超えたら誤った出力ではなく
  # trap LUMA-R002(スタック溢れ)で終了コード非0になる(成功を装わない)。C0 は Ruby のスタックの範囲で、もっと深く読める。
  def test_nesting_beyond_the_vm_call_depth_traps_instead_of_succeeding
    out, err, code = ast("#{'(' * 200}1#{')' * 200}\n")
    assert_equal "", out
    refute_equal 0, code
    assert_match(/LUMA-R002/, err)
  end

  # 受け入れ条件2: 左結合の長い連鎖(200項、改行をまたぐ)。
  def test_long_left_assoc_chain
    out, _err, code = ast("#{P::LONG_CHAIN}\n")
    assert_equal 0, code
    assert_equal 199, out.scan("Add(").size
    assert out.start_with?("Program(Add(Add(Add(")
  end

  # --- 受け入れ条件3: 構文エラーの診断(code・位置・メッセージ・終了コード)。位置は1始まりの行・Unicode スカラー値の列 ---
  MESSAGES = {
    "LUMA-P001" => ["", "expected expression but found end of input"],
    "LUMA-P002" => ["(1 + 2", "expected ')' to close '(' but found end of input"],
    "LUMA-P003" => ["1 2", "unexpected integer \"2\" after expression"],
    "LUMA-P004" => ["def f: Int\n  1\n", "expected 'end' to close 'def' at byte 0 but found end of input"],
    "LUMA-P005" => ["def f Int\nend", "expected ':' and a return type but found identifier \"Int\""],
    "LUMA-P006" => ["def f: Int\n  def g: Int\n  end\nend",
                    "'def' is only allowed at top level"],
    "LUMA-P007" => ["1 < 2 < 3", "comparison operators do not chain; add parentheses"]
  }.freeze

  MESSAGES.each do |code_name, (input, message)|
    define_method("test_diagnostic_#{code_name.downcase.tr('-', '_')}_message_and_exit_code") do
      out, err, code = ast("#{input}\n")
      assert_equal ["", 2], [out, code]
      assert_match(/\Ain\.lm:\d+:\d+: error\[#{code_name}\]: #{Regexp.escape(message)}\n\z/, err)
    end
  end

  P::EXPECTED_ERRORS.each do |name, (diag_code, position)|
    define_method("test_diagnostic_position_#{name}") do
      out, err, code = ast(P::SOURCES.fetch(name))
      assert_equal ["", 2], [out, code]
      assert_match(/\Ain\.lm:#{position}: error\[#{diag_code}\]: /, err, name)
    end
  end

  # UTF-8: 列は Unicode スカラー値の数(「あ」は3バイトで1列、絵文字は4バイトで1列)。CRLF の CR は前の行に含む。
  def test_diagnostic_column_counts_scalars_not_bytes
    _o, err, code = ast("\"あ😀\" 2\n")
    assert_equal 2, code
    assert_match(/\Ain\.lm:1:6: error\[LUMA-P003\]: unexpected integer "2" after expression\n\z/, err)
  end

  def test_diagnostic_position_with_crlf
    _o, err, = ast("def f: Int\r\n  1 2\r\nend\r\n")
    assert_match(/\Ain\.lm:2:5: error\[LUMA-P003\]: unexpected integer "2" after statement\n\z/, err)
  end

  # 字句エラーは Parser に届く前に Lexer の診断のまま(code L002)で、終了コード2。
  def test_lexical_error_is_reported_by_ast_too
    out, err, code = ast("1 @ 2\n")
    assert_equal ["", 2], [out, code]
    assert_match(/\Ain\.lm:1:3: error\[LUMA-L002\]: unexpected character "@"\n\z/, err)
  end

  # --- 受け入れ条件4: ast --json(キー順、Span は UTF-8 バイト位置の半開区間、line・column は表示用) ---
  def test_ast_json_for_multibyte_string_and_add
    out, err, code = c1_on("\"あ\" + 1\n", "ast", "--json")
    assert_equal ["", 0], [err, code]
    root = JSON.parse(out)
    assert_equal %w[type span line column children], root.keys
    assert_equal({ "source_id" => 0, "start_byte" => 0, "end_byte" => 9 }, root["span"])
    add = root["children"].first
    assert_equal "Add", add["type"]
    str, one = add["children"]
    assert_equal ["Str", "あ", 0, 5], [str["type"], str["value"], *byte_range(str)]
    assert_equal %w[type span line column value children], str.keys
    assert_equal ["Int", "1", 8, 9, 1, 7], [one["type"], one["value"], *byte_range(one), one["line"], one["column"]]
  end

  def byte_range(node) = node["span"].values_at("start_byte", "end_byte")

  # name を持つ節(Def・Param・TypeRef・Var・Call)と value を持つ節のキー順(type, span, line, column, value, name, children)。
  def test_ast_json_names_and_empty_children
    out, = c1_on("def f(a: Int): Int\n  a\nend\n", "ast", "--json")
    def_node = JSON.parse(out)["children"].first
    assert_equal %w[type span line column name children], def_node.keys
    assert_equal %w[Def f], [def_node["type"], def_node["name"]]
    param, ret, body = def_node["children"]
    assert_equal %w[Param a], [param["type"], param["name"]]
    assert_equal ["TypeRef", "Int", []], [ret["type"], ret["name"], ret["children"]]
    assert_equal ["Block", ["Var"]], [body["type"], body["children"].map { |c| c["type"] }]
    # 空の配列の書式は `[]`(ADR 0078)。
    assert_includes out, "\"children\": []"
  end

  def test_ast_json_bool_value_is_json_boolean_and_int_value_is_string
    out, = c1_on("true\n", "ast", "--json")
    assert_equal true, JSON.parse(out)["children"].first["value"]
    out, = c1_on("42\n", "ast", "--json")
    assert_equal "42", JSON.parse(out)["children"].first["value"]
  end

  # 空の本文のBlockの Span は、終端のトークンの開始位置の空区間(C0 の block_span)。
  def test_empty_block_span_is_empty_range_at_terminator
    out, = c1_on("def f: Unit\nend\n", "ast", "--json")
    body = JSON.parse(out)["children"].first["children"].last
    assert_equal ["Block", 12, 12], [body["type"], body["span"]["start_byte"], body["span"]["end_byte"]]
  end

  # 括弧の Span は括弧を含める(ノードにはしない)。
  def test_parenthesized_span_includes_parens
    out, = c1_on("((1))\n", "ast", "--json")
    node = JSON.parse(out)["children"].first
    assert_equal ["Int", 0, 5], [node["type"], node["span"]["start_byte"], node["span"]["end_byte"]]
  end

  # --- 受け入れ条件4: 範囲外の構文は「未対応」と明示して非0(成功を装わない) ---
  P::UNSUPPORTED.each_key do |name|
    define_method("test_out_of_scope_#{name}_is_explicitly_unsupported") do
      [[], ["--json"]].each do |extra|
        out, err, code = c1_on(P::UNSUPPORTED.fetch(name), "ast", *extra)
        assert_equal ["", 2], [out, code], name
        assert_match(/未対応/, err, name)
        assert_equal 1, err.lines.size, name
      end
    end
  end

  # 範囲外の構文でも、その手前に構文エラーがあれば C0 と同じ診断(未対応で隠さない)。
  def test_syntax_error_before_out_of_scope_construct_is_reported_as_error
    out, err, code = ast("def f Int\n  1\nend\nstruct P\nend\n")
    assert_equal ["", 2], [out, code]
    assert_match(/error\[LUMA-P005\]/, err)
    refute_match(/未対応/, err)
  end

  # tokens は変わらず動く(Parser の追加で Lexer の出力を壊さない)。
  def test_tokens_still_works
    out, _err, code = c1_on("a\n")
    assert_equal 0, code
    assert_equal %w[IDENTIFIER NEWLINE EOF], types_of(out)
  end

  # --- 受け入れ条件1・5: AST は Luma の列挙型・構造体(不変)。エラー伝播は Result と try。フィールド書込み・型パラメータ制約を使わない ---
  PARSER_FILES = %w[ast.lm ast_print.lm parser.lm].freeze

  def test_ast_is_a_luma_enum_with_spans
    text = File.read(File.join(COMPILER, "ast.lm"))
    assert_match(/^enum Node$/, text)
    %w[NProgram NInt NBool NStr NInterp NUnit NVar NUnary NBinary NCall NBlock NAssign NDeclare NIf NWhile NReturn
       NParam NDef NTypeRef NFuncType NArrayLit NIndex NMethodCall NFieldGet NTry].each do |variant|
      assert_match(/^\s+#{variant}\(.*Span\)|^\s+#{variant}$/, text, variant)
    end
    assert_match(/^enum BinOp$/, text)
    assert_match(/^enum UnOp$/, text)
  end

  def test_parser_propagates_errors_with_result_and_try
    text = File.read(File.join(COMPILER, "parser.lm"))
    assert_match(/Result\[Node, Diagnostic\]/, text)
    assert_operator text.scan(/\btry\(/).size, :>=, 20
  end

  def test_parser_sources_do_not_write_struct_fields
    PARSER_FILES.each do |f|
      path = File.join(COMPILER, f)
      assert_path_exists path
      File.readlines(path).each_with_index do |line, i|
        refute_match(/\b[a-z_]\w*\.[a-z_]\w*\s*=[^=]/, line.sub(/#.*/, ""), "#{f}:#{i + 1}")
      end
    end
  end

  def test_parser_sources_do_not_use_type_parameter_bounds_or_with
    PARSER_FILES.each do |f|
      File.readlines(File.join(COMPILER, f)).each_with_index do |line, i|
        code = line.sub(/#.*/, "")
        refute_match(/\[\s*[A-Z]\w*\s*:\s*[A-Z]/, code, "#{f}:#{i + 1}")
        refute_match(/\.with\(/, code, "#{f}:#{i + 1}")
      end
    end
  end

  # --- 必要なテスト: Ruby製 Parser・AST を読み込まない(C1 の exec 中の ast) ---
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    lbc, out, *args = ARGV
    code = Luma::CLI.new(["exec", lbc, "--", *args], stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out, $LOADED_FEATURES.join("\n"))
    exit code
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces|json_writer)(\.rb|/)}x

  def test_c1_ast_does_not_load_the_ruby_parser
    lib = File.join(LumaTestHelper::ROOT, "lib")
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      src = File.join(dir, "in.lm")
      File.write(src, "def f: Int\n  1 + 2\nend\n")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT,
                                       self.class.lbc, list, "ast", src, "--json")
      assert_equal 0, status.exitstatus, err
      files = File.read(list).split("\n").select { |f| f.start_with?("#{lib}/") }.map { |f| f.delete_prefix("#{lib}/") }
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
    end
  end
end

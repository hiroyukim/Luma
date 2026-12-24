# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "struct_helpers"

# Issue #14(構造体)受け入れ条件: ASTの観察出力(`ast`、`ast --json`)。根拠: compiler_blueprint 10節(観察出力)、ADR 0007・0013。
class StructASTM5Test < Minitest::Test
  include StructHelpers

  def test_ast_to_s
    ast = parse(with_user('User.new(name: "A", age: 20).age'))
    assert_includes ast.to_s, "StructDef(User, [FieldDecl(name, String), FieldDecl(age, Int)])"
    assert_includes ast.to_s, 'FieldGet(StructNew(User, name: Str("A"), age: Int(20)), age)'
  end

  def json_of(text) = Luma::ASTPrinter.new(source(text)).to_h(parse(text))

  def test_ast_json_struct_declaration
    struct = json_of(with_user("0"))[:children][0]
    assert_equal %w[StructDef User], [struct[:type], struct[:name]]
    kinds = struct[:children].map { |c| c[:type] }
    assert_equal %w[FieldDecl FieldDecl], kinds
    assert_equal "name", struct[:children][0][:name]
  end

  def test_ast_json_constructor_and_field_get
    get = json_of(with_user('User.new(name: "A", age: 20).age'))[:children][1][:children].last[:children][0]
    assert_equal %w[FieldGet age], [get[:type], get[:name]]
    ctor = get[:children][0]
    assert_equal %w[StructNew User], [ctor[:type], ctor[:name]]
    kinds = ctor[:children].map { |c| c[:type] }
    assert_equal %w[FieldInit FieldInit], kinds
  end
end

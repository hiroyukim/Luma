# frozen_string_literal: true

require_relative "typecheck/typed_node"
require_relative "typecheck/statements"
require_relative "typecheck/expressions"
require_relative "typecheck/structs"
require_relative "typecheck/arrays"
require_relative "typecheck/generics"
require_relative "typecheck/instantiation"
require_relative "typecheck/inference"
require_relative "typecheck/specialization"
require_relative "typecheck/generic_functions"
require_relative "typecheck/enums"
require_relative "typecheck/patterns"
require_relative "typecheck/cases"
require_relative "typecheck/try"
require_relative "typecheck/defer"
require_relative "typecheck/blocks"

module Luma
  # ローカル推論と関数シグネチャに基づく型検査(Issue #12、設計書3.1・3.3・6、ADR 0008・0010)。
  # 最初の診断で CompileError を投げる。ASTは変更せず、TypedNodeの木を返す。
  class TypeChecker
    include Statements
    include Expressions

    TYPES = { "Int" => :Int, "Bool" => :Bool, "Unit" => :Unit, "String" => :String, "Bytes" => :Bytes }.freeze

    include Structs
    include Arrays
    include Enums
    include GenericFunctions
    include Patterns
    include Cases
    include Try
    include Defer
    include Blocks

    # 型名(検査済み)から型のシンボルへ。構造体は名前そのもの(:User)で、組込み型の名前とは衝突しない。
    # 型注釈(TypeRef)から型の記号へ。型引数を持つ型は `Array[T]` を :"Array[T]"、`Result[T, E]` を
    # :"Result[T,E]" にする(ADR 0017・0019)。検査済みの注釈だけを渡す。
    def self.type_symbol(type_ref)
      if type_ref.is_a?(AST::FuncTypeRef)
        return Types.function_of(type_ref.params.map { |param| type_symbol(param) }, type_symbol(type_ref.return_type))
      end

      TYPES.fetch(type_ref.name) { Types.applied(type_ref.name, type_ref.args.map { |arg| type_symbol(arg) }) }
    end

    Signature = Struct.new(:params, :return_type)

    # 警告(LUMA-W001/W002)。検査を止めない診断で、checkの後に読む。
    attr_reader :warnings

    def check(program)
      @warnings = []
      collect_declarations(program)
      plain = collect_functions(program)
      if Entry.definitions?(program)
        TypedNode.new(program, :Unit, check_definitions(plain), enum_table)
      else
        start_scope(nil)
        child = check_expr(program.expression)
        TypedNode.new(program, child.type, [child], enum_table)
      end
    end

    private

    # 関数は前方参照・再帰を許すため、本体より先にシグネチャを集める。
    def collect_signatures(defs)
      defs.each_with_object(builtin_signatures) do |d, table|
        fail_at("LUMA-T005", "function '#{d.name}' is already defined", d.span) if table.key?(d.name)
        params = resolve_param_types(d)
        table[d.name] = Signature.new(params, resolve_type(d.return_type))
      end
    end

    # 組込み関数(ADR 0012)は利用者の関数と同じ表に入れる。同名の定義はT005で拒否する。
    def builtin_signatures
      Builtins::FUNCTIONS.transform_values { |spec| Signature.new(spec.params, spec.return_type) }
    end

    # 関数が新しいローカル領域を作る(3.1)。varsは名前->型(関数全体)、flowは事前代入済みの名前の集合。
    # flowがnilなら到達不能(returnの後)。
    def start_scope(return_type)
      @vars = {}
      @flow = Set.new
      @return_type = return_type
      @in_block = false
    end

    # 末尾の式だけが期待される型を受ける(ブロックの値になる)。
    def check_block(block, expected = nil)
      last = block.statements.length - 1
      children = block.statements.each_with_index.map { |s, i| check_expr(s, i == last ? expected : nil) }
      check_statement_cases(block.statements, children)
      TypedNode.new(block, children.empty? ? :Unit : children.last.type, children)
    end

    # expectedは、その位置で期待される型(宣言・引数・戻り型・フィールド型など)か、無ければnil。
    # 引数のないNoneなど、式だけでは型が決まらないコンストラクタが使う(ADR 0019)。
    def check_expr(node, expected = nil)
      case node
      when AST::Int then leaf(node, :Int)
      when AST::Bool then leaf(node, :Bool)
      when AST::Unit then leaf(node, :Unit)
      when AST::Str then leaf(node, :String)
      when AST::Interp then check_interpolation(node)
      when AST::Var then check_var(node, expected)
      when AST::Neg, AST::Pos then check_unary(node)
      when AST::Binary then check_binary(node)
      else check_statement(node, expected)
      end
    end

    def check_statement(node, expected)
      case node
      when AST::Call then check_named_call(node, expected)
      when AST::Assign then check_assign(node)
      when AST::Declare then check_declare(node)
      when AST::If then check_if(node, expected)
      when AST::While then check_while(node)
      when AST::Return then check_return(node)
      when AST::Block then check_block(node, expected)
      when AST::Case, AST::Try, AST::Defer then check_enum_expr(node, expected)
      else check_struct_expr(node, expected)
      end
    end

    def leaf(node, type) = TypedNode.new(node, type)

    def check_var(node, expected)
      return check_ctor_var(node, expected) if @ctors.key?(node.name)

      type = @vars[node.name]
      fail_at("LUMA-T002", "undefined variable '#{node.name}'", node.span) unless type
      reject_function_value(node.name, node.span) if Types.function?(type)
      if @flow && !@flow.include?(node.name)
        fail_at("LUMA-T003", "variable '#{node.name}' is not assigned on every path before this read", node.span)
      end
      leaf(node, type)
    end

    def expect_type(typed, expected, what)
      return typed if compatible?(typed.type, expected)

      fail_at("LUMA-T001", "#{what} must be #{expected}, got #{typed.type}", typed.span)
    end

    def compatible?(actual, expected) = actual == :Never || actual == expected

    def fail_at(code, message, span)
      raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
    end
  end
end

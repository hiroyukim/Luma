# frozen_string_literal: true

require_relative "typecheck/typed_node"
require_relative "typecheck/statements"
require_relative "typecheck/expressions"
require_relative "typecheck/structs"
require_relative "typecheck/arrays"
require_relative "typecheck/enums"
require_relative "typecheck/patterns"
require_relative "typecheck/cases"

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
    include Patterns
    include Cases

    # 型名(検査済み)から型のシンボルへ。構造体は名前そのもの(:User)で、組込み型の名前とは衝突しない。
    # 型注釈(TypeRef)から型の記号へ。配列は `Array[T]` を :"Array[T]" にする(ADR 0017)。検査済みの注釈だけを渡す。
    def self.type_symbol(type_ref)
      return Types.array_of(type_symbol(type_ref.args.first)) if type_ref.name == "Array"

      TYPES.fetch(type_ref.name) { type_ref.name.to_sym }
    end

    Signature = Struct.new(:params, :return_type)

    # 警告(LUMA-W001/W002)。検査を止めない診断で、checkの後に読む。
    attr_reader :warnings

    def check(program)
      @warnings = []
      collect_declarations(program)
      @functions = collect_signatures(program.items.grep(AST::Def))
      if Entry.definitions?(program)
        TypedNode.new(program, :Unit, program.items.grep(AST::Def).map { |d| check_def(d) })
      else
        start_scope(nil)
        child = check_expr(program.expression)
        TypedNode.new(program, child.type, [child])
      end
    end

    private

    # 関数は前方参照・再帰を許すため、本体より先にシグネチャを集める。
    def collect_signatures(defs)
      defs.each_with_object(builtin_signatures) do |d, table|
        fail_at("LUMA-T005", "function '#{d.name}' is already defined", d.span) if table.key?(d.name)
        params = d.params.map { |p| resolve_type(p.type) }
        table[d.name] = Signature.new(params, resolve_type(d.return_type))
      end
    end

    # 組込み関数(ADR 0012)は利用者の関数と同じ表に入れる。同名の定義はT005で拒否する。
    def builtin_signatures
      Builtins::FUNCTIONS.transform_values { |spec| Signature.new(spec.params, spec.return_type) }
    end

    def resolve_type(type_ref)
      return resolve_array_type(type_ref) if type_ref.name == "Array" || type_ref.args.any?
      return TYPES.fetch(type_ref.name) if TYPES.key?(type_ref.name)
      return type_ref.name.to_sym if @structs.key?(type_ref.name) || @enums.key?(type_ref.name)

      fail_at("LUMA-T002", "undefined type '#{type_ref.name}'", type_ref.span)
    end

    # 関数が新しいローカル領域を作る(3.1)。varsは名前->型(関数全体)、flowは事前代入済みの名前の集合。
    # flowがnilなら到達不能(returnの後)。
    def start_scope(return_type)
      @vars = {}
      @flow = Set.new
      @return_type = return_type
    end

    def check_block(block)
      children = block.statements.map { |s| check_expr(s) }
      check_statement_cases(block.statements, children)
      TypedNode.new(block, children.empty? ? :Unit : children.last.type, children)
    end

    def check_expr(node)
      case node
      when AST::Int then leaf(node, :Int)
      when AST::Bool then leaf(node, :Bool)
      when AST::Unit then leaf(node, :Unit)
      when AST::Str then leaf(node, :String)
      when AST::Interp then check_interpolation(node)
      when AST::Var then check_var(node)
      when AST::Neg, AST::Pos then check_unary(node)
      when AST::Binary then check_binary(node)
      else check_statement(node)
      end
    end

    def check_statement(node)
      case node
      when AST::Call then check_named_call(node)
      when AST::Assign then check_assign(node)
      when AST::Declare then check_declare(node)
      when AST::If then check_if(node)
      when AST::While then check_while(node)
      when AST::Return then check_return(node)
      when AST::Block then check_block(node)
      when AST::Case then check_case(node)
      else check_struct_expr(node)
      end
    end

    def leaf(node, type) = TypedNode.new(node, type)

    def check_var(node)
      return check_ctor_var(node) if @ctors.key?(node.name)

      type = @vars[node.name]
      fail_at("LUMA-T002", "undefined variable '#{node.name}'", node.span) unless type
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

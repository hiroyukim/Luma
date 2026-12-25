# frozen_string_literal: true

require_relative "lowering_statements"
require_relative "lowering_arrays"
require_relative "lowering_structs"
require_relative "lowering_enums"
require_relative "lowering_defers"
require_relative "lowering_blocks"

module Luma
  module HIR
    # 型付きAST(TypedNode)からHIRを作る。範囲は Int/Bool/Unit/String(ADR 0030)と、それらの配列(ADR 0033)・構造体(ADR 0035)・
    # 列挙型と case/in(Option/Resultを含む。ADR 0039。`try` はADR 0041。`defer` はADR 0048)、doブロックと `each`(ADR 0052)、
    # ローカル、算術・比較・短絡、if/while、トップレベル関数と呼出し、return(ADR 0027)。範囲外の構文・型は、黙って捨てず LUMA-H001 で拒否する。
    # 型検査済みの入力を前提にするので、型の食い違いはここでは検査しない。
    class Lowering
      include Statements
      include Arrays
      include Structs
      include Enums
      include Defers
      include Blocks

      BINARY = {
        AST::Add => :add, AST::Sub => :sub, AST::Mul => :mul, AST::Div => :div, AST::Rem => :rem,
        AST::Eq => :eq, AST::Ne => :ne, AST::Lt => :lt, AST::Le => :le, AST::Gt => :gt, AST::Ge => :ge
      }.freeze

      def lower(typed)
        @types = TypeTable.new(struct_declarations(typed.node), typed.enums || [])
        @next_symbol = 0
        definitions = typed.children.select { |child| child.node.is_a?(AST::Def) }
        if Entry.definitions?(typed.node)
          lower_definitions(typed, definitions)
        else
          lower_expression_program(typed)
        end
      end

      private

      def lower_definitions(typed, definitions)
        reject_unsupported_items(typed.node)
        intern_structs(typed.node)
        intern_enums(typed.node)
        @function_symbols = definitions.to_h { |d| [d.node.name, new_symbol] }
        functions = definitions.map { |definition| lower_function(definition) }
        main = functions.find { |function| function.name == "main" }
        Program.new(types: @types, functions: functions, main: main.symbol, symbol_count: @next_symbol,
                    span: typed.span)
      end

      # 単一式のプログラム(M1〜M3)は、その式を本体とする引数なしの `main` として扱う。
      def lower_expression_program(typed)
        @function_symbols = { "main" => new_symbol }
        @locals = {}
        @local_list = []
        body = lower_expr(typed.children.first)
        function = Function.new(symbol: @function_symbols["main"], name: "main", params: [], locals: @local_list.freeze,
                                return_type: type_id(typed.type, typed.span), body: body, span: typed.span)
        Program.new(types: @types, functions: [function], main: function.symbol, symbol_count: @next_symbol,
                    span: typed.span)
      end

      def lower_function(definition)
        node = definition.node
        @locals = {}
        @local_list = []
        params = node.params.map do |param|
          declare_local(param.name, type_id(TypeChecker.type_symbol(param.type), param.span))
        end
        @return_type = type_id(TypeChecker.type_symbol(node.return_type), node.span)
        body = lower_expr(definition.children.first)
        return_type = @return_type
        Function.new(symbol: @function_symbols.fetch(node.name), name: node.name, params: params,
                     locals: @local_list.freeze, return_type: return_type, body: body, span: node.span)
      end

      def declare_local(name, type)
        symbol = new_symbol
        @locals[name] = symbol
        @local_list << Local.new(symbol: symbol, name: name, type: type)
        symbol
      end

      # 型検査は関数全体で1つの名前に1つの型を割り当てるので、名前ごとに1つのローカルにする。
      def local_for(name, type)
        @locals[name] || declare_local(name, type)
      end

      def local_symbol(node) = @locals[node.name] || unsupported!("name '#{node.name}'", node.span)

      def new_symbol = SymbolId.new(@next_symbol).tap { @next_symbol += 1 }

      def type_id(name, span)
        @types.id_of(name) || unsupported!("type #{name}", span)
      end

      def lower_expr(typed)
        node = typed.node
        type = type_id(typed.type, typed.span)
        case node
        when AST::Int, AST::Bool, AST::Unit, AST::Str, AST::Interp then lower_literal(typed, type)
        when AST::Var then lower_var(typed, type)
        when AST::Pos then lower_expr(typed.children.first)
        when AST::Neg then Unary.new(op: :neg, operand: lower_expr(typed.children.first), type: type, span: node.span)
        when AST::And, AST::Or then lower_logical(typed, type)
        when AST::Binary then lower_binary(typed, type)
        else lower_statement(typed, type)
        end
      end

      # リテラルと文字列補間(ADR 0012)。文字列リテラルの値は復号済みの不変UTF-8文字列。
      def lower_literal(typed, type)
        node = typed.node
        case node
        when AST::Interp then Interp.new(parts: lower_all(typed.children), type: type, span: node.span)
        when AST::Unit then Const.new(value: UNIT, type: type, span: node.span)
        when AST::Str then Const.new(value: node.value.dup.freeze, type: type, span: node.span)
        else Const.new(value: node.value, type: type, span: node.span)
        end
      end

      def lower_binary(typed, type)
        left, right = typed.children.map { |child| lower_expr(child) }
        Binary.new(op: BINARY.fetch(typed.node.class), left: left, right: right, type: type, span: typed.span)
      end

      def lower_logical(typed, type)
        left, right = typed.children.map { |child| lower_expr(child) }
        Logical.new(op: typed.node.is_a?(AST::And) ? :and : :or, left: left, right: right, type: type, span: typed.span)
      end
    end
  end
end

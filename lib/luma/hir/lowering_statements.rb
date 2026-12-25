# frozen_string_literal: true

module Luma
  module HIR
    class Lowering
      # 文と呼出しの下げ方。Loweringが使う(IDの採番など状態はLoweringが持つ)。
      module Statements
        # Hostを使う組込みは、資源の開閉(open_resource/close_resource。ADR 0048)だけを範囲に入れる。
        BUILTINS = %w[bytesize scalar_count open_resource close_resource].freeze
        DECLARATIONS = [AST::StructDef, AST::EnumDef, AST::Def, AST::InterfaceDef, AST::ImplDef].freeze
        SUPPORTED = "Int/Bool/Unit/String/Array/struct/enum, locals, if/while/case/try/defer/do blocks, functions"

        private

        def lower_statement(typed, type)
          node = typed.node
          case node
          when AST::Assign, AST::Declare then lower_set(typed, type)
          when AST::If then lower_if(typed, type)
          when AST::While then lower_while(typed, type)
          when AST::Return then lower_return(typed, type)
          when AST::Block then Block.new(statements: lower_all(typed.children), type: type, span: node.span)
          when AST::Call then lower_call(typed, type)
          when AST::ArrayLit, AST::Index, AST::MethodCall then lower_array(typed, type)
          when AST::StructNew, AST::FieldGet then lower_struct(typed, type)
          else lower_other_statement(typed, type)
          end
        end

        # トップレベルは関数・構造体・列挙型・interface・implの宣言を受ける。その他は範囲外。interface・implは、型検査が下げた
        # `Type@Iface.method` の関数(型付きの木の子)を下げるので、宣言そのものはHIRに載せず飛ばす(ADR 0050)。
        # ジェネリックな関数・列挙型の雛形(`def f[T]`・`enum Box[T]`)は下げない: 型検査が単相化した実体(関数 `f[Int]` は型付きの木の
        # 子、列挙型 `Box[Int]` は列挙型表)を下げる(ADR 0044)。
        def reject_unsupported_items(program)
          program.items.each do |item|
            next if DECLARATIONS.any? { |declaration| item.is_a?(declaration) }

            unsupported!(item.class.name.split("::").last, item.span)
          end
        end

        def lower_other_statement(typed, type)
          return lower_case(typed, type) if typed.node.is_a?(AST::Case)
          return lower_try(typed, type) if typed.node.is_a?(AST::Try)
          return lower_defer(typed, type) if typed.node.is_a?(AST::Defer)
          return lower_do_block(typed, type) if typed.node.is_a?(AST::DoBlock)
          return lower_block_call(typed, type) if typed.node.is_a?(AST::BlockInvoke)

          unsupported!(typed.node.class.name.split("::").last, typed.node.span)
        end

        def lower_all(typed_nodes) = typed_nodes.map { |child| lower_expr(child) }.freeze

        def lower_while(typed, type)
          condition, body = lower_all(typed.children)
          While.new(condition: condition, body: body, type: type, span: typed.span)
        end

        def lower_return(typed, type)
          value = typed.children.first && lower_expr(typed.children.first)
          Return.new(value: value, type: type, span: typed.span)
        end

        # 値を先に下げてから名前を束縛する(`x = x + 1` の右辺は、古い束縛を読む)。
        def lower_set(typed, type)
          value = lower_expr(typed.children.first)
          value_type = typed.children.first.type == :Never ? :Unit : typed.children.first.type
          symbol = local_for(typed.node.name, type_id(value_type, typed.span))
          LocalSet.new(symbol: symbol, value: value, type: type, span: typed.span)
        end

        def lower_if(typed, type)
          condition, then_branch, else_branch = typed.children.map { |child| lower_expr(child) if child }
          If.new(condition: condition, then_branch: then_branch, else_branch: else_branch, type: type, span: typed.span)
        end

        def lower_call(typed, type)
          node = typed.node
          variant = @types.variant_index(type, node.name)
          return lower_variant_new(typed, type, variant) if variant
          return lower_builtin(typed, type) if BUILTINS.include?(node.name)

          unsupported!("call to builtin '#{node.name}'", node.span) if Builtins::FUNCTIONS.key?(node.name)
          unsupported!("call with type arguments", node.span) unless node.type_args.empty?
          lower_user_call(typed, type)
        end

        def lower_user_call(typed, type)
          node = typed.node
          callee = @function_symbols[node.name] || unsupported!("call to '#{node.name}'", node.span)
          Call.new(callee: callee, name: node.name, arguments: lower_all(typed.children), type: type, span: node.span)
        end

        # 現バイトコードで対応済みの、Bytesを使わない文字列の組込み(ADR 0012)。他の組込みは未対応。
        def lower_builtin(typed, type)
          BuiltinCall.new(name: typed.node.name, arguments: lower_all(typed.children), type: type,
                          span: typed.node.span)
        end

        def unsupported!(what, span)
          raise CompileError, Diagnostic.new(
            code: "LUMA-H001", primary_span: span,
            message: "#{what} is not supported by the HIR/MIR pipeline yet (#{SUPPORTED})"
          )
        end
      end
    end
  end
end

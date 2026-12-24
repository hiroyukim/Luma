# frozen_string_literal: true

module Luma
  class TypeChecker
    # do ブロックと最小閉包の検査(設計書3.1・3.3・3.6、ADR 0016 第3節、ADR 0021)。
    # ブロックは第2級: 関数型は関数の末尾の仮引数の位置だけにあり、値としては呼出し(`block(x)`)にしか使えない。
    # ブロックの本体は、外側にすでにあるローカルを読み書きでき、新しい名前と引数はブロックの中だけで有効。
    module Blocks
      private

      # 関数の仮引数の型。末尾の仮引数だけは関数型(FuncTypeRef)を取れる。
      def resolve_param_types(definition)
        last = definition.params.length - 1
        definition.params.each_with_index.map do |param, i|
          i == last && param.type.is_a?(AST::FuncTypeRef) ? resolve_block_type(param.type) : resolve_type(param.type)
        end
      end

      def resolve_block_type(type_ref)
        Types.function_of(type_ref.params.map { |param| resolve_type(param) }, resolve_type(type_ref.return_type))
      end

      def reject_function_type(type_ref)
        fail_at("LUMA-T043", "function type #{type_ref} is only allowed as the last parameter of a function",
                type_ref.span)
      end

      # 関数型のローカル(ブロック引数)は呼出しにだけ使える。値として読む・代入・引数にすることは拒否する。
      def reject_function_value(name, span)
        fail_at("LUMA-T043", "'#{name}' is a block parameter; it can only be called, as #{name}(...)", span)
      end

      # `name(args)` が、関数型のローカル(ブロック引数)の呼出しか。
      def block_local?(name) = Types.function?(@vars[name])

      def check_block_invoke(node)
        fail_at("LUMA-T044", "'#{node.name}' is a block parameter and does not take a block", node.span) if node.block
        fn_type = @vars.fetch(node.name)
        args = check_arguments(node, Types.function_params(fn_type), "block")
        TypedNode.new(AST::BlockInvoke.new(name: node.name, arguments: node.arguments, span: node.span),
                      Types.function_return(fn_type), args)
      end

      # 呼出しに渡した引数の型。ブロックを取る関数は、ブロックが末尾の引数になる(呼出し側の明示的な引数は1つ少ない)。
      def explicit_params(node, signature)
        takes_block = Types.function?(signature.params.last)
        if node.block && !takes_block
          fail_at("LUMA-T044", "function '#{node.name}' does not take a block", node.block.span)
        end
        if takes_block && !node.block
          fail_at("LUMA-T044", "function '#{node.name}' needs a 'do ... end' block",
                  node.span)
        end
        takes_block ? signature.params[0...-1] : signature.params
      end

      # ブロックの本体を検査して、関数型 fn_type の値を作る。引数の個数は関数型と一致させる(暗黙の it・番号引数は無い)。
      def check_do_block(block, fn_type)
        params = Types.function_params(fn_type)
        if block.params.length != params.length
          fail_at("LUMA-T009", "this block takes #{params.length} parameter(s), got #{block.params.length}", block.span)
        end
        in_block_scope do
          bind_block_params(block, params)
          body = check_block(block.body, Types.function_return(fn_type))
          check_block_value(block, body, Types.function_return(fn_type))
          TypedNode.new(block, fn_type, [body])
        end
      end

      # ブロックの中で作った名前・型・代入状態は外へ出さない。外側のローカルへの代入は型だけが残る(ブロックが
      # 実行されるとは限らないので、事前代入には数えない)。
      def in_block_scope
        vars = @vars.dup
        flow = @flow&.dup
        was = @in_block
        @in_block = true
        yield
      ensure
        @vars = vars
        @flow = flow
        @in_block = was
      end

      def bind_block_params(block, types)
        seen = []
        block.params.zip(types).each do |param, type|
          if seen.include?(param.name)
            fail_at("LUMA-T005", "block parameter '#{param.name}' is already declared",
                    param.span)
          end
          reject_constructor_name(param.name, param.span)
          if @vars.key?(param.name)
            warn_at("LUMA-W003", "block parameter '#{param.name}' hides a local of the same name", param.span)
          end
          seen << param.name
          bind(param.name, type)
        end
      end

      def check_block_value(block, body, expected)
        return if compatible?(body.type, expected)

        last = block.body.statements.last
        fail_at("LUMA-T001", "block value must be #{expected}, got #{body.type}", last ? last.span : block.span)
      end

      # `array.each do |item| ... end`: 要素を先頭から順に渡す。ブロックはUnit(ADR 0021)。
      def check_each(node, object)
        fail_at("LUMA-T044", "method 'each' needs a 'do ... end' block", node.span) unless node.block
        unless node.arguments.empty?
          fail_at("LUMA-T009", "method 'each' takes 0 argument(s), got #{node.arguments.length}", node.span)
        end
        block = check_do_block(node.block, Types.function_of([Types.element(object.type)], :Unit))
        TypedNode.new(node, :Unit, [object, block])
      end
    end
  end
end

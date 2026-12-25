# frozen_string_literal: true

module Luma
  class Compiler
    # 文(代入・宣言・if・while・return・ブロック)と呼出しのコード生成。状態(@instructions等)はCompilerが持つ。
    module Statements
      private

      def emit_statement(typed)
        case typed.node
        when AST::Call, AST::BlockInvoke then emit_call(typed)
        when AST::Assign, AST::Declare then emit_store(typed).then { emit_unit(typed.span) }
        when AST::If then emit_if(typed)
        when AST::While then emit_while(typed).then { emit_unit(typed.span) }
        when AST::Return then emit_return(typed)
        when AST::Block then emit_block(typed)
        when AST::StructNew, AST::FieldGet then emit_struct(typed)
        when AST::ArrayLit, AST::Index, AST::MethodCall then emit_array(typed)
        else emit_enum_expr(typed)
        end
      end

      def emit_call(typed)
        return emit_block_invoke(typed) if typed.node.is_a?(AST::BlockInvoke)
        return emit_map_new(typed) if typed.node.name == Types::MAP # `Map[K, V]()`(ADR 0061)

        variant = variant_for(typed)
        return emit_variant_call(typed, variant) if variant

        typed.children.each { |arg| emit_node(arg) }
        builtin = Builtins::FUNCTIONS[typed.node.name]
        return emit_builtin(builtin, typed) if builtin

        emit(:CALL, [@indices.fetch(typed.node.name), typed.children.length], typed.span)
      end

      # `string_from_utf8` だけは、結果の Option[String] の列挙型表の添字をオペランドにする(ADR 0062)。
      def emit_builtin(builtin, typed)
        operand = builtin.opcode == :STR_FROM_BYTES ? @enum_types.index { |enum| enum.name.to_sym == typed.type } : nil
        emit(builtin.opcode, operand, typed.span)
      end

      def emit_store(typed)
        value = typed.children.first
        emit_node(value)
        emit(:STORE_LOCAL, slot_for(typed.node.name), typed.span)
      end

      def emit_if(typed)
        condition, then_branch, else_branch = typed.children
        emit_node(condition)
        to_else = emit(:JUMP_IF_FALSE, nil, typed.span)
        emit_node(then_branch)
        to_end = emit(:JUMP, nil, typed.span)
        patch(to_else)
        else_branch ? emit_node(else_branch) : emit_unit(typed.span)
        patch(to_end)
      end

      def emit_while(typed)
        condition, body = typed.children
        start = @instructions.length
        emit_node(condition)
        to_end = emit(:JUMP_IF_FALSE, nil, typed.span)
        emit_node(body)
        emit(:POP, nil, typed.span)
        emit(:JUMP, start, typed.span)
        patch(to_end)
      end

      # `defer do ... end`(ADR 0020)。`DEFER 終端` が登録して本体を飛ばし、本体はDEFER_ENDで終わる。
      # 本体は関数の終了時に別途実行されるので、値(Unit)は捨ててスタックの高さを保つ。式としてのdeferはUnit。
      def emit_defer(typed)
        span = typed.span
        start = emit(:DEFER, nil, span)
        emit_node(typed.children.first)
        emit(:POP, nil, span)
        finish = emit(:DEFER_END, nil, span)
        @instructions[start] = Bytecode::Instruction.new(opcode: :DEFER, operand: finish)
        emit_unit(span)
      end

      def emit_return(typed)
        value = typed.children.first
        value ? emit_node(value) : emit_unit(typed.span)
        emit(:RETURN, nil, typed.span)
      end

      # 末尾の文の値がブロックの値。途中の文の値は捨てる。空ブロックはUnit。
      def emit_block(typed)
        return emit_unit(typed.span) if typed.children.empty?

        typed.children.each_with_index do |statement, i|
          last = i == typed.children.length - 1
          last ? emit_node(statement) : emit_discarded(statement)
        end
      end

      def emit_discarded(typed)
        case typed.node
        when AST::Assign, AST::Declare then emit_store(typed)
        when AST::While then emit_while(typed)
        else emit_node(typed).then { emit(:POP, nil, typed.span) }
        end
      end
    end
  end
end

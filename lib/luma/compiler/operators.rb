# frozen_string_literal: true

module Luma
  class Compiler
    # 二項演算と短絡論理のコード生成。Compilerが使う(ARITHMETIC表はCompilerが持つ)。
    module Operators
      private

      def emit_binary(typed)
        emit_node(typed.children[0])
        emit_node(typed.children[1])
        emit(ARITHMETIC.fetch(typed.node.class), nil, typed.span)
      end

      # a && b: aがfalseなら右辺を評価せずfalse。a || b: aがtrueなら右辺を評価せずtrue。
      def emit_logical(typed)
        and_op = typed.node.is_a?(AST::And)
        emit_node(typed.children[0])
        to_other = emit(:JUMP_IF_FALSE, nil, typed.span)
        and_op ? emit_node(typed.children[1]) : emit_bool(true, typed.span)
        to_end = emit(:JUMP, nil, typed.span)
        patch(to_other)
        and_op ? emit_bool(false, typed.span) : emit_node(typed.children[1])
        patch(to_end)
      end
    end
  end
end

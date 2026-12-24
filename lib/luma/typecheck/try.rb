# frozen_string_literal: true

module Luma
  class TypeChecker
    # `try(expr)` の検査(設計書3.6、ADR 0016・0019)。Resultを返す関数の中だけで使え、Okなら中身の型の値になり、
    # Errならその関数から返る。エラー型は完全一致が必要で、暗黙の変換はしない。
    module Try
      private

      def check_enum_expr(node, expected)
        case node
        when AST::Try then check_try(node)
        when AST::Defer then check_defer(node)
        else check_case(node, expected)
        end
      end

      def check_try(node)
        fail_at("LUMA-T040", "'try' is not allowed in a defer body", node.span) if @in_defer
        fail_at("LUMA-T020", "'try' is not allowed in a do block", node.span) if @in_block
        function = result_parts(@return_type)
        fail_at("LUMA-T019", "'try' can only be used in a function that returns a Result", node.span) unless function
        operand = check_expr(node.operand)
        parts = result_parts(operand.type)
        fail_at("LUMA-T001", "'try' needs a Result value, got #{operand.type}", operand.span) unless parts
        unless parts.last == function.last
          fail_at("LUMA-T021", "'try' error type #{parts.last} does not match the function's error type " \
                               "#{function.last}", operand.span)
        end
        TypedNode.new(node, parts.first, [operand])
      end

      # Result[T,E] なら [T, E](型の記号)、そうでなければnil。
      def result_parts(type)
        parts = type && Types.split(type)
        parts && parts[0] == "Result" ? parts[1] : nil
      end
    end
  end
end

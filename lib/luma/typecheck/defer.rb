# frozen_string_literal: true

module Luma
  class TypeChecker
    # `defer do ... end` の検査(設計書3.4、ADR 0020)。本体はUnitで、return(T028)とtry(T040)を禁止する。
    # 本体は登録時点のローカルを見る(登録より前に代入済みの名前だけ読める)。本体の中で作った名前と型の宣言は
    # 本体の外へ出さない。関数の外と、本体の中のdeferは拒否する(T029)。
    module Defer
      private

      def check_defer(node)
        fail_at("LUMA-T029", "'defer' can only be used inside a function", node.span) if @return_type.nil?
        fail_at("LUMA-T029", "'defer' cannot be nested inside a defer body", node.span) if @in_defer
        if @in_block
          fail_at("LUMA-T041", "'defer' is not allowed in a do block (it belongs to the function)",
                  node.span)
        end

        vars = @vars.dup
        flow = @flow&.dup
        body = check_defer_body(node)
        @vars = vars
        @flow = flow
        TypedNode.new(node, :Unit, [body])
      end

      def check_defer_body(node)
        @in_defer = true
        body = check_block(node.body)
        unless compatible?(body.type, :Unit)
          last = node.body.statements.last
          fail_at("LUMA-T027", "a defer body must have type Unit, got #{body.type}", last.span)
        end
        body
      ensure
        @in_defer = false
      end
    end
  end
end

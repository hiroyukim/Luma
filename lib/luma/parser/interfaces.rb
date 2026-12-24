# frozen_string_literal: true

module Luma
  class Parser
    # インターフェースの宣言 `interface Name ... end` と実装 `impl Iface for Type ... end`(ADR 0016 第3節、ADR 0026)。
    # `for` は予約語にせず、`impl Iface` の直後の位置だけで読む(識別子 `for` を他の場所で使えなくしないため)。
    module Interfaces
      include Cursor

      private

      def parse_interface
        keyword = advance
        name = parse_type_name("interface")
        require_separator("after the interface name")
        signatures = in_body { parse_signatures }
        last = expect_end("'interface'", keyword)
        AST::InterfaceDef.new(name: name.lexeme, signatures: signatures, span: join(keyword.span, last.span))
      end

      def parse_signatures
        signatures = []
        skip_separators
        until %i[end eof].include?(peek.type)
          token = peek
          unless token.type == :def
            error("LUMA-P006", "only 'def' signatures (without a body) are allowed inside an interface, " \
                               "found #{describe(token)}", token)
          end
          signatures << parse_signature
          require_separator("after a method signature") unless peek.type == :end
          skip_separators
        end
        signatures
      end

      # `def name(params): Type`。本体と `end` は無く、型パラメータも持たない(ADR 0026)。
      def parse_signature
        keyword = advance
        name = expect(:identifier, "method name")
        params = peek.type == :lparen ? parse_params : []
        expect(:colon, "':' and a return type")
        return_type = parse_type
        AST::MethodSig.new(name: name.lexeme, params: params, return_type: return_type,
                           span: join(keyword.span, return_type.span))
      end

      def parse_impl
        keyword = advance
        interface = parse_type_name("interface")
        marker = peek
        error("LUMA-P005", "expected 'for' after the interface name but found #{describe(marker)}", marker) unless
          marker.type == :identifier && marker.lexeme == "for"
        advance
        type = parse_type
        require_separator("after the impl header")
        defs = in_body { parse_impl_defs }
        last = expect_end("'impl'", keyword)
        AST::ImplDef.new(interface: interface.lexeme, interface_span: interface.span, type: type, defs: defs,
                         span: join(keyword.span, last.span))
      end

      def parse_impl_defs
        defs = []
        skip_separators
        until %i[end eof].include?(peek.type)
          token = peek
          error("LUMA-P006", "only 'def' is allowed inside an impl, found #{describe(token)}", token) unless
            token.type == :def
          defs << parse_def
          require_separator("after 'end'") unless peek.type == :end
          skip_separators
        end
        defs
      end

      # 大文字で始まる識別子(型と同じ規則)。
      def parse_type_name(what)
        name = expect(:identifier, "#{what} name")
        error("LUMA-P005", "#{what} name must start with an uppercase letter but found #{describe(name)}", name) unless
          name.lexeme.match?(/\A[A-Z]/)
        name
      end
    end
  end
end

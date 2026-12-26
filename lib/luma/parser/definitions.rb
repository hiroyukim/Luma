# frozen_string_literal: true

module Luma
  class Parser
    # トップレベルの関数定義 `def name(params): Type ... end`(設計書3.3)。
    module Definitions
      include Cursor

      private

      def parse_def
        keyword = advance
        name = expect(:identifier, "function name")
        type_params, bounds = @tokens[@pos].type == :lbracket ? parse_bounded_type_params : [[], []]
        params = peek.type == :lparen ? parse_params : []
        expect(:colon, "':' and a return type")
        return_type = parse_type
        require_separator("after the function header")
        body = in_body { parse_body }
        last = expect_end("'def'", keyword)
        AST::Def.new(name: name.lexeme, type_params: type_params, bounds: bounds, params: params,
                     return_type: return_type, body: body, span: join(keyword.span, last.span))
      end

      # `[T, U: Iface]`(ADR 0080・0085)。境界は型パラメータごとに1つ。`T: A + B` と `T: A, B` は初版では扱わない
      # (P008)。`T: A, B` の `B` は境界とも次の型パラメータとも読めるので、境界の後の境界なしの型パラメータも
      # 同じ診断にする(境界なしを先に書く)。名前と境界の並び(同じ長さ)を返す。
      def parse_bounded_type_params
        advance
        @paren_depth += 1
        names = []
        bounds = []
        loop do
          reject_unbounded_after_bound if bounds.last
          names << parse_type_param
          bounds << (accept?(:colon) ? parse_bound : nil)
          break unless accept?(:comma)
        end
        reject_second_bound if peek.type == :plus
        close_bracket("type parameters")
        [names, bounds]
      end

      def parse_bound
        token = peek
        bound = parse_type
        return bound if bound.is_a?(AST::TypeRef) && bound.args.empty?

        error("LUMA-P009", "a bound must be a plain interface name, not a type with arguments or a function type",
              token)
      end

      def reject_second_bound
        error("LUMA-P008", "a type parameter takes only one bound in this version ('T: A + B' is not supported)",
              peek)
      end

      def reject_unbounded_after_bound
        return if token_after_name == :colon

        error("LUMA-P008", "a type parameter without a bound cannot follow a bounded one (it could be read as a " \
                           "second bound 'T: A, B', which is not supported); write the unbounded ones first",
              peek)
      end

      # 型パラメータ名の次の(改行を除いた)トークンの種別。
      def token_after_name
        @tokens[(@pos + 1)..].find { |token| token.type != :newline }&.type
      end

      def parse_params
        @paren_depth += 1
        advance
        params = []
        unless peek.type == :rparen
          params << parse_param
          params << parse_param while accept?(:comma)
        end
        close = peek
        unless close.type == :rparen
          error("LUMA-P002", "expected ')' to close the parameters but found #{describe(close)}",
                close)
        end
        @paren_depth -= 1
        advance
        params
      end

      def parse_param
        name = expect(:identifier, "parameter name")
        expect(:colon, "':' and a parameter type")
        type = parse_type
        AST::Param.new(name: name.lexeme, type: type, span: join(name.span, type.span))
      end

      def parse_type
        return parse_function_type if peek.type == :lparen

        name = expect(:identifier, "type name")
        return AST::TypeRef.new(name: name.lexeme, span: name.span) unless @tokens[@pos].type == :lbracket

        parse_type_arguments(name)
      end

      # 関数型 `(Int, Bool) -> String`(ADR 0016 第3節、ADR 0021)。どこに置けるかは型検査が決める(T043)。
      def parse_function_type
        open = advance
        @paren_depth += 1
        params = []
        unless peek.type == :rparen
          params << parse_type
          params << parse_type while accept?(:comma)
        end
        close_paren("function type")
        expect(:arrow, "'->' and a return type after the parameter types")
        return_type = parse_type
        AST::FuncTypeRef.new(params: params, return_type: return_type, span: join(open.span, return_type.span))
      end

      # `Array[Int]`・`Result[Int, String]` の `[` から `]` まで。型の位置の `[ ]` は添字ではなく型の構文(ADR 0016)。
      def parse_type_arguments(name)
        advance
        @paren_depth += 1
        args = [parse_type]
        args << parse_type while accept?(:comma)
        close = close_bracket("type arguments")
        AST::TypeRef.new(name: name.lexeme, args: args, span: join(name.span, close.span))
      end
    end
  end
end

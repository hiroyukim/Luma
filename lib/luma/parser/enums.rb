# frozen_string_literal: true

module Luma
  class Parser
    # 列挙型の宣言 `enum Name ... end` と `case/in/else/end`(ADR 0016・0018)。
    module Enums
      include Cursor

      private

      # `enum Name` / コンストラクタの行 `Name` または `Name(Type, ...)` の並び / `end`。
      def parse_enum
        keyword = advance
        name = expect(:identifier, "enum name")
        params = @tokens[@pos].type == :lbracket ? parse_type_params : []
        require_separator("after the enum name")
        variants = in_body { parse_variants }
        last = expect_end("'enum'", keyword)
        AST::EnumDef.new(name: name.lexeme, params: params, variants: variants, span: join(keyword.span, last.span))
      end

      # `[T, U]`。型パラメータ名は大文字始まりの識別子(ADR 0016)。個数の上限は型検査が見る(T023)。
      def parse_type_params
        advance
        @paren_depth += 1
        params = [parse_type_param]
        params << parse_type_param while accept?(:comma)
        close_bracket("type parameters")
        params
      end

      def parse_type_param
        token = expect(:identifier, "a type parameter name")
        return token.lexeme if token.lexeme.match?(/\A[A-Z]/)

        error("LUMA-P005", "a type parameter name must start with an uppercase letter, got '#{token.lexeme}'", token)
      end

      def parse_variants
        variants = []
        skip_separators
        until %i[end eof].include?(peek.type)
          variants << parse_variant
          require_separator("after a constructor") unless peek.type == :end
          skip_separators
        end
        variants
      end

      def parse_variant
        name = expect(:identifier, "constructor name")
        return AST::VariantDecl.new(name: name.lexeme, types: [], span: name.span) unless @tokens[@pos].type == :lparen

        advance
        @paren_depth += 1
        types = [parse_type]
        types << parse_type while accept?(:comma)
        close = close_paren("constructor arguments")
        AST::VariantDecl.new(name: name.lexeme, types: types, span: join(name.span, close.span))
      end

      # `case` の後に対象の式、続いて `in` の腕を並べ、最後に任意で `else`、`end` で閉じる。
      def parse_case(keyword)
        subject = parse_expression
        require_separator("after the case subject")
        skip_separators
        arms = []
        arms << parse_in_arm while peek.type == :in
        arms << parse_else_arm if peek.type == :else
        last = expect_end("'case'", keyword)
        AST::Case.new(subject: subject, arms: arms, span: join(keyword.span, last.span))
      end

      def parse_in_arm
        keyword = advance
        pattern = parse_pattern
        require_separator("after the pattern")
        body = parse_body
        AST::CaseArm.new(pattern: pattern, body: body, span: join(keyword.span, body_end(body, pattern)))
      end

      def parse_else_arm
        keyword = advance
        body = parse_body
        AST::CaseArm.new(pattern: nil, body: body, span: join(keyword.span, body_end(body, keyword)))
      end

      # 空の本体のSpanは長さ0なので、見出し(パターンまたはキーワード)の終わりまでを腕の範囲にする。
      def body_end(body, head) = body.statements.empty? ? head.span : body.span

      # 構造はコンストラクタと、その直下の名前または `_` まで。入れ子とリテラルは初版に含めない(ADR 0016)。
      def parse_pattern
        head = peek
        if head.type == :identifier && head.lexeme == "_"
          error("LUMA-P005", "a pattern must start with a constructor name; use 'else' to match anything", head)
        end
        name = expect(:identifier, "constructor name after 'in'")
        return AST::Pattern.new(name: name.lexeme, bindings: [], span: name.span) unless @tokens[@pos].type == :lparen

        advance
        bindings = [parse_binding]
        bindings << parse_binding while accept?(:comma)
        close = expect(:rparen, "')' to close the pattern (nested and literal patterns are not supported)")
        AST::Pattern.new(name: name.lexeme, bindings: bindings, span: join(name.span, close.span))
      end

      def parse_binding
        name = expect(:identifier, "a name or '_' (nested and literal patterns are not supported)")
        AST::Binding.new(name: name.lexeme, span: name.span)
      end
    end
  end
end

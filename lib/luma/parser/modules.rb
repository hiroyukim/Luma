# frozen_string_literal: true

module Luma
  class Parser
    # モジュールの宣言 `module Name ... end` と修飾名の呼出し `Name::f(x)`(設計書3.6、ADR 0023)。
    module Modules
      include Cursor

      private

      # `module Name` / `def` の並び / `end`。中に置けるのは def だけ(入れ子のmodule・struct・enumは置けない)。
      def parse_module
        keyword = advance
        name = expect(:identifier, "module name")
        error("LUMA-P005", "module name must start with an uppercase letter but found #{describe(name)}", name) unless
          name.lexeme.match?(/\A[A-Z]/)
        require_separator("after the module name")
        defs = in_body { parse_module_defs }
        last = expect_end("'module'", keyword)
        AST::ModuleDef.new(name: name.lexeme, defs: defs, span: join(keyword.span, last.span))
      end

      def parse_module_defs
        defs = []
        skip_separators
        until %i[end eof].include?(peek.type)
          token = peek
          error("LUMA-P006", "only 'def' is allowed inside a module, found #{describe(token)}", token) unless
            token.type == :def
          defs << parse_def
          require_separator("after 'end'") unless peek.type == :end
          skip_separators
        end
        defs
      end

      # `require "path"`(ADR 0024)。パスは補間のない文字列リテラルだけ。読込みはParserでは行わない(Loaderの仕事)。
      def parse_require
        keyword = advance
        token = peek
        error("LUMA-P005", "expected a string literal path after 'require' but found #{describe(token)}", token) unless
          token.type == :string_begin
        path = parse_string
        error("LUMA-P005", "the path of 'require' must not use interpolation", path) unless path.is_a?(AST::Str)
        AST::Require.new(path: path.value, path_span: path.span, span: join(keyword.span, path.span))
      end

      # `Name::f(...)`。`::` の前後に空白は置けない(Spanが修飾名そのものを指すため)。呼出しの括弧は必須。
      def parse_qualified_call
        module_token = advance
        member = parse_member_after(module_token, advance)
        type_args = parse_type_application_if_any
        qualified = "#{module_token.lexeme}::#{member.lexeme}"
        error("LUMA-P005", "expected '(' after #{qualified}", peek) unless @tokens[@pos].type == :lparen
        name = Token.new(type: :identifier, lexeme: qualified, span: join(module_token.span, member.span))
        parse_call(name, type_args)
      end

      def parse_member_after(module_token, colons)
        member = @tokens[@pos]
        adjacent = colons.span.start_byte == module_token.span.end_byte &&
                   member.span.start_byte == colons.span.end_byte
        unless adjacent && member.type == :identifier
          error("LUMA-P005", "expected a function name right after '::' (no spaces) but found #{describe(member)}",
                member)
        end
        advance
      end
    end
  end
end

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
        name = parse_module_name
        require_separator("after the module name")
        defs = in_body { parse_module_defs }
        last = expect_end("'module'", keyword)
        AST::ModuleDef.new(name: name, defs: defs, span: join(keyword.span, last.span))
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

      # `Name` または `Std::IO` のような `::` 区切りの名前(ADR 0025 暫定判断: 入れ子にせず1つの名前として扱う)。
      # 各区間は大文字で始まり、`::` の前後に空白は置けない。
      def parse_module_name
        previous = expect(:identifier, "module name")
        segments = [parse_module_segment(previous)]
        while peek.type == :colon_colon
          colons = advance
          error("LUMA-P005", "no spaces are allowed around '::' in a module name", colons) unless
            colons.span.start_byte == previous.span.end_byte
          previous = adjacent_identifier(colons)
          segments << parse_module_segment(previous)
        end
        segments.join("::")
      end

      def parse_module_segment(token)
        error("LUMA-P005", "module name must start with an uppercase letter but found #{describe(token)}", token) unless
          token.lexeme.match?(/\A[A-Z]/)
        token.lexeme
      end

      def adjacent_identifier(colons)
        token = peek
        unless token.type == :identifier && token.span.start_byte == colons.span.end_byte
          error("LUMA-P005", "expected a module name right after '::' (no spaces) but found #{describe(token)}", token)
        end
        advance
      end

      # `Name::f(...)`、`Std::IO::f(...)`、`Std::IO.f(...)`(ADR 0023・0025)。`::` と `.` の前後に空白は置けない
      # (Spanが修飾名そのものを指すため)。呼出しの括弧は必須。名前は書かれたとおりの文字列で持つ(`Std::IO.f`)。
      def parse_qualified_call
        first = advance
        last = first
        qualified = first.lexeme
        while peek.type == :colon_colon
          last = parse_member_after(last, advance)
          qualified += "::#{last.lexeme}"
        end
        if peek.type == :dot
          last = parse_member_after(last, advance, "'.'")
          qualified = "#{qualified}.#{last.lexeme}"
        end
        type_args = parse_type_application_if_any
        error("LUMA-P005", "expected '(' after #{qualified}", peek) unless @tokens[@pos].type == :lparen
        name = Token.new(type: :identifier, lexeme: qualified, span: join(first.span, last.span))
        parse_call(name, type_args)
      end

      def parse_member_after(module_token, colons, separator = "'::'")
        member = @tokens[@pos]
        adjacent = colons.span.start_byte == module_token.span.end_byte &&
                   member.span.start_byte == colons.span.end_byte
        unless adjacent && member.type == :identifier
          error("LUMA-P005",
                "expected a function name right after #{separator} (no spaces) but found #{describe(member)}", member)
        end
        advance
      end
    end
  end
end

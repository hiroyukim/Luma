# frozen_string_literal: true

module Luma
  class Parser
    # 構造体の宣言 `struct Name ... end` と生成式 `Name.new(field: expr)`(ADR 0013)。
    module Structs
      include Cursor

      private

      # `struct Name` / フィールド行 `name: Type` の並び / `end`(ADR 0013)。
      def parse_struct
        keyword = advance
        name = expect(:identifier, "struct name")
        params = @tokens[@pos].type == :lbracket ? parse_type_params : []
        require_separator("after the struct name")
        fields = in_body { parse_fields }
        last = expect_end("'struct'", keyword)
        AST::StructDef.new(name: name.lexeme, params: params, fields: fields, span: join(keyword.span, last.span))
      end

      def parse_fields
        fields = []
        skip_separators
        until %i[end eof].include?(peek.type)
          fields << parse_field_decl
          require_separator("after a field") unless peek.type == :end
          skip_separators
        end
        fields
      end

      def parse_field_decl
        name = expect(:identifier, "field name")
        expect(:colon, "':' and a field type")
        type = parse_type
        AST::FieldDecl.new(name: name.lexeme, type: type, span: join(name.span, type.span))
      end

      # `Name.new(` の並び、またはジェネリックな構造体の `Name[Int, String].new(` の並び。`new` は予約語にせず、この並びの
      # ときだけ生成式とする(ADR 0013・0130)。`[` の形は、大文字始まりの名前だけを生成式とみなす(`xs[0].new(...)` は添字の
      # 後のメソッド呼出しのまま。型名は大文字始まりという既存の規則による)。
      def struct_new_ahead?
        index = @pos + 1
        index = type_arguments_end(index) if @tokens[@pos].lexeme.match?(/\A[A-Z]/) && @tokens[index].type == :lbracket
        return false unless index

        @tokens[index].type == :dot && @tokens[index + 1].type == :identifier &&
          @tokens[index + 1].lexeme == "new" && @tokens[index + 2].type == :lparen
      end

      # `[` の位置 start から、対応する `]` の次の位置を返す。同じ行の中に閉じが無ければnil。
      def type_arguments_end(start)
        depth = 0
        index = start
        loop do
          case @tokens[index].type
          when :lbracket then depth += 1
          when :rbracket then depth -= 1
          when :newline, :eof then return nil
          end
          index += 1
          return index if depth.zero?
        end
      end

      def parse_struct_new
        name = advance
        type_args = @tokens[@pos].type == :lbracket ? parse_type_application : []
        @pos += 2 # '.' と 'new'
        advance
        @paren_depth += 1
        inits = []
        unless peek.type == :rparen
          inits << parse_field_init
          inits << parse_field_init while accept?(:comma)
        end
        close = close_paren("constructor call")
        AST::StructNew.new(name: name.lexeme, type_args: type_args, inits: inits, span: join(name.span, close.span))
      end

      def parse_field_init
        name = expect(:identifier, "field name ('name: value')")
        expect(:colon, "':' after the field name")
        value = parse_expression
        AST::FieldInit.new(name: name.lexeme, value: value, span: join(name.span, value.span))
      end
    end
  end
end

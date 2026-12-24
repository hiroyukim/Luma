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
        require_separator("after the struct name")
        fields = in_body { parse_fields }
        last = expect_end("'struct'", keyword)
        AST::StructDef.new(name: name.lexeme, fields: fields, span: join(keyword.span, last.span))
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

      # `Name.new(` の並び。`new` は予約語にせず、この並びのときだけ生成式とする(ADR 0013)。
      def struct_new_ahead?
        @tokens[@pos + 1].type == :dot && @tokens[@pos + 2].type == :identifier &&
          @tokens[@pos + 2].lexeme == "new" && @tokens[@pos + 3].type == :lparen
      end

      def parse_struct_new
        name = advance
        @pos += 2 # '.' と 'new'
        advance
        @paren_depth += 1
        inits = []
        unless peek.type == :rparen
          inits << parse_field_init
          inits << parse_field_init while accept?(:comma)
        end
        close = close_paren("constructor call")
        AST::StructNew.new(name: name.lexeme, inits: inits, span: join(name.span, close.span))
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

# frozen_string_literal: true

module Luma
  class Parser
    # 呼出し `f(x)` と、型適用つきの呼出し `f[Int](x)`(ADR 0016 第1節・0022)。
    module TypeApplications
      include Cursor

      private

      # 識別子(name)の直後の `(` から `)` までと、あればブロック。
      def parse_call(name, type_args)
        advance
        @paren_depth += 1
        args = []
        unless peek.type == :rparen
          args << parse_expression
          args << parse_expression while accept?(:comma)
        end
        close = close_paren("call")
        block = parse_trailing_block
        AST::Call.new(name: name.lexeme, type_args: type_args, arguments: args, block: block,
                      span: join(name.span, (block || close).span))
      end

      def parse_type_application_if_any = type_application_ahead? ? parse_type_application : []

      # 識別子の直後が `[` ... `]` と、同じ行の `(` の並びなら型適用つきの呼出し `f[Int](x)`(ADR 0016 第1節・0022)。
      # `[` と対応する `]` を、改行・EOFをまたがずに数えて、その直後が `(` かを見る。`a[i](...)` のように
      # 添字の後に `(` が続く形は、関数値を持たないので他の意味を持たず、型適用として読んで差し支えない。
      def type_application_ahead?
        return false unless @tokens[@pos].type == :lbracket

        depth = 0
        index = @pos
        loop do
          case @tokens[index].type
          when :lbracket then depth += 1
          when :rbracket then depth -= 1
          when :newline, :eof then return false
          end
          index += 1
          return @tokens[index].type == :lparen if depth.zero?
        end
      end

      # `[Int, Array[String]]`。型の位置と同じ構文(parse_type)で読む。
      def parse_type_application
        advance
        @paren_depth += 1
        args = [parse_type]
        args << parse_type while accept?(:comma)
        close_bracket("type arguments")
        args
      end
    end
  end
end

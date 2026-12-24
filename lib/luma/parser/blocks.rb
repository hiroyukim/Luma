# frozen_string_literal: true

module Luma
  class Parser
    # 呼出しの末尾に結びつく `do |a, b| ... end`(設計書3.6、ADR 0021)。ブロックは直前の呼出しに結びつくので、
    # `f(g()) do ... end` は f へ渡す。`do` は呼出しの閉じ括弧と同じ行にあるときだけ結びつく(改行では結びつかない)。
    module Blocks
      include Cursor

      private

      # 呼出しの直後に `do` があれば、そのブロックを読む。無ければnil。
      def parse_trailing_block
        return nil unless @tokens[@pos].type == :do

        keyword = advance
        params = parse_block_params
        in_body do
          body = parse_body
          last = expect_end("'do'", keyword)
          AST::DoBlock.new(params: params, body: body, span: join(keyword.span, last.span))
        end
      end

      # `|x, y|`。無ければ引数なし。型は書かない(受ける関数の関数型から決まる)。
      def parse_block_params
        return [] unless peek.type == :pipe

        advance
        params = [parse_block_param]
        params << parse_block_param while accept?(:comma)
        expect(:pipe, "'|' to close the block parameters")
        params
      end

      def parse_block_param
        name = expect(:identifier, "block parameter name")
        AST::BlockParam.new(name: name.lexeme, span: name.span)
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  module AST
    # `defer do ... end`(設計書3.4、ADR 0020)。bodyは関数の終了時に逆順で実行されるBlock(Unit・return/try禁止)。
    # 一般の `do` ブロックではなく、deferだけに付く構文。
    Defer = Struct.new(:body, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Defer(#{body})"
    end
  end
end

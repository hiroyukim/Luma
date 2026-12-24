# frozen_string_literal: true

module Luma
  # 字句。lexemeは元のUTF-8テキスト、spanはバイト半開区間。
  Token = Struct.new(:type, :lexeme, :span, keyword_init: true) do
    def initialize(**)
      super
      freeze
    end

    def to_h
      { type: type.to_s, lexeme: lexeme, span: span.to_h }
    end
  end
end

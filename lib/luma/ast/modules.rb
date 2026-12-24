# frozen_string_literal: true

module Luma
  module AST
    # モジュール `module Name ... end`(ADR 0023)。defsはDefの宣言順の列。名前空間は1段で、入れ子にしない。
    ModuleDef = Struct.new(:name, :defs, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Module(#{name}, [#{defs.join(', ')}])"
    end

    # `require "path"`(ADR 0024)。pathは文字列リテラルの値。Loaderが読み込んで取り除くので、型検査以降は見ない。
    Require = Struct.new(:path, :path_span, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Require(#{path.inspect})"
    end
  end
end

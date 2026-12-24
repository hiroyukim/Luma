# frozen_string_literal: true

module Luma
  module AST
    # ブロック引数 `|x|` の名前。型は持たず、受ける関数の関数型から決まる(ADR 0021)。
    BlockParam = Struct.new(:name, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "BlockParam(#{name})"
    end

    # `do |a, b| ... end`(設計書3.6、ADR 0021)。呼出し(Call・MethodCall)の末尾に結びつく。bodyはBlock、
    # 末尾の式がブロックの値。波括弧ブロックは導入しない。
    DoBlock = Struct.new(:params, :body, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "DoBlock([#{params.join(', ')}], #{body})"
    end

    # ブロック引数(関数型のローカル)の呼出し `block(x)`。構文木にはなく、型検査が型付きの木に置く内部のノード。
    # 同名の関数やローカルとの区別をコード生成に伝えるために使う(ADR 0021)。
    BlockInvoke = Struct.new(:name, :arguments, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "BlockInvoke(#{[name, *arguments].join(', ')})"
    end

    # 関数型 `(Int, Bool) -> String`(ADR 0016 第3節、ADR 0021)。関数の末尾の仮引数の位置だけで使える(第2級)。
    # 他の位置に書くことは構文上は読めるが、型検査がLUMA-T043で拒否する。
    FuncTypeRef = Struct.new(:params, :return_type, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      # 型名を持つ型注釈(TypeRef)と同じ読み方ができるように、表示用の名前を返す。
      def name = to_s

      def args = []

      def to_s = "(#{params.join(', ')}) -> #{return_type}"
    end
  end
end

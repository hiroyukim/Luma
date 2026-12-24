# frozen_string_literal: true

module Luma
  # 列挙型の実行時の値(ADR 0018)。型名・コンストラクタ名・引数の値を持つ不変の値。
  # type_nameはジェネリックな型の雛形名(`Option`。型引数は静的な情報で実行時の値には持たない。ADR 0019)。
  # 参照評価器の値であり、VMではヒープ上の :enum オブジェクトを実行結果へ戻すときにも同じクラスにする。
  EnumValue = Struct.new(:type_name, :variant, :fields) do
    def initialize(type_name, variant, fields)
      super(type_name.dup.freeze, variant.dup.freeze, fields.dup.freeze)
      freeze
    end

    # traceの値スタック表示用。例: Rect(2, 3)、引数なしは Empty
    def to_s = fields.empty? ? variant : "#{variant}(#{fields.map { |f| field_text(f) }.join(', ')})"

    private

    def field_text(field) = field.is_a?(String) || field.is_a?(Array) ? Builtins.show(field) : field.to_s
  end
end

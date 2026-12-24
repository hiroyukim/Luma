# frozen_string_literal: true

module Luma
  # 構造体の実行時の値(ADR 0013)。公称型の名前とフィールド値を宣言順に持つ不変の値。
  # フィールドの更新手段は無く、共有しても観察できない。自作ヒープへの載せ替えは別Issue(GC)。
  StructValue = Struct.new(:type_name, :fields) do
    def initialize(type_name, fields)
      super(type_name.dup.freeze, fields.dup.freeze)
      freeze
    end

    # traceの値スタック表示用。例: User("Ada", 30)
    def to_s = "#{type_name}(#{fields.map { |f| field_text(f) }.join(', ')})"

    private

    def field_text(field) = field.is_a?(String) || field.is_a?(Array) ? Builtins.show(field) : field.to_s
  end
end

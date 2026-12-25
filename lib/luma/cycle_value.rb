# frozen_string_literal: true

module Luma
  # materializeが循環の戻り辺を見つけたときに、その位置へ置く目印(ADR 0055)。
  # 実行時の対象言語の値ではなく、観察(trace・履歴・最終値の取り出し)専用。
  CycleValue = Struct.new(:marker) do
    def initialize = super(nil).freeze

    def to_s = "<cycle>"
  end
end

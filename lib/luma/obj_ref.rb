# frozen_string_literal: true

module Luma
  # ヒープオブジェクトへの参照(ADR 0014)。即値(Integer/true/false/UNIT)とは別のクラスで、
  # RubyのIntegerとオブジェクトIDを混同しない。idは再利用しない。
  ObjRef = Struct.new(:id) do
    def initialize(id)
      super
      freeze
    end

    def to_s = "ref##{id}"
  end
end

# frozen_string_literal: true

module Luma
  # ソース上のUTF-8バイト位置の半開区間 [start_byte, end_byte)。
  # 行・列は表示用でありここには持たせない(SourceFile#locationで求める)。
  Span = Struct.new(:source_id, :start_byte, :end_byte, keyword_init: true) do
    def initialize(**)
      super
      freeze
    end

    def length
      end_byte - start_byte
    end

    def to_h
      { source_id: source_id, start_byte: start_byte, end_byte: end_byte }
    end
  end
end

# frozen_string_literal: true

module Luma
  class Heap
    # 統計(設計書7節)。Ruby自身のGC時間とは別に、自作GCの停止時間だけを測る。
    class Stats
      # 1回の回収。before/afterはオブジェクト数、bytes_*は論理バイト数、pause_nsは停止時間(ナノ秒)。
      Cycle = Struct.new(:before, :after, :scanned, :reclaimed, :bytes_before, :bytes_after, :pause_ns,
                         keyword_init: true) do
        def to_s
          "before=#{before} after=#{after} scanned=#{scanned} reclaimed=#{reclaimed} " \
            "bytes=#{bytes_before}->#{bytes_after} pause_ns=#{pause_ns}"
        end
      end

      attr_accessor :allocations
      attr_reader :cycles

      def initialize
        @allocations = 0
        @cycles = []
      end

      def record(cycle)
        @cycles << cycle
        cycle
      end

      def collections = @cycles.length
      def scanned = @cycles.sum(&:scanned)
      def reclaimed = @cycles.sum(&:reclaimed)
      def pause_ns = @cycles.sum(&:pause_ns)

      def to_s
        "allocations=#{allocations} collections=#{collections} scanned=#{scanned} reclaimed=#{reclaimed} " \
          "pause_ns=#{pause_ns}"
      end
    end
  end
end

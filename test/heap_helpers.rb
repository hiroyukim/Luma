# frozen_string_literal: true

require "test_helper"

# ヒープのテストで共有する模型(Issue #15)。
module HeapHelpers
  # ルート供給元の模型。VMの値スタック・ローカル・グローバルに相当する。
  class Roots
    attr_accessor :stack, :locals, :globals

    def initialize
      @stack = []
      @locals = []
      @globals = []
    end

    def each_gc_root(&block)
      [@stack, @locals, @globals].each { |group| group.each(&block) }
    end
  end

  # 進むたびに1msずつ増える偽の単調時計(停止時間の検査を偶然の時間に依存させない)。
  class FakeClock
    def initialize = @now = 0
    def monotonic_ns = @now += 1_000_000
  end

  def setup
    @heap = Luma::Heap.new(clock: FakeClock.new)
    @roots = Roots.new
    @heap.add_root_source(@roots)
  end
end

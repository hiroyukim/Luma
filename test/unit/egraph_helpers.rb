# frozen_string_literal: true

require "luma/host/clock"
require "luma/mir/egraph"

# e-graphテスト共通の補助。偽の単調時計は、呼ばれるたびに step ナノ秒進む(実時間に依存しない)。
module EGraphHelpers
  EG = Luma::MIR::EGraph

  class FakeClock
    attr_writer :step

    def initialize(step = 0)
      @now = 0
      @step = step
    end

    def monotonic_ns = (@now += @step)
  end

  def graph(limits = EG::Limits.new, clock = FakeClock.new) = EG::Graph.new(limits: limits, clock: clock)
end

# frozen_string_literal: true

# Issue #104: VM に被せる計測。1命令ごとの数え上げと、段階の入口の関数の呼出しでの記録(lib/ は変えない)。
# 命令数・確保回数・回収回数・生存オブジェクト数は決定的。RSS・時間は参考値。
module C1Scale
  module Probe
    STAGES = {
      "Luma::Loader::load" => :load, "Luma::Subset::check" => :subset, "Luma::Resolver::resolve" => :resolve,
      "Luma::TypeChecker::check_program" => :typecheck, "Luma::TypeChecker::check_entry" => :check_entry,
      "Luma::Compiler::compile" => :codegen, "Luma::Verify::verify" => :verify, "Luma::Lbc::dump_with" => :serialize
    }.freeze

    attr_reader :instructions, :marks, :by_module, :by_function, :peak_stack, :peak_frames

    def probe_start(by_module:, by_function: false)
      @instructions = 0
      @marks = []
      @by_module = Hash.new(0)
      @by_function = Hash.new(0)
      @by_module_on = by_module
      @by_function_on = by_function
      @peak_stack = 0
      @peak_frames = 0
    end

    def step(program, index)
      @instructions += 1
      count_owner if @by_module_on
      @peak_stack = [@peak_stack, @stack.length].max
      @peak_frames = [@peak_frames, @frames.length].max
      super
    end

    def call(program, ins, index)
      stage = STAGES[program.functions[ins.operand[0]].name]
      @marks << [stage, snapshot] if stage
      super
    end

    # 段階ごとの RSS の最大値: 入口で /proc/self/clear_refs へ "5" を書いて VmHWM を現在値に戻し、次の入口で読む(Linux 4.0 以降)。
    def snapshot
      hwm = Probe.hwm_kb
      Probe.reset_hwm
      { hwm_kb: hwm, instructions: @instructions, allocations: @heap.stats.allocations,
        collections: @heap.stats.collections, live_objects: @heap.size,
        time: Process.clock_gettime(Process::CLOCK_MONOTONIC), rss_kb: Probe.rss_kb }
    end

    def self.rss_kb = File.read("/proc/self/status")[/VmRSS:\s+(\d+)/, 1].to_i

    def self.hwm_kb = File.read("/proc/self/status")[/VmHWM:\s+(\d+)/, 1].to_i

    def self.reset_hwm
      File.write("/proc/self/clear_refs", "5")
    rescue SystemCallError
      nil
    end

    private

    # 実行中の関数(自分自身の命令)ごとに数える。モジュール単位と、段階×関数単位。
    def count_owner
      name = @frames.last.function&.name
      @by_module[name ? name.split("::")[0, 2].join("::") : "(entry)"] += 1
      @by_function[[@marks.last&.first || :start, name || "(entry)"]] += 1 if @by_function_on
    end
  end
end

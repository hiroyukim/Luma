# frozen_string_literal: true

require "etc"

module EGraphCompare
  # 数値の列の要約。medianは偶数個なら中央の2つの平均。stddevは母標準偏差(ばらつきの目安)。
  Summary = Data.define(:median, :min, :max, :stddev) do
    def self.of(values)
      raise ArgumentError, "values must not be empty" if values.empty?

      sorted = values.sort
      new(median: median_of(sorted), min: sorted.first, max: sorted.last, stddev: stddev_of(values))
    end

    def self.median_of(sorted)
      mid = sorted.size / 2
      sorted.size.odd? ? sorted[mid] : (sorted[mid - 1] + sorted[mid]) / 2.0
    end

    def self.stddev_of(values)
      mean = values.sum.fdiv(values.size)
      Math.sqrt(values.sum { |v| (v - mean)**2 } / values.size)
    end
  end

  # 最適化に要する時間(ナノ秒)。base = 基準最適化、egraph = 基準+e-graph(基準を含む)。同じSSAに対し、1回ごとに
  # base → egraph の順で測る。ウォームアップは同じ手順で測って捨てる。コンパイル(SSA構築まで)は含めない。
  Timing = Data.define(:runs, :warmup, :base_ns, :egraph_ns, :ruby_version, :ruby_description, :platform,
                       :processors) do
    def self.measure(text, runs:, warmup:, clock: Luma::Host::Clock.new, limits: EG::Pass::DEFAULT_LIMITS)
      check_counts(runs, warmup)
      ssa = EGraphCompare.ssa_of(text)
      base = -> { M::Optimizer.new.optimize(ssa) }
      egraph = -> { M::Optimizer.new(egraph: EG::Pass.new(limits: limits)).optimize(ssa) }
      samples = Array.new(warmup + runs) { [elapsed(clock, &base), elapsed(clock, &egraph)] }.drop(warmup)
      new(runs: runs, warmup: warmup, base_ns: samples.map(&:first), egraph_ns: samples.map(&:last),
          ruby_version: RUBY_VERSION, ruby_description: RUBY_DESCRIPTION, platform: RUBY_PLATFORM,
          processors: Etc.nprocessors)
    end

    def self.check_counts(runs, warmup)
      raise ArgumentError, "runs must be positive" unless runs.is_a?(Integer) && runs.positive?
      raise ArgumentError, "warmup must not be negative" unless warmup.is_a?(Integer) && !warmup.negative?
    end

    def self.elapsed(clock)
      started = clock.monotonic_ns
      yield
      clock.monotonic_ns - started
    end

    def base_summary = Summary.of(base_ns)

    def egraph_summary = Summary.of(egraph_ns)
  end

  module_function

  def format_timing(timing)
    rows = { "base" => timing.base_summary, "base+egraph" => timing.egraph_summary }.map do |name, s|
      [name, "#{s.median} ns", "#{s.min} ns", "#{s.max} ns", "#{s.stddev.round(1)} ns"]
    end
    ["実行時間(最適化に要する時間。生成されたコードの実行時間ではない):",
     "  Ruby #{timing.ruby_version} (#{timing.ruby_description}), #{timing.platform}, processors: #{timing.processors}",
     "  seed: なし(入力は固定のソース。乱数を使わない), runs: #{timing.runs}, warmup: #{timing.warmup}",
     table(%w[config median min max stddev], rows).gsub(/^/, "  ")].join("\n")
  end
end

# frozen_string_literal: true

require "json"
require "open3"
require "tmpdir"

# 性能比較用の開発道具。言語本体(bin/・lib/)は読み込まず、別プロセスで実行して壁時計時間を測る。
# 目的は「大幅な性能低下がないこと」の確認(ADR自動承認の条件)であり、絶対値の評価ではない。
module LumaBench
  DEFAULT_RUNS = 3
  DEFAULT_THRESHOLD = 1.5 # 直前の1.5倍を超えたら大幅な低下とみなす
  TEST_COMMAND = %w[bundle exec ruby -Ilib:test test/run.rb].freeze

  # 各回の秒数から、ノイズに強い最小値を代表値にする。
  def self.min_seconds(samples)
    raise ArgumentError, "samples must not be empty" if samples.empty?

    samples.min
  end

  # 測定1回分の経過秒数。コマンドの終了コードも返す(失敗した測定を黙って採用しない)。
  def self.time_command(command, dir:)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    _out, _err, status = Open3.capture3(*command, chdir: dir)
    [Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, status.exitstatus]
  end

  # dir配下のexamples/*.lmを `luma run` で順に実行した合計秒数を、runs回測る。
  def self.measure_examples(dir:, runs:)
    files = Dir[File.join(dir, "examples", "*.lm")]
    samples = Array.new(runs) do
      files.sum { |f| time_command(["ruby", "--disable-gems", "-Ilib", "bin/luma", "run", f], dir: dir).first }
    end
    { "seconds" => min_seconds(samples), "files" => files.map { |f| File.basename(f) }, "runs" => runs }
  end

  # dir配下のテストスイート全体の秒数を、runs回測る。テストが失敗した測定は採用しない。
  def self.measure_tests(dir:, runs:)
    samples = Array.new(runs) do
      seconds, code = time_command(TEST_COMMAND, dir: dir)
      raise "test suite failed (exit #{code}) in #{dir}" unless code.zero?

      seconds
    end
    { "seconds" => min_seconds(samples), "runs" => runs }
  end

  def self.measure(dir:, runs: DEFAULT_RUNS, skip_tests: false)
    result = { "examples" => measure_examples(dir: dir, runs: runs) }
    result["tests"] = measure_tests(dir: dir, runs: runs) unless skip_tests
    result
  end

  # baselineに対するcurrentの比。baselineが測定されていない項目は比較しない。
  # 戻り値は [項目, 比, 大幅な低下か] の配列。
  def self.compare(baseline, current, threshold: DEFAULT_THRESHOLD)
    %w[tests examples].filter_map do |key|
      next unless baseline.key?(key) && current.key?(key)

      ratio = current[key]["seconds"] / baseline[key]["seconds"]
      [key, ratio, ratio > threshold]
    end
  end

  # 基準のgit ref(例: 直前のmain)を一時worktreeに展開して測り、終わったら削除する。
  def self.measure_ref(repo:, ref:, runs:, skip_tests:)
    Dir.mktmpdir("luma-bench-") do |tmp|
      dir = File.join(tmp, "base")
      _out, err, status = Open3.capture3("git", "worktree", "add", "--detach", dir, ref, chdir: repo)
      raise "git worktree add failed: #{err}" unless status.success?

      begin
        measure(dir: dir, runs: runs, skip_tests: skip_tests)
      ensure
        Open3.capture3("git", "worktree", "remove", "--force", dir, chdir: repo)
      end
    end
  end

  def self.report(baseline, current, comparisons, threshold)
    lines = comparisons.map do |key, ratio, regressed|
      format("%-8s base=%.3fs current=%.3fs ratio=%.2f %s",
             key, baseline[key]["seconds"], current[key]["seconds"], ratio, regressed ? "REGRESSION" : "ok")
    end
    "#{lines.join("\n")}\nthreshold=#{threshold}"
  end
end

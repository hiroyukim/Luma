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
    out, err, status = Open3.capture3(*command, chdir: dir)
    [Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, status.exitstatus, "#{out}\n#{err}"]
  end

  # filesを `luma run` で実行し、ファイルごとの最小秒数を、runs回測って求める。
  # ファイルごとに持つのは、examplesが増減しても共通のファイルだけで比べるため(compare参照)。
  # 解釈系は dir のものを使い、ファイルは絶対パスで渡す(基準refにも同じ入力を与えるため)。
  def self.measure_files(dir:, files:, runs:)
    per_file = files.to_h do |f|
      samples = Array.new(runs) do
        time_command(["ruby", "--disable-gems", "-Ilib", "bin/luma", "run", f], dir: dir).first
      end
      [File.basename(f), min_seconds(samples)]
    end
    { "seconds" => per_file.values.sum, "per_file" => per_file, "runs" => runs }
  end

  # テスト出力("N runs, ...")から実行件数を取り出す。
  def self.parse_test_count(output)
    output[/(\d+) runs,/, 1]&.to_i
  end

  # dir配下のテストスイート全体の秒数を、runs回測る。テストが失敗した測定は採用しない。
  # 件数が違うスイート同士を比べても公平になるよう、1件あたりの秒数も求める。
  def self.measure_tests(dir:, runs:)
    count = nil
    samples = Array.new(runs) do
      seconds, code, output = time_command(TEST_COMMAND, dir: dir)
      raise "test suite failed (exit #{code}) in #{dir}" unless code.zero?

      count = parse_test_count(output)
      seconds
    end
    seconds = min_seconds(samples)
    result = { "seconds" => seconds, "runs" => runs }
    result.merge!("test_count" => count, "seconds_per_test" => seconds / count) if count&.positive?
    result
  end

  # workload_dir: 固定ワークロード(bench/workloads)の置き場。基準refでも、現在の同じファイルを使う。
  def self.measure(dir:, workload_dir:, runs: DEFAULT_RUNS, skip_tests: false)
    result = {
      "workloads" => measure_files(dir: dir, files: Dir[File.join(workload_dir, "*.lm")], runs: runs),
      "examples" => measure_files(dir: dir, files: Dir[File.join(dir, "examples", "*.lm")], runs: runs)
    }
    result["tests"] = measure_tests(dir: dir, runs: runs) unless skip_tests
    result
  end

  # gate: falseの項目は参考値で、終了コードに影響しない(テストの所要時間は、重いテストの追加で増えるため)。
  Row = Struct.new(:key, :ratio, :regressed, :base, :current, :gate)

  # テストは1件あたりの秒数、workloads・examplesは両方に存在するファイルの合計秒数で比べる。
  # (機能の追加でテスト件数やexamplesが増えても、それだけでは低下と判定しないため)
  # どちらかに測定値が無い項目は比較しない。
  def self.comparable_values(key, baseline, current)
    base = baseline[key]
    cur = current[key]
    return unless base && cur

    (key == "tests" ? per_test_values(base, cur) : common_file_values(base, cur)) ||
      [base["seconds"], cur["seconds"]]
  end

  def self.per_test_values(base, cur)
    return unless base["seconds_per_test"] && cur["seconds_per_test"]

    [base["seconds_per_test"], cur["seconds_per_test"]]
  end

  def self.common_file_values(base, cur)
    common = (base["per_file"]&.keys || []) & (cur["per_file"]&.keys || [])
    return if common.empty?

    [common.sum { |f| base["per_file"][f] }, common.sum { |f| cur["per_file"][f] }]
  end

  def self.compare(baseline, current, threshold: DEFAULT_THRESHOLD, gate_tests: false)
    %w[workloads examples tests].filter_map do |key|
      base, cur = comparable_values(key, baseline, current)
      next unless base

      ratio = cur / base
      Row.new(key, ratio, ratio > threshold, base, cur, key != "tests" || gate_tests)
    end
  end

  # 基準のgit ref(例: 直前のmain)を一時worktreeに展開して測り、終わったら削除する。
  def self.measure_ref(repo:, ref:, runs:, skip_tests:, workload_dir:)
    Dir.mktmpdir("luma-bench-") do |tmp|
      dir = File.join(tmp, "base")
      _out, err, status = Open3.capture3("git", "worktree", "add", "--detach", dir, ref, chdir: repo)
      raise "git worktree add failed: #{err}" unless status.success?

      begin
        measure(dir: dir, workload_dir: workload_dir, runs: runs, skip_tests: skip_tests)
      ensure
        Open3.capture3("git", "worktree", "remove", "--force", dir, chdir: repo)
      end
    end
  end

  def self.mark(row)
    return row.regressed ? "REGRESSION" : "ok" if row.gate

    row.regressed ? "slower(参考)" : "ok(参考)"
  end

  def self.report(comparisons, threshold)
    lines = comparisons.map do |r|
      unit = r.key == "tests" ? "s/test" : "s"
      format("%-8s base=%.4f%s current=%.4f%s ratio=%.2f %s",
             r.key, r.base, unit, r.current, unit, r.ratio, mark(r))
    end
    "#{lines.join("\n")}\nthreshold=#{threshold}"
  end
end

# frozen_string_literal: true

# 使い方:
#   ruby bench/run.rb                          現在のツリーを測定してJSONを出力する
#   ruby bench/run.rb --baseline-ref HEAD~1    指定refを基準に測り、現在のツリーと比べる
#   ruby bench/run.rb --baseline FILE          保存済みのJSONと比べる
# bench/workloads の固定ワークロードとexamplesの低下(しきい値超え)があれば終了コード1。
# テストの所要時間は参考値(--gate-tests で判定に含める)。テスト測定には `bundle exec` が使える環境が必要。
require "optparse"
require_relative "luma_bench"

options = { runs: LumaBench::DEFAULT_RUNS, threshold: LumaBench::DEFAULT_THRESHOLD, skip_tests: false }
OptionParser.new do |o|
  o.on("--runs N", Integer) { |v| options[:runs] = v }
  o.on("--threshold X", Float) { |v| options[:threshold] = v }
  o.on("--skip-tests") { options[:skip_tests] = true }
  o.on("--gate-tests") { options[:gate_tests] = true } # テストの所要時間も、判定に含める
  o.on("--baseline FILE") { |v| options[:baseline] = v }
  o.on("--baseline-ref REF") { |v| options[:baseline_ref] = v }
  o.on("--out FILE") { |v| options[:out] = v }
end.parse!

repo = File.expand_path("..", __dir__)
workload_dir = File.join(repo, "bench", "workloads")
current = LumaBench.measure(dir: repo, workload_dir: workload_dir, runs: options[:runs],
                            skip_tests: options[:skip_tests])
File.write(options[:out], JSON.pretty_generate(current)) if options[:out]

baseline =
  if options[:baseline_ref]
    LumaBench.measure_ref(repo: repo, ref: options[:baseline_ref], runs: options[:runs],
                          skip_tests: options[:skip_tests], workload_dir: workload_dir)
  elsif options[:baseline]
    JSON.parse(File.read(options[:baseline]))
  end

if baseline
  comparisons = LumaBench.compare(baseline, current, threshold: options[:threshold],
                                                     gate_tests: options[:gate_tests])
  puts LumaBench.report(comparisons, options[:threshold])
  exit(1) if comparisons.any? { |r| r.gate && r.regressed }
else
  puts JSON.pretty_generate(current)
end

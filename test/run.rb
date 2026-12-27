# frozen_string_literal: true

# Minitestの起動とtest/**/*_test.rbの読込み。0件・読込失敗・失敗・例外は非0終了。
#
# 既定は、テストファイルを機体のコア数ぶんの別Rubyプロセスへ分けて走らせる(Issue #84、ADR 0090。test/shard_runner.rb)。
# 環境変数 LUMA_TEST_JOBS=1 なら、従来どおり1プロセスで全件を走らせる。実行するテストの集合・合否の基準は同じ。
# LUMA_TEST_FILES(改行区切り)は、分けた子プロセスへ親が渡すファイル一覧。
require "minitest"
require "tmpdir"
require "fileutils"
require_relative "test_helper"
require_relative "shard_runner"

root = File.expand_path("..", __dir__)
only = ENV.fetch("LUMA_TEST_FILES", nil)&.split("\n")

if only.nil? && ShardRunner.jobs > 1
  jobs = ShardRunner.jobs
  includes = %w[lib test].map { |d| "-I#{File.join(root, d)}" }
  command = [RbConfig.ruby, *includes, File.join(root, "test/run.rb"), *ARGV]
  # 子が同時に走るので、差分テストの子プロセス数の上限は、子をまたいだスロット(LUMA_SLOT_DIR。DiffHarness::FileSlots)で全体に1つ。
  slot_dir = Dir.mktmpdir("luma-slots")
  at_exit { FileUtils.remove_entry(slot_dir) if File.directory?(slot_dir) }
  env = { "LUMA_SLOT_DIR" => slot_dir }
  env["LUMA_DIFF_JOBS"] = jobs.to_s unless ENV.key?("LUMA_DIFF_JOBS")
  outcomes = ShardRunner.run(ShardRunner.test_files(root), jobs: jobs, command: command, env: env, chdir: Dir.pwd)
  print ShardRunner.report(outcomes, verbose: ARGV.intersect?(%w[-v --verbose]))
  warn "no tests were run" if ShardRunner.aggregate(outcomes).counts[:runs].zero?
  exit(ShardRunner.aggregate(outcomes).passed ? 0 : 1)
end

load_failures = []
(only || ShardRunner.test_files(root)).each do |file|
  require file
rescue Exception => e # rubocop:disable Lint/RescueException -- 構文エラー等も失敗として数える
  load_failures << "#{file}: #{e.class}: #{e.message}"
end

Minitest.seed = 42 # 実行順序を固定する
passed = Minitest.run(ARGV)
reporter_count = Minitest::Runnable.runnables.sum { |k| k.runnable_methods.size }

load_failures.each { |m| warn "LOAD FAILURE #{m}" }
# 分けた子は0件でもよい(全体の0件は親が失敗にする)。
warn "no tests were run" if reporter_count.zero? && only.nil?
exit(1) if !passed || load_failures.any? || (reporter_count.zero? && only.nil?)
0

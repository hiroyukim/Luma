# frozen_string_literal: true

# Minitestの起動とtest/**/*_test.rbの読込み。0件・読込失敗・失敗・例外は非0終了。
require "minitest"
require_relative "test_helper"

load_failures = []
Dir[File.join(__dir__, "**/*_test.rb")].each do |file|
  require file
rescue Exception => e # rubocop:disable Lint/RescueException -- 構文エラー等も失敗として数える
  load_failures << "#{file}: #{e.class}: #{e.message}"
end

Minitest.seed = 42 # 実行順序を固定する
passed = Minitest.run(ARGV)
reporter_count = Minitest::Runnable.runnables.sum { |k| k.runnable_methods.size }

load_failures.each { |m| warn "LOAD FAILURE #{m}" }
warn "no tests were run" if reporter_count.zero?
exit(1) if !passed || load_failures.any? || reporter_count.zero?

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #15: CLIの --gc-stress と --gc-stats(別プロセス、--disable-gems)。根拠: compiler_blueprint 7節、ADR 0014。
class GCCLIM5Test < Minitest::Test
  include LumaTestHelper

  PROGRAM = <<~LUMA
    struct P
      x: Int
    end
    def main: Int
      p = P.new(x: 0)
      i = 0
      while i < 5
        p = P.new(x: p.x + i)
        i = i + 1
      end
      p.x + bytesize("ab\#{p.x}")
    end
  LUMA

  def run_text(*args)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "prog.lm")
      File.write(path, PROGRAM)
      return run_luma("run", *args, path)
    end
  end

  def test_gc_stress_gives_same_output_and_exit_code
    assert_equal ["14\n", "", 0], run_text
    assert_equal ["14\n", "", 0], run_text("--gc-stress")
  end

  # 統計はstderr(通常出力と混ぜない)。
  def test_gc_stats_goes_to_stderr
    out, err, code = run_text("--gc-stress", "--gc-stats")
    assert_equal ["14\n", 0], [out, code]
    %w[allocations collections before after scanned reclaimed bytes pause].each { |key| assert_includes err, key }
    assert_includes err, "gc:"
  end

  def test_gc_stats_without_stress
    out, err, code = run_text("--gc-stats")
    assert_equal ["14\n", 0], [out, code]
    assert_includes err, "allocations="
  end

  def test_example_runs_under_stress
    out, err, code = run_luma("run", "--gc-stress", File.join(ROOT, "examples/structs.lm"))
    assert_equal ["36\n", "", 0], [out, err, code]
  end
end

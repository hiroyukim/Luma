# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "sh0_base_helpers"
require "tmpdir"
require "fileutils"
require "json"

# Issue #60(SH0: 決定的な .lbc 出力と、exec がコンパイラ部品を読み込まない検査)。CLIは別Rubyプロセスで検査する。
# 根拠: docs/spec/self_hosting.md 2節(C1/C2の実行時にRuby製コンパイラ部品を呼ばない)、3節(決定的な出力)、
# 7節 SH0、8節(--disable-gems)、ADR 0068。
class SH0LayoutTest < Minitest::Test
  include LumaTestHelper
  include SH0BaseHelpers

  # 3節2・3: 複数ファイル。配置が違っても同じバイト列。関数表の順序はLoaderの展開順(ADR 0024)。
  def test_multi_file_project_same_bytes_and_loader_order
    Dir.mktmpdir do |one|
      Dir.mktmpdir do |two|
        FileUtils.mkdir_p(File.join(two, "x/y"))
        write_project(one)
        write_project(File.join(two, "x/y"))
        a = build_bytes(one, File.join(one, "app.lm"))
        b = build_bytes(two, "app.lm", chdir: File.join(two, "x/y"))
        assert_equal a, b
        [one, two].each { |dir| refute_includes a, dir }
        names = JSON.parse(a)["functions"].map { |fn| fn["name"] }
        assert_equal %w[first fa second fb main], names
      end
    end
  end

  # 3節5: ロケール・タイムゾーン・PIDなど実行環境が違っても同じバイト列。
  def test_environment_does_not_change_output
    Dir.mktmpdir do |dir|
      a = build_bytes(dir, "examples/structs.lm", out: "a.lbc", env: { "TZ" => "Asia/Tokyo", "LANG" => "C" })
      b = build_bytes(dir, "examples/structs.lm", out: "b.lbc", env: { "TZ" => "America/Chicago", "LANG" => "C.UTF-8" })
      assert_equal a, b
    end
  end

  # 8節: ruby --disable-gems で exec が動く(run_luma は --disable-gems を付ける)。gem未使用の確認も兼ねる。
  def test_exec_runs_with_disable_gems_and_gc_stress
    out, err, code = luma("build", "examples/arithmetic.lm", "-o", File.join(Dir.tmpdir, "sh0_dg_#{Process.pid}.lbc"))
    assert_equal ["", "", 0], [out, err, code]
    lbc = File.join(Dir.tmpdir, "sh0_dg_#{Process.pid}.lbc")
    plain = run_luma("exec", lbc)
    assert_equal 0, plain.last
    assert_equal plain, run_luma("exec", lbc, "--gc-stress")
  ensure
    FileUtils.rm_f(File.join(Dir.tmpdir, "sh0_dg_#{Process.pid}.lbc"))
  end
end

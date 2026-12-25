# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"

# Issue #62(SH2)のテストで共有する補助。compiler/ の部品(main.lm を除く)と test/fixtures/sh2/probe.lm を
# 一時ディレクトリに集め、参照実装C0のCLIでLuma側の関数を動かして、C0のRuby実装と比べる。
module SH2Helpers
  COMPILER_DIR = File.join(LumaTestHelper::ROOT, "compiler")
  PROBE = File.join(LumaTestHelper::ROOT, "test/fixtures/sh2/probe.lm")

  # 部品の一時プロジェクトを作ってブロックへ渡す(入口は probe.lm)。
  def with_probe_project
    Dir.mktmpdir do |dir|
      Dir[File.join(COMPILER_DIR, "*.lm")].each do |path|
        FileUtils.cp(path, dir) unless File.basename(path) == "main.lm"
      end
      FileUtils.cp(PROBE, File.join(dir, "probe.lm"))
      yield dir
    end
  end

  # Luma側のprobeを実行し、[stdout(バイナリ), stderr, 終了コード]を返す。
  def run_probe(dir, *args)
    out = StringIO.new.binmode
    err = StringIO.new
    code = Luma::CLI.new(["run", File.join(dir, "probe.lm"), "--", *args], stdout: out, stderr: err).run
    [out.string, err.string, code]
  end
end

# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Issue #60(SH0)の統合テストで共有する補助。bin/luma を別プロセスで動かし、`.lbc` のバイト列を返す。
module SH0BaseHelpers
  LIB = File.join(LumaTestHelper::ROOT, "lib")
  BIN = File.join(LumaTestHelper::ROOT, "bin/luma")

  MAIN = <<~LUMA
    def first: Int
      1
    end
    require "util_a"
    def second: Int
      2
    end
    require "util_b"
    def main: Int
      first() + second() + fa() + fb()
    end
  LUMA

  FILES = {
    "app.lm" => MAIN,
    "util_a.lm" => "def fa: Int\n  10\nend\n",
    "util_b.lm" => "def fb: Int\n  20\nend\n"
  }.freeze

  # 環境変数とcwdを指定して bin/luma を別プロセスで動かす。
  def luma(*, chdir: LumaTestHelper::ROOT, env: {})
    out, err, status = Open3.capture3(env, RbConfig.ruby, "--disable-gems", "-I#{LIB}", BIN, *, chdir: chdir)
    [out.dup.force_encoding(Encoding::BINARY), err, status.exitstatus]
  end

  def write_project(dir, files = FILES)
    files.each { |name, text| File.write(File.join(dir, name), text) }
  end

  def build_bytes(dir, entry, out: "out.lbc", chdir: LumaTestHelper::ROOT, env: {})
    lbc = File.join(dir, out)
    stdout, err, code = luma("build", entry, "-o", lbc, chdir: chdir, env: env)
    assert_equal ["", "", 0], [stdout, err, code]
    File.binread(lbc)
  end
end

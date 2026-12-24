# frozen_string_literal: true

require "minitest"
require "open3"
require "rbconfig"
require "luma"

module LumaTestHelper
  ROOT = File.expand_path("..", __dir__)

  def source(text, path: "test.lm")
    Luma::SourceFile.new(path: path, text: text)
  end

  def lex(text)
    Luma::Lexer.new(source(text)).tokens
  end

  # CLIは別Rubyプロセスで検査する。開発gemを読ませないため --disable-gems を付ける。
  def run_luma(*args, stdin_file: nil)
    cmd = [RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", File.join(ROOT, "bin/luma"), *args]
    out, err, status = Open3.capture3(*cmd, chdir: ROOT, stdin_data: stdin_file.to_s)
    [out, err, status.exitstatus]
  end
end

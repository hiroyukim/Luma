# frozen_string_literal: true

require "minitest"
require "open3"
require "rbconfig"
require "luma"

# lib/luma/compiler.rb は TypedNode を autoload せずに参照する(型検査器より先に Compiler だけを使うと NameError になる。
# 全テストを1プロセスで走らせていた間は、他のファイルが先に型検査器を読んで隠れていた)。テストを別プロセスへ分けても
# 順序に依存しないよう、先に読む。lib 側の修正は別 Issue 案(Issue #84、ADR 0090)。
Luma.const_get(:TypeChecker)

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

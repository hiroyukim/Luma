# frozen_string_literal: true

require "open3"
require "tmpdir"
require "rbconfig"
require "stringio"

# ネイティブバックエンドのテストの共通部品(ADR 0121 検証方法、ADR 0122)。
# ELF を実行できるのは x86-64 Linux だけ。それ以外では、実行を伴う部分を「環境非対応」と表示して行わない
# (必須項目の skip で合格を装わないため、skip ではなくテスト内で表示して先へ進む。生成バイト列の検査は常に行う)。
module NativeHelpers
  module_function

  MAIN_42 = "def main: Int\n  6 * 7\nend\n"
  FIB = <<~LUMA
    def fib(n: Int): Int
      if n < 2
        n
      else
        fib(n - 1) + fib(n - 2)
      end
    end

    def main: Int
      i = 0
      s = 0
      while i < 5
        s = s + i * i - 3
        i = i + 1
      end
      fib(10) + s
    end
  LUMA

  def runnable?
    RbConfig::CONFIG["host_os"].include?("linux") && RbConfig::CONFIG["host_cpu"].match?(/x86_64|amd64/)
  end

  def reason = "host_os=#{RbConfig::CONFIG['host_os']} host_cpu=#{RbConfig::CONFIG['host_cpu']}"

  # 実行できる環境でだけブロックを実行する。できなければ、環境非対応と表示して nil を返す。
  def when_runnable(label)
    return yield if runnable?

    warn "native: 環境非対応(#{reason}): #{label} の実行テストは行わない(生成バイト列の検査は行った)"
    nil
  end

  def luma_cli(argv)
    out = StringIO.new
    err = StringIO.new
    status = Luma::CLI.new(argv, stdout: out, stderr: err).run
    [out.string, err.string, status]
  end

  # 生成した ELF を実行して [stdout, stderr, 終了コード] を返す。
  def run_elf(path)
    out, err, status = Open3.capture3(path)
    [out, err, status.exitstatus]
  end

  # ソースを一時ディレクトリへ書き、`luma native` で ELF を作る。[elf のパス, 生成時の stdout, stderr, 終了コード]。
  def build(dir, text, name: "prog.lm", extra: [])
    src = File.join(dir, name)
    File.write(src, text)
    out = File.join(dir, "#{File.basename(name, '.lm')}.elf")
    o, e, s = luma_cli(["native", src, "-o", out, *extra])
    [out, o, e, s, src]
  end
end

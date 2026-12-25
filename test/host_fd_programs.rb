# frozen_string_literal: true

# Issue #58 のLumaプログラム(参照評価器・VM・--gc-stress の差分テストと .lbc の往復で共有)。
module HostFdPrograms
  # 4バイトずつ読み、取り出したバイトを足す。部分readを許し、EOF(0)で終わる。
  READ_ALL = <<~LUMA
    def total(xs: Array[Int]): Int
      i = 0
      sum = 0
      while i < xs.len()
        sum = sum + xs[i]
        i = i + 1
      end
      sum
    end
    def main: Int
      fd = host_open("/data", 0)
      sum = 0
      reads = 0
      n = host_read(fd, 4)
      while n > 0
        sum = sum + total(byte_array(host_take_bytes()))
        reads = reads + 1
        n = host_read(fd, 4)
      end
      host_close(fd)
      sum * 100 + reads
    end
  LUMA

  # 全部の組込みを使う(.lbc の往復用)。0=読み 1=書き 2=追記。
  ALL_BUILTINS = <<~LUMA
    def main: Int
      a = host_open("/out", 1)
      w = host_write(a, to_bytes("héllo"))
      host_close(a)
      b = host_open("/out", 2)
      host_write(b, to_bytes("!"))
      host_close(b)
      c = host_open("/out", 0)
      n = host_read(c, 100)
      got = byte_length(host_take_bytes())
      host_close(c)
      bad = host_open("/none", 0)
      msg = host_take_error_message()
      args = host_args()
      w * 1000000 + n * 10000 + got * 100 + (0 - bad) * 10 + bytesize(msg) + args.len() * 0
    end
  LUMA

  # 実ファイルに触れない(存在しないディレクトリだけ)。lbc_helpers の「全opcodeを使う」一覧へ載せる(ADR 0066)。
  LBC_SOURCE = <<~LUMA
    def main: Int
      fd = host_open("/nonexistent-luma-dir/x", 0)
      msg = host_take_error_message()
      r = host_read(fd, 1)
      w = host_write(fd, to_bytes("x"))
      c = host_close(fd)
      b = host_take_bytes()
      ((0 - fd) * 1000) + ((0 - r) * 100) + ((0 - w) * 10) + (0 - c) + (bytesize(msg) * 0) + byte_length(b) + host_args().len()
    end
  LUMA

  # 失敗は値(trapにしない): NotFound(1)、再close(7)、max<=0(3)、閉じたfdのwrite(7)。
  FAILURES = <<~LUMA
    def main: Int
      a = 0 - host_open("/none", 0)
      fd = host_open("/f", 0)
      host_close(fd)
      b = 0 - host_close(fd)
      c = 0 - host_read(host_open("/f", 0), 0)
      d = 0 - host_write(fd, to_bytes("x"))
      a * 1000 + b * 100 + c * 10 + d
    end
  LUMA

  # 標準入出力(fd 0 を読み、fd 1・2 へ書く)。
  STDIO = <<~LUMA
    def main: Int
      n = host_read(0, 100)
      data = host_take_bytes()
      host_write(1, data)
      host_write(2, to_bytes("err"))
      n
    end
  LUMA
end

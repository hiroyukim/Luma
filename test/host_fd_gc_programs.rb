# frozen_string_literal: true

# Issue #58 のGC(--gc-stress)用のLumaプログラム。
module HostFdGcPrograms
  # host_args の文字列・配列がGCを越えて生きている(割当ての途中・churn後)。
  ARGS = <<~LUMA
    def churn(n: Int): Int
      j = 0
      while j < n
        junk = [j, j]
        j = j + 1
      end
      j
    end
    def main: Int
      args = host_args()
      churn(20)
      total = 0
      i = 0
      while i < args.len()
        total = total + bytesize(args[i]) * 10 + scalar_count(args[i])
        churn(5)
        i = i + 1
      end
      total
    end
  LUMA

  # 取り出した String・Bytes がヒープ上の値になるまでルートに含まれる(churnの合間も保つ)。
  TAKE_GC = <<~LUMA
    def churn(n: Int): Int
      j = 0
      while j < n
        junk = [j, j]
        j = j + 1
      end
      j
    end
    def main: Int
      host_open("/none", 0)
      msg = host_take_error_message()
      fd = host_open("/data", 0)
      host_read(fd, 100)
      data = host_take_bytes()
      churn(30)
      host_close(fd)
      bytesize(msg) * 1000 + byte_length(data)
    end
  LUMA
end

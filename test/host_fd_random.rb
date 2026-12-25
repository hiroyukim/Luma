# frozen_string_literal: true

# Issue #58 の固定seedのランダム入力(参照評価器・VM・--gc-stress の差分テスト)。
module HostFdRandom
  # 固定seedの入力。読み方(max)の列と、偽FSの部分readの上限を乱数で決める。
  def self.random_case(seed)
    rng = Random.new(seed)
    content = Array.new(rng.rand(0..60)) { rng.rand(0..255) }.pack("C*")
    { content: content, chunk: rng.rand(1..7), maxes: Array.new(rng.rand(1..6)) { rng.rand(1..9) } }
  end

  TEMPLATE = <<~LUMA
    def sum_of(xs: Array[Int]): Int
      k = 0
      s = 0
      while k < xs.len()
        s = s + xs[k]
        k = k + 1
      end
      s
    end
    def main: Int
      fd = host_open("/r", 0)
      i = 0
      sum = 0
      m = LAST
      more = true
      while more
        TABLE
        n = host_read(fd, m)
        if n == 0
          more = false
        else
          sum = sum + sum_of(byte_array(host_take_bytes()))
          i = i + 1
        end
      end
      host_close(fd)
      sum * 1000 + i
    end
  LUMA

  # maxes を順に使い(足りなければ最後を繰り返す)、EOFまで読む。結果は 全バイトの和 * 1000 + 読込み回数。
  def self.random_program(maxes)
    TEMPLATE.sub("LAST", maxes.last.to_s).sub("TABLE", size_table(maxes))
  end

  def self.size_table(maxes)
    maxes.each_with_index.map { |m, i| "if i == #{i}\n        m = #{m}\n      end" }.join("\n      ")
  end

  # Rubyによるオラクル: 各readは min(max, chunk, 残り) バイト。
  def self.expected(seed)
    c = random_case(seed)
    left = c[:content].bytes
    reads = 0
    sum = 0
    until left.empty?
      take = [c[:maxes][[reads, c[:maxes].length - 1].min], c[:chunk], left.length].min
      sum += left.shift(take).sum
      reads += 1
    end
    (sum * 1000) + reads
  end
end

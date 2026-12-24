# frozen_string_literal: true

require "defer_helpers"

# do/end ブロックと最小閉包(Issue #23、ADR 0021)のテストで共有するプログラムと補助。
module BlockHelpers
  include DeferHelpers

  # n回、0..n-1 を渡してブロックを呼ぶ。ブロックの型は `(Int) -> Unit`。
  TIMES = <<~LUMA
    def times(n: Int, block: (Int) -> Unit): Unit
      i = 0
      while i < n
        block(i)
        i = i + 1
      end
    end
  LUMA

  # xs の先頭 n 個にブロックを適用した新しい配列。ブロックの型は `(Int) -> Int`。
  MAP = <<~LUMA
    def map(xs: Array[Int], n: Int, block: (Int) -> Int): Array[Int]
      out: Array[Int] = []
      i = 0
      while i < n
        out.push(block(xs[i]))
        i = i + 1
      end
      out
    end
  LUMA

  APPLY = <<~LUMA
    def apply(v: Int, block: (Int) -> Int): Int
      block(v) * 2
    end
    def inc(n: Int): Int
      n + 1
    end
  LUMA

  # 評価器とVM(通常・GC stress)の一致を確かめ、値を返す。trapなら nil を返す(trap は agreed の結果から読む)。
  def block_value(text) = agreed(text).vm.value

  def block_trap(text) = agreed(text).vm.trap

  def with_blocks(body, extra = "") = "#{TIMES}#{MAP}#{APPLY}#{extra}#{main_of(body)}"

  def warnings_of(text)
    checker = Luma::TypeChecker.new
    checker.check(parse(text))
    checker.warnings
  end
end

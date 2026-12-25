# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 単引用符の `#{}` はLumaのソース(補間)であり、Rubyの補間ではない

require "block_helpers"

# Issue #40 のMIR doブロック経路で使う、プログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0021(ブロックは第2級。外側のローカルを共有して読み書きし、新しい名前はブロックの中だけ。each。深さはR002)、
# ADR 0052(MIRの閉包)。名前 => [ソース, 期待する値]。期待値は、コメントの手計算による。
module M8BlockPrograms
  TIMES = BlockHelpers::TIMES
  MAP = BlockHelpers::MAP
  APPLY = BlockHelpers::APPLY
  TWICE = "def twice(v: Int, f: (Int) -> Int): Int\n  f(f(v))\nend\n"
  COUNT_IF = "def count_if(xs: Array[Int], n: Int, pred: (Int) -> Bool): Int\n  c = 0\n  i = 0\n  while i < n\n    " \
             "if pred(xs[i])\n      c = c + 1\n    end\n    i = i + 1\n  end\n  c\nend\n"
  BUMP = "def bump(x: Int, ys: Array[Int]): Int\n  ys.each do |v|\n    x = x + v\n  end\n  x\nend\n"
  SCALED = "def scaled(a: Int, b: Int, f: (Int, Int) -> Int): Int\n  f(a, b) + 1\nend\n"
  WORK_WITH_DEFER = "def work(acc: Array[Int]): Int\n  defer do\n    acc.push(9)\n  end\n  times(2) do |i|\n    " \
                    "acc.push(i)\n  end\n  acc[1] + acc[2]\nend\n"
  DEEP = "def deep(n: Int, f: (Int) -> Int): Int\n  f(n)\nend\n" \
         "def go(n: Int): Int\n  deep(n) do |k|\n    go(k + 1)\n  end\nend\n"
  BLOCK_IN_DEFER = "def work(acc: Array[Int], f: (Int) -> Unit): Int\n  defer do\n    f(5)\n  end\n  1\nend\n"
  SHAPE = "enum Shape\n  Circle(Int)\n  Square(Int)\nend\n"

  def self.main(*lines) = "def main: Int\n#{lines.map { |line| "  #{line}\n" }.join}end\n"

  VALUES = {
    # 1 + 2 + 3。
    "each sums into an outer local" => [
      main("sum = 0", "a = [1, 2, 3]", "a.each do |v|", "  sum = sum + v", "end", "sum"), 6
    ],
    # 0 + 1 + 2 + 3。
    "user function with a block" => [
      TIMES + main("total = 0", "times(4) do |i|", "  total = total + i", "end", "total"), 6
    ],
    # block(5) = 6、6 * 2。
    "block value is the last expression" => [APPLY + main("apply(5) do |x|", "  x + 1", "end"), 12],
    # 1 + 4 + 9。
    "block returning Int into an array" => [
      MAP + main("ys = map([1, 2, 3], 3) do |x|", "  x * x", "end", "ys[0] + ys[1] + ys[2]"), 14
    ],
    # (1 + 2 + 3) * (10 + 20)。入れ子のeachは、外側のローカルを推移的に共有する。
    "nested each" => [
      main("total = 0", "rows = [1, 2, 3]", "cols = [10, 20]", "rows.each do |r|", "  cols.each do |c|",
           "    total = total + r * c", "  end", "end", "total"), 180
    ],
    # i = 0: 0*10*3 + (0+1+2) = 3、i = 1: 30 + 3 = 33。
    "nested user blocks read the outer block parameter" => [
      TIMES + main("total = 0", "times(2) do |i|", "  times(3) do |j|", "    total = total + i * 10 + j", "  end",
                   "end", "total"), 36
    ],
    # 0, 1, 10, 11, 20, 21。
    "inner block pushes into an outer array" => [
      TIMES + main("out = [0]", "times(3) do |i|", "  times(2) do |j|", "    out.push(i * 10 + j)", "  end", "end",
                   "out[1] + out[2] + out[3] + out[4] + out[5] + out[6]"), 63
    ],
    # ブロックの中で作った t は外へ出ない。外で後から作る t は別のローカル(型も違ってよい)。n = 1 + 2、bytesize("after") = 5。
    "names made in a block do not leak" => [
      TIMES + main("n = 0", "times(2) do |i|", "  t = i + 1", "  n = n + t", "end", 't = "after"', "n + bytesize(t)"), 8
    ],
    # ブロック引数 x は外側の x を隠すだけで、外側の x は変わらない(W003の警告)。
    "block parameter shadows an outer local" => [
      TIMES + main("x = 100", "times(2) do |x|", "  y = x + 1", "end", "x"), 100
    ],
    # s は "ab0"、"ab01"、"ab012"。log は 3、4、5。
    "heap values captured and rebound" => [
      TIMES + main("log = [0]", "s = \"ab\"", "times(3) do |i|", '  s = "#{s}#{i}"', "  log.push(bytesize(s))", "end",
                   "bytesize(s) * 100 + log[1] + log[2] + log[3]"), 512
    ],
    # 仮引数 x もブロックが書き換える共有ローカル。10 + 1 + 2 + 3。
    "block writes a parameter of the creator" => [BUMP + main("bump(10, [1, 2, 3])"), 16],
    # f(f(3)) = 9 * 9。
    "callee calls the block twice" => [TWICE + main("twice(3) do |x|", "  x * x", "end"), 81],
    # 3, 4, 5 が 2 より大きい。
    "block returning Bool" => [COUNT_IF + main("count_if([1, 2, 3, 4, 5], 5) do |x|", "  x > 2", "end"), 3],
    # Circle(2) = 12、Square(3) = 9、Circle(1) = 3。
    "case inside a block" => [
      SHAPE + main("shapes = [Circle(2), Square(3), Circle(1)]", "area = 0", "shapes.each do |s|", "  case s",
                   "  in Circle(r)", "    area = area + r * r * 3", "  in Square(w)", "    area = area + w * w",
                   "  end", "end", "area"), 24
    ],
    # 空のブロックはUnit。
    "empty block" => [TIMES + main("total = 7", "times(3) do |i|", "end", "total"), 7],
    # ループの中で作ったブロック。k = 0: 0、k = 1: 100 + 101、k = 2: 200 + 201 + 202。
    "block created in a loop" => [
      TIMES + main("total = 0", "k = 0", "while k < 3", "  times(k + 1) do |i|", "    total = total + i + k * 100",
                   "  end", "  k = k + 1", "end", "total"), 804
    ],
    # 呼出しの引数(ブロックの前)は、ブロックを作る前に評価する。
    "block with other arguments" => [
      "#{SCALED}#{main('k = 3', 'scaled(10, 5) do |x, y|', '  x - y + k', 'end')}", 9
    ],
    # creatorのdeferは、ブロックの後の終了時に動く。acc = [7, 0, 1, 9]。work は 0 + 1。
    "creator defers run after its blocks" => [
      "#{TIMES}#{WORK_WITH_DEFER}#{main('acc = [7]', 'r = work(acc)', 'r * 100 + acc[3]')}", 109
    ],
    # deferの本体の中のブロック。登録時の写し n = 4 を各回に足す(0 + 1 + 2 + 3 + 4 * 4 = 22)。
    "block inside a defer body" => [
      TIMES + "def work(acc: Array[Int], n: Int): Int\n  defer do\n    s = 0\n    times(4) do |i|\n      " \
              "s = s + i + n\n    end\n    acc.set(0, s)\n  end\n  n = n + 100\n  1\nend\n" +
        main("acc = [0]", "work(acc, 4)", "acc[0]"), 22
    ],
    # 受ける関数の deferの本体が、関数型の仮引数(ブロック)を呼ぶ。閉包は登録時の値として本体へ渡る。work は 1、ブロックは 5 を push。
    "block parameter called in a defer body" => [
      "#{BLOCK_IN_DEFER}#{main('acc = [0]', 'r = work(acc) do |x|', '  acc.push(x)', 'end', 'r * 10 + acc[1]')}", 15
    ]
  }.freeze

  TRAPS = {
    "division by zero in a block" => [
      TIMES + main("t = 0", "times(3) do |i|", "  t = 10 / (2 - i)", "end", "t")
    ],
    "index out of range in each" => [
      main("a = [1, 2]", "x = 0", "a.each do |v|", "  x = a[5]", "end", "x")
    ],
    # ブロックを介した再帰。深さの上限(R002)は、関数もブロックも1フレームと数える。
    "recursion through a block" => [
      "#{DEEP}#{main('go(0)')}"
    ],
    "trap in a block with a resource in the creator" => [
      TIMES + "def work(z: Int): Int\n  h = open_resource(\"f\")\n  defer do\n    close_resource(h)\n  end\n  " \
              "times(2) do |i|\n    t = 10 / z\n  end\n  1\nend\n" + main("work(0)")
    ]
  }.freeze

  # 固定seedの乱数プログラム。外側のローカルの累積・条件・除算(0除算のtrapを含みうる)・入れ子のブロックを組み合わせる。
  module Random
    OPS = %w[+ - *].freeze

    def self.program(rng)
      values = Array.new(rng.rand(1..5)) { rng.rand(-3..6) }
      lines = ["acc = #{rng.rand(0..5)}", "xs = [#{values.join(', ')}]", "xs.each do |v|",
               "  acc = acc #{OPS.sample(random: rng)} v * #{rng.rand(1..4)}",
               "  if v > #{rng.rand(0..3)}", "    acc = acc + #{rng.rand(1..9)}", "  end", "end"]
      lines.concat(times_block(rng))
      lines << "acc"
      TIMES + M8BlockPrograms.main(*lines)
    end

    def self.times_block(rng)
      divisor = rng.rand(0..4)
      body = rng.rand(3).zero? ? "acc = acc + 100 / (i - #{divisor})" : "acc = acc + i * #{rng.rand(1..3)}"
      lines = ["times(#{rng.rand(1..4)}) do |i|", "  #{body}"]
      lines.push("  times(2) do |j|", "    acc = acc + i + j", "  end") if rng.rand(2).zero?
      lines << "end"
    end
  end
end
# rubocop:enable Lint/InterpolationCheck

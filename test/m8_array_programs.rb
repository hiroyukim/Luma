# frozen_string_literal: true

# Issue #32 のMIR配列経路で使う、値・trapのプログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0017(配列・添字・push/set・範囲外trap R003・評価順)、ADR 0033、compiler_blueprint 6・7節。
module M8ArrayPrograms
  # 名前 => [ソース, 期待する値]
  VALUES = {
    "literal and index" => ["def main: Int\n  a = [10, 20, 30]\n  a[0] + a[2]\nend\n", 40],
    "empty array then push" => [
      "def main: Int\n  xs: Array[Int] = []\n  xs.push(5)\n  xs.push(7)\n  xs[0] * 10 + xs[1]\nend\n", 57
    ],
    "set replaces an element" => ["def main: Int\n  a = [1, 2, 3]\n  a.set(1, 9)\n  a[1] * 10 + a[2]\nend\n", 93],
    "array shared through a call" => [
      "def fill(xs: Array[Int]): Int\n  xs.push(8)\n  0\nend\n" \
      "def main: Int\n  a = [1]\n  fill(a)\n  fill(a)\n  a[1] * 10 + a[2]\nend\n", 88
    ],
    "array returned from a function" => [
      "def make(n: Int): Array[Int]\n  xs: Array[Int] = []\n  i = 0\n  while i < n\n    xs.push(i * i)\n    " \
      "i = i + 1\n  end\n  xs\nend\ndef main: Int\n  m = make(5)\n  m[4] + m[3]\nend\n", 25
    ],
    "array of strings" => ["def main: Int\n  s = [\"ab\", \"cde\", \"世界\"]\n  bytesize(s[1]) + bytesize(s[2])\nend\n",
                           9],
    "string stored by push" => [
      "def main: Int\n  s: Array[String] = []\n  t = \"x\"\n  s.push(\"\#{t}y\")\n  s.push(t)\n  " \
      "bytesize(s[0]) * 10 + bytesize(s[1])\nend\n", 21
    ],
    "nested arrays" => [
      "def main: Int\n  g = [[1, 2], [3, 4]]\n  g[0].push(9)\n  g[1][0] * 100 + g[0][2] * 10 + g[0][1]\nend\n", 392
    ],
    "array of bool and unit" => [
      "def main: Int\n  b = [true, false]\n  u = [(), ()]\n  if b[0]\n    1\n  else\n    2\n  end\nend\n", 1
    ],
    "array phi from if" => [
      "def pick(c: Bool): Array[Int]\n  if c\n    [1, 2]\n  else\n    [3, 4, 5]\n  end\nend\n" \
      "def main: Int\n  pick(true)[1] * 10 + pick(false)[2]\nend\n", 25
    ],
    "array carried through a loop" => [
      "def main: Int\n  a = [0]\n  i = 0\n  while i < 6\n    a.push(a[i] + i)\n    i = i + 1\n  end\n  a[6]\nend\n", 15
    ],
    "array reassigned in a loop" => [
      "def main: Int\n  a = [1]\n  i = 0\n  while i < 4\n    a = [a[0] * 2, i]\n    i = i + 1\n  end\n  " \
      "a[0] + a[1]\nend\n", 19
    ],
    "array through recursion" => [
      "def go(n: Int, xs: Array[Int]): Int\n  if n == 0\n    xs[0]\n  else\n    xs.set(0, xs[0] + n)\n    " \
      "go(n - 1, xs)\n  end\nend\ndef main: Int\n  go(10, [0])\nend\n", 55
    ],
    "array expression value" => ["[1, 2, 3]\n", [1, 2, 3]],
    "string array expression value" => ["[\"a\", \"b\#{1}\"]\n", %w[a b1]],
    "nested array expression value" => ["[[1], [2, 3]]\n", [[1], [2, 3]]],
    "element evaluation order" => [
      "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n" \
      "def main: Int\n  log: Array[Int] = []\n  r = [tick(log, 1), tick(log, 2), tick(log, 3)]\n  " \
      "log[0] * 100 + log[1] * 10 + log[2] + r[0] * 0\nend\n", 123
    ],
    "unused index in range" => ["def main: Int\n  a = [4, 5]\n  x = a[1]\n  7\nend\n", 7]
  }.freeze

  # 名前 => ソース。trap(code・メッセージ・Spanが全経路で一致する)。
  TRAPS = {
    "index equals length" => "def main: Int\n  a = [1]\n  a[1]\nend\n",
    "negative index" => "def main: Int\n  a = [1, 2]\n  a[0 - 1]\nend\n",
    "unused out-of-range read still traps" => "def main: Int\n  a = [1, 2]\n  x = a[5]\n  7\nend\n",
    "set out of range" => "def main: Int\n  a = [1]\n  a.set(1, 2)\n  0\nend\n",
    "empty array index" => "def main: Int\n  xs: Array[Int] = []\n  xs[0]\nend\n",
    "division by zero before the range check" =>
      "def main: Int\n  a = [1]\n  z = 0\n  a[5 + 1 / z]\nend\n",
    "trap in element before the array is built" =>
      "def main: Int\n  z = 0\n  a = [1, 2 / z, 3]\n  a[0]\nend\n",
    "trap after mutation" =>
      "def main: Int\n  a = [1]\n  a.push(2)\n  a.set(0, 5)\n  a[2]\nend\n",
    "trap in a callee through a shared array" =>
      "def peek(xs: Array[Int], i: Int): Int\n  xs[i]\nend\ndef main: Int\n  a = [1]\n  peek(a, 3)\nend\n",
    "recursion limit with array argument" =>
      "def down(n: Int, xs: Array[Int]): Int\n  if n == 0\n    xs[0]\n  else\n    down(n - 1, xs)\n  end\nend\n" \
      "def main: Int\n  down(999, [1])\nend\n"
  }.freeze

  # 固定seedのランダムな配列プログラム(差分テスト用)。ループは必ず終わり、除算は0で割ること・添字が範囲外になることがある。
  module Random
    module_function

    def program(rng)
      elements = Array.new(rng.rand(1..3)) { int(rng, 1, names: %w[a b]) }.join(", ")
      body = Array.new(rng.rand(1..3)) { statement(rng) }.join
      "def main: Int\n  a = #{rng.rand(0..3)}\n  b = #{rng.rand(0..2)}\n  xs = [#{elements}]\n  i = 0\n  " \
        "while i < #{rng.rand(0..4)}\n#{body}    i = i + 1\n  end\n  xs[#{index(rng)}] + xs[0]\nend\n"
    end

    def statement(rng)
      case rng.rand(5)
      when 0 then "    xs.push(#{int(rng, 2)})\n"
      when 1 then "    xs.set(#{index(rng)}, #{int(rng, 2)})\n"
      when 2 then "    a = xs[#{index(rng)}]\n"
      when 3 then "    ys = xs\n    ys.push(#{int(rng, 1)})\n"
      else "    xs = [#{int(rng, 1)}, xs[0]]\n"
      end
    end

    # 添字は範囲外になりうる(小さい非負が多いが、負や大きい値もある)。
    def index(rng)
      case rng.rand(4)
      when 0 then "i"
      when 1 then rng.rand(0..3).to_s
      when 2 then "(i % 3)"
      else int(rng, 1)
      end
    end

    def int(rng, depth, names: %w[a b i])
      return [rng.rand(0..4).to_s, *names].sample(random: rng) if depth.zero? || rng.rand < 0.3

      "(#{int(rng, depth - 1, names: names)} #{%w[+ - * / %].sample(random: rng)} #{int(rng, depth - 1, names: names)})"
    end
  end
end

# frozen_string_literal: true

# Issue #51 の Array.len / Array.pop のプログラム集(型検査・差分・GC・.lbcのテストが共有する)。
# 根拠: ADR 0058 決定1(len: Int、pop: Option[T]、空はNone、範囲外はtrap)、ADR 0059。
module ArrayLenPopPrograms
  POP_INT = <<~LUMA
    def last_or(xs: Array[Int], fallback: Int): Int
      case xs.pop()
      in Some(v)
        v
      in None
        fallback
      end
    end
  LUMA

  # 名前 => [ソース, 期待する値]
  VALUES = {
    "len of empty is zero" => ["def main: Int\n  xs: Array[Int] = []\n  xs.len()\nend\n", 0],
    "len of literal" => ["def main: Int\n  [4, 5, 6].len()\nend\n", 3],
    "len after push" => ["def main: Int\n  xs = [1]\n  xs.push(2)\n  xs.push(3)\n  xs.len()\nend\n", 3],
    "len after set is unchanged" => ["def main: Int\n  xs = [1, 2]\n  xs.set(0, 9)\n  xs.len()\nend\n", 2],
    "len of strings and nested" => ["def main: Int\n  g = [[1, 2], [3]]\n  g.len() * 10 + g[0].len()\nend\n", 22],
    "pop returns the last as Some" => ["#{POP_INT}def main: Int\n  last_or([1, 2, 3], -1)\nend\n", 3],
    "pop removes the last" => [
      "#{POP_INT}def main: Int\n  xs = [1, 2, 3]\n  a = last_or(xs, -1)\n  xs.len() * 10 + a\nend\n", 23
    ],
    "pop twice gives reverse order" => [
      "#{POP_INT}def main: Int\n  xs = [1, 2, 3]\n  a = last_or(xs, -1)\n  b = last_or(xs, -1)\n  a * 10 + b\nend\n", 32
    ],
    "pop on empty is None, not a trap" => [
      "#{POP_INT}def main: Int\n  xs: Array[Int] = []\n  last_or(xs, 77)\nend\n", 77
    ],
    "pop until empty then None" => [
      "#{POP_INT}def main: Int\n  xs = [5]\n  a = last_or(xs, -1)\n  b = last_or(xs, -1)\n  " \
      "a * 10 + b + xs.len()\nend\n", 49
    ],
    "pop after push then len" => [
      "#{POP_INT}def main: Int\n  xs: Array[Int] = []\n  xs.push(4)\n  xs.push(8)\n  a = last_or(xs, 0)\n  " \
      "xs.push(6)\n  a * 100 + xs.len() * 10 + xs[1]\nend\n", 826
    ],
    "pop of strings keeps the content" => [
      "def main: Int\n  xs = [\"ab\", \"cde\"]\n  case xs.pop()\n  in Some(s)\n    bytesize(s) * 10 + xs.len()\n  " \
      "in None\n    -1\n  end\nend\n", 31
    ],
    "pop of arrays returns the shared array" => [
      "def main: Int\n  g = [[1, 2], [3]]\n  case g.pop()\n  in Some(inner)\n    inner.push(9)\n    " \
      "inner.len() * 10 + g.len()\n  in None\n    -1\n  end\nend\n", 21
    ],
    "pop receiver and result evaluate left to right" => [
      "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n#{POP_INT}" \
      "def main: Int\n  xs = [1]\n  last_or(xs, 0) * 100 + tick(xs, 5) * 10 + xs.len()\nend\n", 151
    ],
    "pop result bound then matched" => [
      "def main: Int\n  xs = [10, 20]\n  r = xs.pop()\n  xs.push(1)\n  case r\n  in Some(v)\n    v + xs.len()\n  " \
      "in None\n    0\n  end\nend\n", 22
    ],
    "pop result passed along as Option" => [
      "def unwrap(o: Option[Int]): Int\n  case o\n  in Some(v)\n    v\n  in None\n    0 - 1\n  end\nend\n" \
      "def main: Int\n  xs = [3]\n  unwrap(xs.pop()) * 10 + unwrap(xs.pop())\nend\n", 29
    ]
  }.freeze

  # 名前 => ソース。trap(code・メッセージ・Spanが全経路で一致する)。範囲外は従来どおりR003。
  TRAPS = {
    "index after pop is out of range" => "def main: Int\n  xs = [1, 2]\n  xs.pop()\n  xs[1]\nend\n",
    "index of empty is out of range" => "def main: Int\n  xs: Array[Int] = []\n  xs[0]\nend\n",
    "set at len is out of range" => "def main: Int\n  xs = [1]\n  xs.set(xs.len(), 5)\n  0\nend\n",
    "trap inside the receiver before pop" => "def main: Int\n  xs = [1]\n  [1 / 0].pop()\n  xs.len()\nend\n"
  }.freeze

  # 固定seedの乱数で push/pop/len/読出しの列を作る。値は検査和にして、Luma側だけで計算させる。
  def self.random_program(seed, steps: 40)
    rng = Random.new(seed)
    lines = ["def take(xs: Array[Int]): Int", "  case xs.pop()", "  in Some(v)", "    v", "  in None", "    0 - 1",
             "  end", "end", "def main: Int", "  xs: Array[Int] = []", "  acc = 0"]
    steps.times do |i|
      lines.concat(random_step(rng, i))
    end
    lines.push("  acc * 1000 + xs.len()", "end")
    "#{lines.join("\n")}\n"
  end

  def self.random_step(rng, step)
    case rng.rand(4)
    when 0 then ["  xs.push(#{rng.rand(100)})"]
    when 1 then ["  acc = (acc * 31 + take(xs)) % 1000003"]
    when 2 then ["  acc = (acc + xs.len() * #{step + 1}) % 1000003"]
    else ["  acc = (acc * 7 + (if xs.len() > 0\n    xs[xs.len() - 1]\n  else\n    5\n  end)) % 1000003"]
    end
  end
end

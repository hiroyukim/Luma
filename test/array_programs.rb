# frozen_string_literal: true

# 配列(ADR 0017)の差分テスト用プログラム。ArrayPrograms::VALUES は名前 => [ソース, 期待値]、
# ArrayTrapPrograms::TRAPS は trapする名前 => ソース、ArrayGCPrograms::GC_PROGRAMS は --gc-stress の比較用。
module ArrayPrograms
  def self.main(body) = "def main: Int\n#{body.lines.map { |l| "  #{l}" }.join}end\n"

  VALUES = {
    "literal and index" => [main("xs = [10, 20, 30]\nxs[0] + xs[2]\n"), 40],
    "push grows" => [main("xs = [1]\nxs.push(2)\nxs.push(3)\nxs[0] + xs[1] * 10 + xs[2] * 100\n"), 321],
    "set replaces" => [main("xs = [1, 2, 3]\nxs.set(1, 20)\nxs[0] + xs[1] + xs[2]\n"), 24],
    "declared empty then push" => [main("xs: Array[Int] = []\nxs.push(7)\nxs[0]\n"), 7],
    "index is an expression" => [main("xs = [5, 6, 7]\ni = 1\nxs[i + 1] - xs[i - 1]\n"), 2],
    "aliasing shares the array" => [main("a = [1, 2]\nb = a\nb.push(3)\nb.set(0, 9)\na[0] + a[2]\n"), 12],
    "mutation through a function" => [<<~LUMA, 25],
      def fill(xs: Array[Int], n: Int): Unit
        i = 0
        while i < n
          xs.push(i * i)
          i = i + 1
        end
      end
      def main: Int
        xs: Array[Int] = []
        fill(xs, 5)
        xs[4] + xs[3]
      end
    LUMA
    "array returned from function" => [
      "def make(n: Int): Array[Int]\n  [n, n + 1]\nend\ndef main: Int\n  make(4)[1]\nend\n", 5
    ],
    "nested arrays" => [main("g = [[1, 2], [3, 4]]\ng[1][0] + g[0][1]\n"), 5],
    "push through an element" => [main("g = [[1], [2]]\ng[0].push(5)\ng[0][1]\n"), 5],
    "string elements" => [main("xs = [\"ab\", \"日本\"]\nbytesize(xs[1]) + bytesize(xs[0])\n"), 8],
    "bool and unit elements" => [
      main("bs = [true, false]\nus = [(), ()]\nus.push(())\nif bs[0]\n  1\nelse\n  2\nend\n"), 1
    ],
    "struct elements and array field" => [<<~LUMA, 12],
      struct Box
        items: Array[Int]
        name: String
      end
      def main: Int
        b = Box.new(items: [1, 2], name: "n")
        b.items.push(3)
        ps = [b, Box.new(items: [9], name: "m")]
        ps[0].items[2] + ps[1].items[0]
      end
    LUMA
    "sum loop" => [<<~LUMA, 10],
      def main: Int
        xs = [1, 2, 3, 4]
        i = 0
        total = 0
        while i < 4
          total = total + xs[i]
          i = i + 1
        end
        total
      end
    LUMA
    "arrays built in a loop" => [<<~LUMA, 59],
      def main: Int
        rows = [[0]]
        i = 1
        while i < 30
          rows.push([i, i * 2])
          i = i + 1
        end
        rows[29][1] + rows[1][0]
      end
    LUMA
    "evaluation order target index value" => [<<~LUMA, 14],
      def note(log: Array[Int], n: Int): Int
        log.push(n)
        n
      end
      def main: Int
        log: Array[Int] = []
        xs = [0, 0, 0]
        xs.set(note(log, 1), note(log, 2))
        log[0] * 10 + log[1] + xs[1]
      end
    LUMA
    "push returns unit" => [main("xs = [1]\nu = xs.push(2)\nxs[1]\n"), 2],
    "array chosen by if" => [main("xs = if 1 < 2\n  [4, 5]\nelse\n  [6, 7]\nend\nxs[1]\n"), 5]
  }.freeze
end

# 範囲外などでtrapするプログラム。
module ArrayTrapPrograms
  def self.main(body) = ArrayPrograms.main(body)

  TRAPS = {
    "index too large" => main("xs = [1, 2]\nxs[2]\n"),
    "negative index" => main("xs = [1, 2]\nxs[0 - 1]\n"),
    "index into empty" => main("xs: Array[Int] = []\nxs[0]\n"),
    "set at length" => main("xs = [1]\nxs.set(1, 5)\n0\n"),
    "set negative" => main("xs = [1]\nxs.set(0 - 1, 5)\n0\n"),
    "unused read still traps" => main("xs = [1]\nxs[5]\n0\n"),
    "trap inside nested call" => "def f(xs: Array[Int]): Int\n  xs[9]\nend\ndef main: Int\n  f([1])\nend\n",
    "index expression traps first" => main("xs = [1]\nxs[1 / 0]\n"),
    "element expression traps first" => main("[1, 2 / 0, 3][5]\n"),
    "index checked after value evaluated" => main("xs = [1]\nxs.set(5, 1 / 0)\n0\n")
  }.freeze
end

# --gc-stress でも同じ結果になるプログラム。
module ArrayGCPrograms
  def self.main(body) = ArrayPrograms.main(body)

  GC_PROGRAMS = {
    "growing array of strings" => <<~LUMA,
      def main: Int
        xs: Array[String] = []
        i = 0
        while i < 25
          xs.push("s\#{i}")
          i = i + 1
        end
        bytesize(xs[24]) + bytesize(xs[0])
      end
    LUMA
    "array of arrays" => <<~LUMA,
      def main: Int
        g = [[1, 2], [3, 4]]
        i = 0
        while i < 20
          g.set(0, [i, i])
          i = i + 1
        end
        g[0][1] + g[1][1]
      end
    LUMA
    "array in struct survives" => <<~LUMA,
      struct Box
        items: Array[String]
      end
      def main: Int
        b = Box.new(items: ["a"])
        i = 0
        while i < 10
          b.items.push("x\#{i}")
          i = i + 1
        end
        bytesize(b.items[10])
      end
    LUMA
    "garbage arrays in a loop" => <<~LUMA,
      def main: Int
        keep = [1]
        i = 0
        while i < 40
          t = [i, i + 1, i + 2]
          keep.set(0, t[2])
          i = i + 1
        end
        keep[0]
      end
    LUMA
    "trap with live arrays" => main("xs = [\"live\"]\nys = [1]\nys[3] + bytesize(xs[0])\n")
  }.freeze
end

# frozen_string_literal: true

require "enum_helpers"

# 列挙型の差分テスト(参照評価器とVM)で共有するプログラムと期待値(Issue #16、ADR 0018)。
module EnumPrograms
  include EnumHelpers

  LIST = <<~LUMA
    enum List
      Nil
      Cons(Int, List)
    end
    def sum(l: List): Int
      case l
      in Nil
        0
      in Cons(head, tail)
        head + sum(tail)
      end
    end
  LUMA

  PROGRAMS = {
    "circle" => ["#{SHAPE}#{AREA}def main: Int\n  area(Circle(2))\nend\n", 12],
    "rect and empty" => ["#{SHAPE}#{AREA}def main: Int\n  area(Rect(3, 4)) + area(Empty)\nend\n", 12],
    "else arm" => ["#{SHAPE}def main: Int\n  case Rect(1, 2)\n  in Circle(r)\n    r\n  else\n    42\n  end\nend\n", 42],
    "wildcard argument" => [
      "#{SHAPE}def main: Int\n  case Rect(5, 6)\n  in Rect(_, h)\n    h\n  else\n    0\n  end\nend\n", 6
    ],
    "recursive list" => ["#{LIST}def main: Int\n  sum(Cons(1, Cons(2, Cons(3, Nil))))\nend\n", 6],
    "enum in struct and back" => [
      "#{SHAPE}#{AREA}struct Box\n  s: Shape\nend\ndef main: Int\n  b = Box.new(s: Rect(2, 5))\n  area(b.s)\nend\n", 10
    ],
    "return inside arm" => [
      "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    return r\n  else\n    ()\n  end\n  99\nend\n" \
      "def main: Int\n  f(Circle(7)) * 100 + f(Empty)\nend\n", 799
    ],
    "case in loop" => [
      "#{SHAPE}#{AREA}def main: Int\n  i = 0\n  total = 0\n  while i < 4\n    total = total + area(Rect(i, i))\n    " \
      "i = i + 1\n  end\n  total\nend\n", 14
    ],
    "binding shadows outer without clobbering" => [
      "#{SHAPE}def main: Int\n  r = 100\n  x = case Circle(7)\n  in Circle(r)\n    r + 1\n  else\n    0\n  end\n  " \
      "x * 1000 + r\nend\n", 8100
    ],
    "assignment to binding stays inside arm" => [
      "#{SHAPE}def main: Int\n  r = 1\n  case Circle(5)\n  in Circle(r)\n    r = r + 10\n  else\n    r = 0\n  " \
      "end\n  r\nend\n", 1
    ],
    "variable assigned in arms" => [
      "#{SHAPE}def main: Int\n  case Empty\n  in Empty\n    x = 3\n  else\n    x = 4\n  end\n  x\nend\n", 3
    ],
    "nested case" => [
      "#{SHAPE}def f(a: Shape, b: Shape): Int\n  case a\n  in Circle(r)\n    case b\n    in Circle(q)\n      " \
      "r + q\n    " \
      "else\n      r\n    end\n  else\n    0\n  end\nend\n" \
      "def main: Int\n  f(Circle(1), Circle(2)) * 10 + f(Circle(4), Empty)\nend\n", 34
    ],
    "string payload and interpolation" => [
      "enum Msg\n  Text(String)\n  Quit\nend\ndef main: Int\n  m = Text(\"日本\")\n  case m\n  in Text(s)\n    " \
      "bytesize(\"\#{s}!\")\n  in Quit\n    0\n  end\nend\n", 7
    ],
    "array payload" => [
      "enum Tree\n  Leaf(Array[Int])\n  Pair(Tree, Tree)\nend\ndef total(t: Tree): Int\n  case t\n  in Leaf(xs)\n    " \
      "xs[0] + xs[1]\n  in Pair(a, b)\n    total(a) + total(b)\n  end\nend\n" \
      "def main: Int\n  total(Pair(Leaf([1, 2]), Leaf([10, 20])))\nend\n", 33
    ],
    "arguments evaluate left to right" => [
      "#{SHAPE}def id(n: Int): Int\n  n\nend\ndef main: Int\n  case Rect(id(2), id(3))\n  " \
      "in Rect(a, b)\n    a * 10 + b\n  " \
      "else\n    0\n  end\nend\n", 23
    ]
  }.freeze

  TRAPS = {
    "division in payload" => "#{SHAPE}#{AREA}def main: Int\n  area(Circle(1 / 0))\nend\n",
    "first trap wins in payload order" => "#{SHAPE}#{AREA}def main: Int\n  area(Rect(1 % 0, 2 / 0))\nend\n",
    "trap in subject" => "#{SHAPE}def f(n: Int): Shape\n  Circle(10 / n)\nend\n" \
                         "def main: Int\n  case f(0)\n  in Circle(r)\n    r\n  else\n    0\n  end\nend\n",
    "trap in arm body" => "#{SHAPE}def main: Int\n  case Circle(0)\n  in Circle(r)\n    10 / r\n  " \
                          "else\n    0\n  end\nend\n",
    "array index in arm" => "enum E\n  A(Array[Int])\nend\ndef main: Int\n  case A([1])\n  in A(xs)\n    " \
                            "xs[3]\n  end\nend\n"
  }.freeze
end

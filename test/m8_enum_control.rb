# frozen_string_literal: true

require "enum_programs"

# Issue #34 のMIR列挙型経路で使う、case/inの制御・評価順に関する値のプログラム集(M8EnumPrograms::VALUESに合流する)。
# 根拠: ADR 0018(case/inの評価順: 対象は1回、腕は上から、選ばれた腕だけ評価、payloadは左から右)、ADR 0039 第2節。
module M8EnumControl
  SHAPE = EnumPrograms::SHAPE
  AREA = EnumPrograms::AREA
  TICK = "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n"

  # 名前 => [ソース, 期待する値]
  VALUES = {
    "case used as a statement with unit arms" => [
      "#{SHAPE}def main: Int\n  n = 0\n  case Rect(2, 3)\n  in Rect(w, h)\n    n = w * h\n  else\n    n = 0 - 1\n  " \
      "end\n  " \
      "n\nend\n", 6
    ],
    "case inside a while body" => [
      "#{SHAPE}#{AREA}def main: Int\n  i = 0\n  total = 0\n  while i < 4\n    case Rect(i, i + 1)\n    " \
      "in Rect(a, b)\n      " \
      "total = total + area(Rect(a, b))\n    else\n      total = 0\n    end\n    i = i + 1\n  end\n  total\nend\n",
      20
    ],
    "all arms return" => [
      "#{SHAPE}def f(s: Shape): Int\n  case s\n  in Circle(r)\n    return r\n  in Rect(w, h)\n    return w * h\n  " \
      "in Empty\n    return 0\n  end\nend\ndef main: Int\n  f(Circle(7)) * 100 + f(Rect(2, 3)) + f(Empty)\nend\n", 706
    ],
    "unused named binding" => [
      "#{SHAPE}def main: Int\n  case Rect(5, 6)\n  in Rect(w, h)\n    9\n  else\n    0\n  end\nend\n", 9
    ],
    "subject is evaluated once" => [
      "#{TICK}#{SHAPE}def mk(xs: Array[Int]): Shape\n  Circle(tick(xs, 1))\nend\ndef main: Int\n  " \
      "log: Array[Int] = []\n  " \
      "x = case mk(log)\n  in Circle(r)\n    r\n  in Rect(w, h)\n    0\n  else\n    0\n  end\n  log.push(9)\n  " \
      "x * 10 + log[1]\nend\n", 19
    ],
    "constructor arguments evaluate left to right" => [
      "#{TICK}#{SHAPE}def main: Int\n  log: Array[Int] = []\n  s = Rect(tick(log, 1), tick(log, 2))\n  " \
      "case s\n  in Rect(a, b)\n    log[0] * 100 + log[1] * 10 + a + b\n  else\n    0\n  end\nend\n", 123
    ],
    "arm effects only in the chosen arm" => [
      "#{TICK}#{SHAPE}def main: Int\n  log: Array[Int] = []\n  x = case Circle(1)\n  in Circle(r)\n    " \
      "tick(log, 1)\n  " \
      "in Rect(w, h)\n    tick(log, 2)\n  else\n    tick(log, 3)\n  end\n  log.push(100)\n  x * 1000 + log[1]\nend\n",
      1100
    ],
    "struct and enum that contain each other" => [
      "struct Node\n  next: Link\n  n: Int\nend\nenum Link\n  Nil\n  To(Node)\nend\n" \
      "def total(l: Link): Int\n  case l\n  in To(node)\n    node.n + total(node.next)\n  in Nil\n    0\n  end\nend\n" \
      "def main: Int\n  total(To(Node.new(next: To(Node.new(next: Nil, n: 2)), n: 3)))\nend\n", 5
    ]
  }.freeze
end

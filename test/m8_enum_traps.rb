# frozen_string_literal: true

require "enum_programs"

# Issue #34 のMIR列挙型経路で使う、trapするプログラム集(差分テストとgc-stressとoptimizerテストが共有する)。
# 根拠: ADR 0018(評価順: payloadは左から右、最初のtrapが勝つ)、ADR 0039 第2節、CLAUDE.md 第7節(最適化はtrapを保存する)。
module M8EnumTraps
  SHAPE = EnumPrograms::SHAPE
  AREA = EnumPrograms::AREA
  LIST = EnumPrograms::LIST
  TICK = "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n"

  # 名前 => ソース。trap(code・メッセージ・Spanが全経路で一致する)。
  TRAPS = {
    "division by zero in a payload" => "#{SHAPE}#{AREA}def main: Int\n  area(Circle(1 / 0))\nend\n",
    "first failing payload wins" => "#{SHAPE}#{AREA}def main: Int\n  area(Rect(1 % 0, 2 / 0))\nend\n",
    "division by zero in the subject" => "#{SHAPE}def f(n: Int): Shape\n  Circle(10 / n)\nend\n" \
                                         "def main: Int\n  case f(0)\n  in Circle(r)\n    r\n  else\n    0\n  end\n" \
                                         "end\n",
    "division by zero in an arm" => "#{SHAPE}def main: Int\n  case Circle(0)\n  in Circle(r)\n    10 / r\n  " \
                                    "else\n    0\n  end\nend\n",
    "unused division by zero payload still traps" =>
      "#{SHAPE}def main: Int\n  s = Circle(1 / 0)\n  5\nend\n",
    "index trap through an array payload" => "enum E\n  A(Array[Int])\nend\ndef main: Int\n  case A([1])\n  " \
                                             "in A(xs)\n    " \
                                             "xs[3]\n  end\nend\n",
    "trap in the second payload after the first payload's effect" =>
      "#{TICK}#{SHAPE}def main: Int\n  log: Array[Int] = []\n  z = 0\n  s = Rect(tick(log, 1), log[5] + 1 / z)\n  3\n" \
      "end\n",
    "recursion limit with an option argument" =>
      "def down(n: Int, o: Option[Int]): Int\n  if n == 0\n    0\n  else\n    down(n - 1, o)\n  end\nend\n" \
      "def main: Int\n  down(999, Some(1))\nend\n",
    "recursion limit building a list" =>
      "#{LIST}def build(n: Int): List\n  if n == 0\n    Nil\n  else\n    Cons(n, build(n - 1))\n  end\nend\n" \
      "def main: Int\n  sum(build(1500))\nend\n"
  }.freeze
end

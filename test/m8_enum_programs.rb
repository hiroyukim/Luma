# frozen_string_literal: true

require "enum_programs"
require "m8_enum_traps"
require "m8_enum_control"
require "m8_enum_random"

# Issue #34 のMIR列挙型経路で使う、値・trapのプログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0018(列挙型・case/in・評価順・束縛の隠蔽)、ADR 0019(Option/Result)、ADR 0039、compiler_blueprint 6・7節。
# 既存の列挙型プログラム(EnumPrograms::PROGRAMS/TRAPS)も、MIR経路で参照評価器と一致することを確かめる。
module M8EnumPrograms
  SHAPE = EnumPrograms::SHAPE
  AREA = EnumPrograms::AREA
  TICK = "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n"
  LIST = EnumPrograms::LIST
  # Result を返す関数と、Err を値として扱う関数。
  SAFE_DIV = "def safe_div(a: Int, b: Int): Result[Int, String]\n  if b == 0\n    Err(\"div0\")\n  else\n    " \
             "Ok(a / b)\n  end\nend\n"
  FIND = "def find(xs: Array[Int], target: Int): Option[Int]\n  i = 0\n  while i < 3\n    if xs[i] == target\n      " \
         "return Some(i)\n    end\n    i = i + 1\n  end\n  None\nend\n"

  # 名前 => [ソース, 期待する値]
  VALUES = {
    "option some" => [
      "#{FIND}def main: Int\n  case find([5, 6, 7], 6)\n  in Some(i)\n    i + 100\n  in None\n    0\n  end\nend\n", 101
    ],
    "option none" => [
      "#{FIND}def main: Int\n  case find([5, 6, 7], 9)\n  in Some(i)\n    i + 100\n  in None\n    0 - 1\n  end\nend\n" \
      "", -1
    ],
    "result ok" => [
      "#{SAFE_DIV}def main: Int\n  case safe_div(7, 2)\n  in Ok(v)\n    v\n  in Err(e)\n    0\n  end\nend\n", 3
    ],
    "result err with string payload" => [
      "#{SAFE_DIV}def main: Int\n  case safe_div(7, 0)\n  in Ok(v)\n    v\n  in Err(e)\n    bytesize(e)\n  end\nend\n" \
      "", 4
    ],
    "option passed and returned" => [
      "def bump(o: Option[Int]): Option[Int]\n  case o\n  in Some(x)\n    Some(x + 1)\n  in None\n    None\n  end\n" \
      "end\ndef main: Int\n  case bump(bump(Some(3)))\n  in Some(x)\n    x\n  in None\n    0\n  end\nend\n", 5
    ],
    "nested option payload" => [
      "def main: Int\n  o = Some(Some(4))\n  case o\n  in Some(inner)\n    case inner\n    in Some(x)\n      x\n    " \
      "in None\n      1\n    end\n  in None\n    2\n  end\nend\n", 4
    ],
    "result of option" => [
      "def f(n: Int): Result[Option[Int], String]\n  if n > 0\n    Ok(Some(n))\n  else\n    Ok(None)\n  end\nend\n" \
      "def main: Int\n  case f(5)\n  in Ok(o)\n    case o\n    in Some(x)\n      x\n    in None\n      0\n    end\n  " \
      "in Err(e)\n    0 - 1\n  end\nend\n", 5
    ],
    "unit payload and unit arms" => [
      "enum Sig\n  Go(Unit)\n  Stop\nend\ndef main: Int\n  s = Go(())\n  case s\n  in Go(u)\n    7\n  in Stop\n    " \
      "0\n  " \
      "end\nend\n", 7
    ],
    "bool payload" => [
      "enum Flag\n  On(Bool)\n  Off\nend\ndef main: Int\n  case On(true)\n  in On(b)\n    if b\n      " \
      "1\n    else\n      " \
      "2\n    end\n  in Off\n    3\n  end\nend\n", 1
    ],
    "enum as array element" => [
      "#{SHAPE}#{AREA}def main: Int\n  xs = [Circle(1), Rect(2, 3), Empty]\n  xs.push(Rect(1, 1))\n  " \
      "area(xs[0]) + area(xs[1]) + area(xs[2]) + area(xs[3])\nend\n", 10
    ],
    "enum field of a struct" => [
      "#{SHAPE}#{AREA}struct Box\n  s: Shape\n  n: Int\nend\ndef main: Int\n  b = Box.new(s: Rect(2, 5), n: 1)\n  " \
      "area(b.s) + b.n\nend\n", 11
    ],
    "struct payload of an enum" => [
      "struct P\n  x: Int\n  y: Int\nend\nenum W\n  Has(P)\n  No\nend\ndef main: Int\n  " \
      "case Has(P.new(x: 3, y: 4))\n  " \
      "in Has(p)\n    p.x * 10 + p.y\n  in No\n    0\n  end\nend\n", 34
    ],
    "shared enum value" => [
      "#{SHAPE}#{AREA}def main: Int\n  a = Rect(3, 4)\n  b = a\n  area(a) + area(b)\nend\n", 24
    ],
    "enum phi from if" => [
      "#{SHAPE}#{AREA}def pick(c: Bool): Shape\n  if c\n    Circle(1)\n  else\n    Rect(2, 5)\n  end\nend\n" \
      "def main: Int\n  area(pick(true)) * 100 + area(pick(false))\nend\n", 310
    ],
    "enum reassigned in a loop" => [
      "#{LIST}def main: Int\n  l = Nil\n  i = 0\n  while i < 5\n    l = Cons(i, l)\n    i = i + 1\n  end\n  sum(l)\n" \
      "end\n",
      10
    ],
    "recursion over a list" => [
      "#{LIST}def build(n: Int): List\n  if n == 0\n    Nil\n  else\n    Cons(n, build(n - 1))\n  end\nend\n" \
      "def main: Int\n  sum(build(20))\nend\n", 210
    ],
    "binding shadows an outer local of another type" => [
      "enum Msg\n  Text(String)\n  Quit\nend\ndef main: Int\n  s = 5\n  r = case Text(\"abc\")\n  in Text(s)\n    " \
      "bytesize(s)\n  else\n    0\n  end\n  r * 10 + s\nend\n", 35
    ],
    "option with array and string payloads" => [
      "def f(a: Array[Int]): Option[Array[Int]]\n  if a[0] > 0\n    Some(a)\n  else\n    None\n  end\nend\n" \
      "def main: Int\n  case f([4, 5])\n  in Some(xs)\n    xs.push(6)\n    xs[2]\n  in None\n    0\n  end\nend\n", 6
    ],
    "none for an option typed local" => [
      "def main: Int\n  o: Option[Int] = None\n  case o\n  in Some(x)\n    x\n  in None\n    8\n  end\nend\n", 8
    ],
    "case as an expression program" => [
      "case Some(3)\nin Some(x)\n  x + 1\nin None\n  0\nend\n", 4
    ]
  }.merge(M8EnumControl::VALUES).freeze

  TRAPS = M8EnumTraps::TRAPS
  Random = M8EnumRandom
end

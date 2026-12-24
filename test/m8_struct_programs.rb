# frozen_string_literal: true

# Issue #33 のMIR構造体経路で使う、値・trapのプログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0013(構造体の宣言・生成・フィールド参照。不変・公称型・宣言順の評価)、ADR 0035、compiler_blueprint 6・7節。
module M8StructPrograms
  POINT = "struct P\n  x: Int\n  y: Int\nend\n"
  USER = "struct User\n  name: String\n  age: Int\nend\n"
  TEAM = "#{USER}struct Team\n  lead: User\n  size: Int\nend\n".freeze
  BAG = "struct Bag\n  items: Array[Int]\n  tag: String\nend\n"
  TICK = "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n"

  # 名前 => [ソース, 期待する値]
  VALUES = {
    "construct and read" => ["#{POINT}def main: Int\n  p = P.new(x: 3, y: 4)\n  p.x * 10 + p.y\nend\n", 34],
    "string field" => [
      "#{USER}def main: Int\n  u = User.new(name: \"Ada\", age: 30)\n  bytesize(u.name) + u.age\nend\n", 33
    ],
    "nested struct" => [
      "#{TEAM}def older(u: User): User\n  User.new(name: u.name, age: u.age + 1)\nend\n" \
      "def main: Int\n  t = Team.new(lead: older(User.new(name: \"Ada\", age: 30)), size: 2)\n  " \
      "t.lead.age + t.size + bytesize(t.lead.name)\nend\n", 36
    ],
    "bool and unit fields" => [
      "struct F\n  b: Bool\n  u: Unit\n  n: Int\nend\ndef main: Int\n  f = F.new(b: true, u: (), n: 7)\n  " \
      "if f.b\n    f.n\n  else\n    0\n  end\nend\n", 7
    ],
    "struct shared by two names" => [
      "#{POINT}def main: Int\n  a = P.new(x: 5, y: 6)\n  b = a\n  a.x * 10 + b.y\nend\n", 56
    ],
    "struct returned from a function" => [
      "#{POINT}def make(n: Int): P\n  P.new(x: n, y: n * n)\nend\ndef main: Int\n  m = make(5)\n  m.x + m.y\nend\n", 30
    ],
    "struct through recursion" => [
      "#{POINT}def go(n: Int, p: P): Int\n  if n == 0\n    p.x\n  else\n    " \
      "go(n - 1, P.new(x: p.x + n, y: p.y))\n  end\nend\ndef main: Int\n  go(10, P.new(x: 0, y: 0))\nend\n", 55
    ],
    "struct phi from if" => [
      "#{POINT}def pick(c: Bool): P\n  if c\n    P.new(x: 1, y: 2)\n  else\n    P.new(x: 3, y: 4)\n  end\nend\n" \
      "def main: Int\n  pick(true).y * 10 + pick(false).x\nend\n", 23
    ],
    "struct reassigned in a loop" => [
      "#{POINT}def main: Int\n  p = P.new(x: 0, y: 1)\n  i = 0\n  while i < 5\n    " \
      "p = P.new(x: p.x + p.y, y: p.y * 2)\n    i = i + 1\n  end\n  p.x * 100 + p.y\nend\n", 3_132
    ],
    "array field is shared and mutable" => [
      "#{BAG}def main: Int\n  b = Bag.new(items: [1, 2, 3], tag: \"t\")\n  c = b\n  c.items.push(4)\n  " \
      "b.items[3] + bytesize(b.tag)\nend\n", 5
    ],
    "array of structs" => [
      "#{POINT}def main: Int\n  ps = [P.new(x: 1, y: 2), P.new(x: 3, y: 4)]\n  ps.push(P.new(x: 5, y: 6))\n  " \
      "ps[1].y + ps[0].x + ps[2].y\nend\n", 11
    ],
    "struct field of a struct array element" => [
      "#{TEAM}def main: Int\n  ts = [Team.new(lead: User.new(name: \"ab\", age: 9), size: 1)]\n  " \
      "ts[0].lead.age * 10 + bytesize(ts[0].lead.name)\nend\n", 92
    ],
    "field initializer order" => [
      "#{TICK}#{POINT}def main: Int\n  log: Array[Int] = []\n  p = P.new(x: tick(log, 1), y: tick(log, 2))\n  " \
      "log[0] * 100 + log[1] * 10 + p.x + p.y\nend\n", 123
    ],
    "nested initializer order" => [
      "#{TICK}struct W\n  a: P\n  b: Int\nend\n#{POINT}def main: Int\n  log: Array[Int] = []\n  " \
      "w = W.new(a: P.new(x: tick(log, 1), y: tick(log, 2)), b: tick(log, 3))\n  " \
      "log[0] * 100 + log[1] * 10 + log[2] + w.b * 0\nend\n", 123
    ],
    "unused field read" => ["#{POINT}def main: Int\n  p = P.new(x: 1, y: 2)\n  z = p.y\n  p.x\nend\n", 1],
    "empty struct" => ["struct E\nend\ndef main: Int\n  e = E.new()\n  4\nend\n", 4]
  }.freeze

  # 名前 => ソース。trap(code・メッセージ・Spanが全経路で一致する)。
  TRAPS = {
    "division by zero in a field initializer" =>
      "#{POINT}def main: Int\n  z = 0\n  p = P.new(x: 1, y: 2 / z)\n  p.x\nend\n",
    "division by zero by a field value" =>
      "#{POINT}def main: Int\n  p = P.new(x: 1, y: 0)\n  p.x / p.y\nend\n",
    "unused division by zero field still traps" =>
      "#{POINT}def main: Int\n  p = P.new(x: 1, y: 0)\n  q = 5 / p.y\n  p.x\nend\n",
    "index trap through an array field" =>
      "#{BAG}def main: Int\n  b = Bag.new(items: [1], tag: \"t\")\n  b.items[3]\nend\n",
    "trap in a callee with a struct argument" =>
      "#{POINT}def f(p: P): Int\n  p.x / p.y\nend\ndef main: Int\n  f(P.new(x: 1, y: 0))\nend\n",
    "trap in the second field after the first field's effect" =>
      "#{TICK}#{POINT}def main: Int\n  log: Array[Int] = []\n  z = 0\n  " \
      "p = P.new(x: tick(log, 1), y: log[5] + 1 / z)\n  p.x\nend\n",
    "recursion limit with a struct argument" =>
      "#{POINT}def down(n: Int, p: P): Int\n  if n == 0\n    p.x\n  else\n    down(n - 1, p)\n  end\nend\n" \
      "def main: Int\n  down(999, P.new(x: 1, y: 2))\nend\n"
  }.freeze

  # 固定seedのランダムな構造体プログラム(差分テスト用)。ループは必ず終わり、除算は0で割ることがある。
  module Random
    module_function

    def program(rng)
      body = Array.new(rng.rand(1..3)) { statement(rng) }.join
      init = "P.new(x: #{int(rng, 1, fields: false)}, y: #{int(rng, 1, fields: false)})"
      "#{POINT}def main: Int\n  a = #{rng.rand(0..3)}\n  b = #{rng.rand(0..2)}\n  i = 0\n  p = #{init}\n  q = p\n  " \
        "while i < #{rng.rand(0..4)}\n#{body}    i = i + 1\n  end\n  p.x + q.y + #{int(rng, 2)}\nend\n"
    end

    def statement(rng)
      case rng.rand(5)
      when 0 then "    p = P.new(x: #{int(rng, 2)}, y: #{int(rng, 1)})\n"
      when 1 then "    q = p\n"
      when 2 then "    a = p.x + q.y\n"
      when 3 then "    b = #{int(rng, 2)}\n"
      else "    p = P.new(x: q.y, y: p.x)\n"
      end
    end

    # fields が偽なら、まだ定義していない p・q のフィールドを使わない(最初の p の初期化用)。
    def int(rng, depth, fields: true)
      leaves = [rng.rand(0..4).to_s, "a", "b", "i"]
      leaves.push("p.x", "p.y", "q.x") if fields
      return leaves.sample(random: rng) if depth.zero? || rng.rand < 0.3

      op = %w[+ - * / %].sample(random: rng)
      "(#{int(rng, depth - 1, fields: fields)} #{op} #{int(rng, depth - 1, fields: fields)})"
    end
  end
end

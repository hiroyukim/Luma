# frozen_string_literal: true

# Issue #52 の Map の値のプログラム集。根拠: ADR 0058 決定2、ADR 0061。実行できるソースにするには MapPrograms.source を使う。
module MapValuePrograms
  # 名前 => [main の本体, 期待する値]。source(本体) で実行できるソースにする。
  VALUES = {
    "empty map has len zero" => ["m = Map[Int, Int]()\nm.len()\n", 0],
    "set then get" => [
      "m = Map[Int, Int]()\nm.set(1, 10)\nm.set(2, 20)\nget_or(m, 1, -1) * 100 + get_or(m, 2, -1)\n", 1020
    ],
    "get of a missing key is None, not a trap" => ["m = Map[Int, Int]()\nget_or(m, 7, -5)\n", -5],
    "overwrite keeps the position and updates the value" => [
      "m = Map[Int, Int]()\nm.set(1, 10)\nm.set(2, 20)\nm.set(3, 30)\nm.set(1, 99)\nks = m.keys()\n" \
      "(ks[0] * 100 + ks[1] * 10 + ks[2]) * 1000 + get_or(m, 1, 0)\n", 123_099
    ],
    "len counts keys, not sets" => ["m = Map[Int, Int]()\nm.set(4, 1)\nm.set(4, 2)\nm.set(4, 3)\nm.len()\n", 1],
    "remove returns true then false" => [
      "m = Map[Int, Int]()\nm.set(1, 5)\na = b2i(m.remove(1))\nb = b2i(m.remove(1))\nc = b2i(m.remove(9))\n" \
      "a * 100 + b * 10 + c + m.len() * 1000\n", 100
    ],
    "remove then reinsert goes to the end" => [
      "m = Map[Int, Int]()\nm.set(1, 10)\nm.set(2, 20)\nm.set(3, 30)\nm.remove(1)\nm.set(1, 5)\nks = m.keys()\n" \
      "(ks[0] * 100 + ks[1] * 10 + ks[2]) * 10 + get_or(m, 1, 0)\n", 2315
    ],
    "removing a middle key keeps the others in order" => [
      "m = Map[Int, Int]()\nm.set(1, 0)\nm.set(2, 0)\nm.set(3, 0)\nm.set(4, 0)\nm.remove(2)\nks = m.keys()\n" \
      "ks[0] * 100 + ks[1] * 10 + ks[2]\n", 134
    ],
    "has reflects set and remove" => [
      "m = Map[Int, Int]()\nm.set(4, 0)\na = b2i(m.has(4))\nb = b2i(m.has(5))\nm.remove(4)\nc = b2i(m.has(4))\n" \
      "a * 100 + b * 10 + c\n", 100
    ],
    "string keys are compared by content" => [
      "m = Map[String, Int]()\nm.set(label(1), 10)\nm.set(label(2), 20)\nm.set(label(1), 11)\n" \
      "m.len() * 1000 + get_s(m, label(1), 0) * 10 + b2i(m.has(\"k2\"))\n", 2111
    ],
    "string keys keep insertion order" => [
      "m = Map[String, Int]()\nm.set(\"b\", 1)\nm.set(\"a\", 2)\nm.set(\"c\", 3)\nm.set(\"a\", 2)\nks = m.keys()\n" \
      "get_s(m, ks[0], 0) * 100 + get_s(m, ks[1], 0) * 10 + get_s(m, ks[2], 0)\n", 123
    ],
    "empty string is a valid key" => [
      "m = Map[String, Int]()\nm.set(\"\", 7)\nget_s(m, \"\", 0) * 10 + m.len()\n", 71
    ],
    "bool keys" => [
      "m = Map[Bool, Int]()\nm.set(true, 1)\nm.set(false, 2)\nm.set(true, 3)\nks = m.keys()\n" \
      "get_b(m, true, 0) * 1000 + b2i(ks[0]) * 100 + b2i(ks[1]) * 10 + m.len()\n", 3102
    ],
    "negative and big int keys" => [
      "m = Map[Int, Int]()\nm.set(-1, 1)\nm.set(100000000000000000000, 2)\nm.set(0 - 1, 3)\n" \
      "m.len() * 100 + get_or(m, -1, 0) * 10 + get_or(m, 100000000000000000000, 0)\n", 232
    ],
    "values may be arrays and arrays are shared" => [
      "m = Map[Int, Array[Int]]()\nm.set(1, [1, 2])\ncase m.get(1)\nin Some(xs)\n  xs.push(3)\nin None\n  ()\nend\n" \
      "case m.get(1)\nin Some(ys)\n  ys.len() * 10 + ys[2]\nin None\n  -1\nend\n", 33
    ],
    "values may be maps and inner maps are shared" => [
      "outer = Map[String, Map[Int, Int]]()\ninner = Map[Int, Int]()\ninner.set(1, 5)\nouter.set(\"a\", inner)\n" \
      "inner.set(2, 6)\ncase outer.get(\"a\")\nin Some(i)\n  i.len() * 10 + get_or(i, 2, 0)\nin None\n  -1\nend\n", 26
    ],
    "values may be structs" => [
      "m = Map[Int, Pt]()\nm.set(1, Pt.new(x: 3, y: 4))\ncase m.get(1)\nin Some(p)\n  p.x * 10 + p.y\n" \
      "in None\n  -1\nend\n", 34
    ],
    "maps are shared by reference" => [
      "m = Map[Int, Int]()\nfill(m, 4)\nm.len() * 10 + get_or(m, 3, 0)\n", 49
    ],
    "keys returns a fresh array" => [
      "m = Map[Int, Int]()\nm.set(1, 0)\nm.set(2, 0)\nks = m.keys()\nks.push(99)\nks.set(0, 77)\n" \
      "m.len() * 100 + m.keys()[0] + ks.len() * 1000\n", 3201
    ],
    "a map can be returned and used" => ["make(3).len() * 10 + get_or(make(3), 2, 0)\n", 36],
    "a map can be a struct field" => [
      "b = Box.new(m: make(2))\nb.m.set(9, 9)\nb.m.len()\n", 3
    ],
    "receiver, key and value evaluate left to right" => [
      "log = [0]\nm = Map[Int, Int]()\nm.set(tick(log, 1), tick(log, 2))\n" \
      "log[1] * 100 + log[2] * 10 + get_or(m, 1, 0)\n", 122
    ],
    "remove and has on an empty map" => [
      "m = Map[Int, Int]()\nb2i(m.remove(1)) * 10 + b2i(m.has(1)) + m.len()\n", 0
    ],
    "reinserted key after many removals" => [
      "m = Map[Int, Int]()\ni = 0\nwhile i < 6\n  m.set(i, i)\n  i = i + 1\nend\n" \
      "m.remove(0)\nm.remove(2)\nm.remove(4)\nm.set(0, 0)\nm.set(4, 4)\nks = m.keys()\n" \
      "ks[0] * 10000 + ks[1] * 1000 + ks[2] * 100 + ks[3] * 10 + ks[4]\n", 13_504
    ]
  }.freeze
end

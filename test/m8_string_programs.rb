# frozen_string_literal: true

# Issue #31 のMIR文字列経路で使う、値・trapのプログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0012(文字列・補間・組込み)、ADR 0030、compiler_blueprint 6・7節。
module M8StringPrograms
  # 名前 => [ソース, 期待する値]
  VALUES = {
    "string literal expression" => ["\"hello\"", "hello"],
    "interpolation of immediates" => ["\"a\#{1 + 2}b\#{true}c\#{()}\"", "a3btruec()"],
    "empty string" => ["bytesize(\"\")", 0],
    "bytesize vs scalar_count" => [
      "def main: Int\n  s = \"こんにちは\"\n  bytesize(s) * 100 + scalar_count(s)\nend\n", 1505
    ],
    "string parameter and return" => [
      "def greet(name: String): String\n  \"hello, \#{name}!\"\nend\n" \
      "def main: Int\n  s = greet(\"世界\")\n  bytesize(s) + scalar_count(s)\nend\n", 24
    ],
    "string phi from if" => [
      "def pick(b: Bool): String\n  if b\n    \"yes\"\n  else\n    \"no!!\"\n  end\nend\n" \
      "def main: Int\n  bytesize(pick(true)) * 10 + bytesize(pick(false))\nend\n", 34
    ],
    "string accumulated in a loop" => [
      "def main: Int\n  s = \"\"\n  i = 0\n  while i < 5\n    s = \"\#{s}x\#{i}\"\n    i = i + 1\n  end\n  " \
      "bytesize(s)\nend\n", 10
    ],
    "nested interpolation" => [
      "def main: Int\n  a = \"b\"\n  bytesize(\"<\#{\"[\#{a}]\"}>\")\nend\n", 5
    ],
    "string through recursion" => [
      "def rep(n: Int, s: String): String\n  if n == 0\n    s\n  else\n    rep(n - 1, \"\#{s}ab\")\n  end\nend\n" \
      "def main: Int\n  scalar_count(rep(20, \"\"))\nend\n", 40
    ],
    "string value expression with call" => [
      "def f(x: Int): String\n  \"v=\#{x * 2}\"\nend\ndef main: Int\n  bytesize(f(21))\nend\n", 4
    ],
    "unit-typed string statement" => [
      "def main: Int\n  s = \"unused\"\n  t = \"\#{s}!\"\n  7\nend\n", 7
    ]
  }.freeze

  # 名前 => ソース。trap(code・メッセージ・Spanが全経路で一致する)。
  TRAPS = {
    "division by zero inside interpolation" => "def main: Int\n  z = 0\n  bytesize(\"a\#{1 / z}b\")\nend\n",
    "trap after string allocation" =>
      "def main: Int\n  s = \"abc\"\n  t = \"\#{s}d\"\n  bytesize(t) / (bytesize(s) - 3)\nend\n",
    "recursion limit with string argument" =>
      "def down(n: Int, s: String): Int\n  if n == 0\n    bytesize(s)\n  else\n    down(n - 1, s)\n  end\nend\n" \
      "def main: Int\n  down(999, \"x\")\nend\n"
  }.freeze

  # 固定seedのランダムな文字列プログラム(差分テスト用)。ループは必ず終わり、除算は0で割ることがある(trapも比べる)。
  module Random
    module_function

    TEXTS = ["ab", "é", "世界", "", "x y", "a#b"].freeze

    def program(rng)
      body = Array.new(rng.rand(1..3)) { statement(rng) }.join
      "def main: Int\n  a = #{rng.rand(0..3)}\n  b = #{rng.rand(0..2)}\n  " \
        "s = \"#{TEXTS.sample(random: rng)}\"\n  i = 0\n  " \
        "while i < #{rng.rand(0..4)}\n#{body}    i = i + 1\n  end\n  bytesize(s) + scalar_count(s)\nend\n"
    end

    def statement(rng)
      case rng.rand(3)
      when 0 then "    s = \"#{piece(rng)}#{piece(rng)}\"\n"
      when 1 then "    t = \"#{piece(rng)}\"\n    s = t\n"
      else
        "    s = if #{int(rng, 1)} < #{int(rng, 1)}\n      \"#{piece(rng)}\"\n    else\n      " \
        "\"#{TEXTS.sample(random: rng)}\"\n    end\n"
      end
    end

    # 補間の部分(`s` は直前の文字列)か、テキスト。
    def piece(rng)
      case rng.rand(4)
      when 0 then "\#{s}"
      when 1 then "\#{#{int(rng, 2)}}"
      when 2 then "\#{#{rng.rand < 0.5}}"
      else TEXTS.sample(random: rng)
      end
    end

    def int(rng, depth)
      return [rng.rand(0..4).to_s, "a", "b", "i"].sample(random: rng) if depth.zero? || rng.rand < 0.3

      "(#{int(rng, depth - 1)} #{%w[+ - * / %].sample(random: rng)} #{int(rng, depth - 1)})"
    end
  end
end

# frozen_string_literal: true

# M8 #27 の差分テストで使う、手書きのプログラムと、固定seedのランダムプログラム生成器。
module SSAPrograms
  # [期待値(nilなら比較しない), ソース]。phiの並列コピー・失われたコピー・入れ子・再帰・早期return。
  VALUES = {
    "swap in loop (parallel copy)" => [21, <<~LUMA],
      def main: Int
        a = 1
        b = 2
        i = 0
        while i < 3
          t = a
          a = b
          b = t
          i = i + 1
        end
        a * 10 + b
      end
    LUMA
    "lost copy" => [34, <<~LUMA],
      def main: Int
        i = 0
        last = 0
        while i < 4
          last = i
          i = i + 1
        end
        last * 10 + i
      end
    LUMA
    "nested loops and conditionals" => [nil, <<~LUMA],
      def main: Int
        s = 0
        i = 0
        while i < 4
          j = 0
          while j < 3
            if (i + j) % 2 == 0
              s = s + i * j
            else
              s = s - 1
            end
            j = j + 1
          end
          i = i + 1
        end
        s
      end
    LUMA
    "recursion" => [144, <<~LUMA],
      def fib(n: Int): Int
        if n < 2
          n
        else
          fib(n - 1) + fib(n - 2)
        end
      end
      def main: Int
        fib(12)
      end
    LUMA
    "early return in loop" => [8, <<~LUMA]
      def find(n: Int): Int
        i = 0
        while i < 100
          if i * i > n
            return i
          end
          i = i + 1
        end
        0 - 1
      end
      def main: Int
        find(50)
      end
    LUMA
  }.freeze

  TRAPS = {
    "trap inside loop" => <<~LUMA,
      def main: Int
        i = 0
        s = 0
        while i < 5
          s = s + 100 / (3 - i)
          i = i + 1
        end
        s
      end
    LUMA
    "recursion limit" => <<~LUMA
      def down(n: Int): Int
        if n == 0
          0
        else
          down(n - 1)
        end
      end
      def main: Int
        down(999)
      end
    LUMA
  }.freeze

  # 以下は固定seedのランダム生成器(Random を引数に取る)。
  module Random
    module_function

    def straight_line(rng)
      "def main: Int\n  a = #{rng.rand(0..4)}\n  b = #{rng.rand(0..4)}\n  c = #{int(rng, 3)}\n  " \
        "if #{bool(rng, 3)}\n    #{int(rng, 3)} + c\n  else\n    #{int(rng, 3)}\n  end\nend\n"
    end

    # 必ず終わるループ(iは毎回増える)。本体の文は、代入・入れ替え・if/else のランダムな並び。
    def loop_program(rng)
      body = Array.new(rng.rand(1..4)) { statement(rng) }.join
      "def main: Int\n  a = #{rng.rand(0..4)}\n  b = #{rng.rand(0..4)}\n  i = 0\n  s = 0\n  " \
        "while i < #{rng.rand(0..5)}\n#{body}    i = i + 1\n  end\n  s + a - b\nend\n"
    end

    def statement(rng)
      case rng.rand(5)
      when 0 then "    s = s + #{int(rng, 2)}\n"
      when 1 then "    a = #{int(rng, 2)}\n"
      when 2 then "    t = a\n    a = b\n    b = t\n"
      when 3 then "    if #{bool(rng, 2)}\n      b = #{int(rng, 2)}\n    end\n"
      else "    if #{bool(rng, 2)}\n      a = #{int(rng, 1)}\n    else\n      s = s + #{int(rng, 1)}\n    end\n"
      end
    end

    def int(rng, depth)
      return [rng.rand(0..4).to_s, "a", "b"].sample(random: rng) if depth.zero? || rng.rand < 0.25

      "(#{int(rng, depth - 1)} #{%w[+ - * / %].sample(random: rng)} #{int(rng, depth - 1)})"
    end

    def bool(rng, depth)
      return %w[true false].sample(random: rng) if depth.zero? || rng.rand < 0.15

      if rng.rand < 0.5
        "(#{bool(rng, depth - 1)}) #{%w[&& ||].sample(random: rng)} (#{bool(rng, depth - 1)})"
      else
        "#{int(rng, depth - 1)} #{%w[< <= > >= == !=].sample(random: rng)} #{int(rng, depth - 1)}"
      end
    end
  end
end

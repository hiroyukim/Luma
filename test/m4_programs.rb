# frozen_string_literal: true

# 差分テスト用の対象言語プログラム。M4Programs::VALUES は名前 => [ソース, 期待値]、
# M4TrapPrograms::TRAPS は trapする名前 => ソース。
module M4Programs
  FIB = <<~LUMA
    def fib(n: Int): Int
      if n < 2
        n
      else
        fib(n - 1) + fib(n - 2)
      end
    end
  LUMA

  VALUES = {
    "fib" => ["#{FIB}def main: Int\n  fib(15)\nend\n", 610],
    "fact" => [<<~LUMA, 15_511_210_043_330_985_984_000_000],
      def fact(n: Int): Int
        if n <= 1
          1
        else
          n * fact(n - 1)
        end
      end
      def main: Int
        fact(25)
      end
    LUMA
    "short circuit and skips rhs" => ["def main: Int\n  if false && (1 / 0 == 0)\n    1\n  else\n    2\n  end\nend\n",
                                      2],
    "short circuit or skips rhs" => ["def main: Int\n  if true || (1 / 0 == 0)\n    1\n  else\n    2\n  end\nend\n", 1],
    "if as value" => ["def main: Int\n  x = if 1 < 2\n    10\n  else\n    20\n  end\n  x + 1\nend\n", 11],
    "truncating division" => ["def main: Int\n  (0 - 7) / 2 + (0 - 7) % 2\nend\n", -4],
    "bool variable and unit call" => [<<~LUMA, 9],
      def noop: Unit
        ()
      end
      def main: Int
        ok = 3 > 2
        noop()
        if ok
          9
        else
          0
        end
      end
    LUMA
    "expression mode" => ["1 + 2 * 3 < 8", true]
  }.freeze
end

module M4ControlPrograms
  VALUES = {
    "gcd while" => [<<~LUMA, 6],
      def gcd(a: Int, b: Int): Int
        while b != 0
          t = b
          b = a % b
          a = t
        end
        a
      end
      def main: Int
        gcd(48, 18)
      end
    LUMA
    "sum while" => [<<~LUMA, 55],
      def main: Int
        i = 1
        s = 0
        while i <= 10
          s = s + i
          i = i + 1
        end
        s
      end
    LUMA
    "early return" => [<<~LUMA, 8],
      def f(limit: Int): Int
        i = 0
        while true
          i = i + 1
          if i * i > limit
            return i
          end
        end
        0
      end
      def main: Int
        f(50)
      end
    LUMA
    "mutual recursion" => [<<~LUMA, 1]
      def even(n: Int): Bool
        if n == 0
          true
        else
          odd(n - 1)
        end
      end
      def odd(n: Int): Bool
        if n == 0
          false
        else
          even(n - 1)
        end
      end
      def main: Int
        if even(10)
          1
        else
          0
        end
      end
    LUMA
  }.freeze
end

module M4TrapPrograms
  TRAPS = {
    "div in main" => "def main: Int\n  x = 0\n  10 / x\nend\n",
    "rem in function" => "def f(d: Int): Int\n  7 % d\nend\ndef main: Int\n  f(0)\nend\n",
    "trap in loop" => <<~LUMA,
      def main: Int
        i = 0
        while i < 5
          x = 10 / (3 - i)
          i = i + 1
        end
        i
      end
    LUMA
    "trap in recursion" => <<~LUMA,
      def f(n: Int): Int
        if n == 0
          1 / n
        else
          f(n - 1)
        end
      end
      def main: Int
        f(5)
      end
    LUMA
    "left operand first" => "def main: Int\n  (1 / 0) + (2 % 0)\nend\n",
    "argument order" => "def f(a: Int, b: Int): Int\n  a\nend\ndef main: Int\n  f(1 / 0, 2 / 0)\nend\n",
    "short circuit rhs evaluated" => "def main: Int\n  if true && (1 / 0 == 0)\n    1\n  else\n    2\n  end\nend\n",
    "unbounded recursion R002" => "def f(n: Int): Int\n  f(n + 1)\nend\ndef main: Int\n  f(0)\nend\n",
    "mutual recursion R002" => <<~LUMA,
      def a(n: Int): Int
        b(n)
      end
      def b(n: Int): Int
        a(n)
      end
      def main: Int
        a(0)
      end
    LUMA
    "expression mode trap" => "1 + 10 / (5 - 5)"
  }.freeze
end

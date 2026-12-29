# frozen_string_literal: true

require "m8_helpers"
require "enum_helpers"
require "json"

# ジェネリックな構造体 `struct Name[T]`(Issue #92、ADR 0130)のテストで共有するソースと補助。
module GenericStructHelpers # rubocop:disable Metrics/ModuleLength -- 差分テストの入力(プログラムの表)
  include M8Helpers
  include EnumHelpers

  PAIR = <<~LUMA
    struct Pair[A, B]
      first: A
      second: B
    end
  LUMA

  BOX = <<~LUMA
    struct Box[T]
      items: Array[T]
      size: Int
    end
  LUMA

  SWAP = <<~LUMA
    def swap[A, B](p: Pair[A, B]): Pair[B, A]
      Pair[B, A].new(first: p.second, second: p.first)
    end
  LUMA

  def with_pair(body) = "#{PAIR}#{main_of(body)}"

  # 値を返すプログラム(名前 => [全文, 期待する値])。
  VALUE_PROGRAMS = {
    "int and string fields" => [PAIR + <<~LUMA, 42],
      def main: Int
        p = Pair[Int, String].new(first: 4, second: "ab")
        p.first * 10 + bytesize(p.second)
      end
    LUMA
    "swap through a generic function" => [PAIR + SWAP + <<~LUMA, 37],
      def main: Int
        s = swap[Int, String](Pair[Int, String].new(first: 7, second: "abc"))
        bytesize(s.first) * 10 + s.second
      end
    LUMA
    "nested instance" => [PAIR + <<~LUMA, 3],
      def main: Int
        inner = Pair[Int, Bool].new(first: 2, second: true)
        q = Pair[Int, Pair[Int, Bool]].new(first: 1, second: inner)
        if q.second.second
          q.first + q.second.first
        else
          0
        end
      end
    LUMA
    "two instances of one template" => [PAIR + <<~LUMA, 10],
      def main: Int
        a = Pair[Int, Int].new(first: 1, second: 2)
        b = Pair[String, Int].new(first: "xyz", second: 5)
        a.second + bytesize(b.first) + b.second
      end
    LUMA
    "array field of the type parameter" => [BOX + <<~LUMA, 53],
      def main: Int
        b = Box[Int].new(items: [3, 4, 5], size: 3)
        b.items[2] * 10 + b.size
      end
    LUMA
    "instance as a parameter and a return type" => [PAIR + <<~LUMA, 15],
      def mk(n: Int): Pair[Int, Int]
        Pair[Int, Int].new(first: n, second: n * 2)
      end
      def sum(p: Pair[Int, Int]): Int
        p.first + p.second
      end
      def main: Int
        sum(mk(5))
      end
    LUMA
    "generic struct in an array" => [PAIR + <<~LUMA, 5],
      def main: Int
        xs: Array[Pair[Int, Int]] = []
        xs.push(Pair[Int, Int].new(first: 1, second: 2))
        xs.push(Pair[Int, Int].new(first: 3, second: 4))
        xs[0].first + xs[1].second
      end
    LUMA
    "option of a generic struct" => [PAIR + <<~LUMA, 5]
      def main: Int
        o = Some(Pair[Int, Int].new(first: 6, second: 1))
        case o
        in Some(p)
          p.first - p.second
        in None
          0
        end
      end
    LUMA
  }.freeze

  PAIR_NEW = "Pair[Int, Int].new(first: 1, second: 2)"
  MIXED_NEW = "Pair[Int, String].new(first: 1, second: \"a\")"

  # 診断になる入力(名前 => [main の本体、code、Span が覆う本文])。USER と PAIR の後ろに置く。
  ERRORS = {
    "too few type arguments in new" => ["Pair[Int].new(first: 1, second: 2)\n0", "LUMA-T024",
                                        "Pair[Int].new(first: 1, second: 2)"],
    "too many type arguments in a type" => ["p: Pair[Int, Int, Int] = #{PAIR_NEW}\n0", "LUMA-T024",
                                            "Pair[Int, Int, Int]"],
    "missing type arguments in a type" => ["p: Pair = #{PAIR_NEW}\n0", "LUMA-T024", "Pair"],
    "missing type arguments in new" => ["Pair.new(first: 1, second: 2)\n0", "LUMA-T024",
                                        "Pair.new(first: 1, second: 2)"],
    "field type mismatch" => ["Pair[Int, String].new(first: 1, second: 2)\n0", "LUMA-T001", "2"],
    "declared type mismatch between instances" => ["p: Pair[Int, Int] = #{MIXED_NEW}\n0", "LUMA-T001", MIXED_NEW],
    "undefined type argument" => ["Pair[Int, Nope].new(first: 1, second: 2)\n0", "LUMA-T002", "Nope"],
    "type arguments on a plain struct" => ["u: User[Int] = User.new(name: \"a\", age: 1)\n0", "LUMA-T024", "User[Int]"]
  }.freeze
end

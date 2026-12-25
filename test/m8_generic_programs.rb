# frozen_string_literal: true

require "generic_programs"

# Issue #41(ジェネリクス=単相化結果のMIR化)のテストで共有するソースと期待値。根拠: compiler_blueprint 6節・12節 M8、
# ADR 0022(単相化・実体名 `f[Int]`・上限)、ADR 0039 第18項、ADR 0044。値は手計算した期待値(実装の出力をなぞらない)。
module M8GenericPrograms
  ID = "def id[T](x: T): T\n  x\nend\n"
  FIRST = "def first[A, B](a: A, b: B): A\n  a\nend\n"
  OPTS = <<~LUMA
    def wrap[T](x: T): Option[T]
      Some(x)
    end
    def unwrap_or[T](o: Option[T], fallback: T): T
      case o
      in Some(v)
        v
      in None
        fallback
      end
    end
    def none_of[T]: Option[T]
      None
    end
  LUMA
  BOX = <<~LUMA
    enum Box[T]
      Full(T)
      Empty
    end
    def unbox[T](b: Box[T], d: T): T
      case b
      in Full(v)
        v
      in Empty
        d
      end
    end
  LUMA
  PAIR = "enum Pair[A, B]\n  Both(A, B)\n  Neither\nend\n"
  RELAY = "def relay[T](x: T): T\n  id[T](x)\nend\n"
  PUSH2 = "def push_twice[T](xs: Array[T], x: T): Unit\n  xs.push(x)\n  xs.push(x)\nend\n"
  COUNT = <<~LUMA
    def count[T](x: T, n: Int): Int
      if n == 0
        0
      else
        1 + count[T](x, n - 1)
      end
    end
  LUMA
  USER = "struct User\n  age: Int\nend\n"

  def self.main(*lines) = GenericPrograms.main(*lines)

  # 名前 => [ソース, 期待値]
  VALUES = {
    "identity Int" => [ID + main("id[Int](3)"), 3],
    "identity Bool picks a branch" => [ID + main("if id[Bool](true)\n    5\n  else\n    6\n  end"), 5],
    "identity String" => [ID + main("bytesize(id[String](\"héllo\"))"), 6],
    "two instances of one function" => [ID + main("id[Int](4) + bytesize(id[String](\"ab\"))"), 6],
    "two type parameters" => [FIRST + main("first[Int, Bool](7, false)"), 7],
    "type parameters swap roles" => [FIRST + main("bytesize(first[String, Int](\"abc\", 1))"), 3],
    "Option instances" => [OPTS + main("unwrap_or[Int](wrap[Int](5), 9) * 10 + unwrap_or[Int](None, 9)"), 59],
    "None typed from the return type" => [OPTS + main("unwrap_or[Int](none_of[Int](), 8)"), 8],
    "generic calls generic" => [ID + RELAY + main("relay[Int](12)"), 12],
    "generic over arrays" => [PUSH2 + main("xs: Array[Int] = []", "push_twice[Int](xs, 4)", "xs[0] + xs[1]"), 8],
    "generic over string arrays" =>
      [PUSH2 + main("xs: Array[String] = []", "push_twice[String](xs, \"ab\")",
                    "bytesize(xs[0]) + bytesize(xs[1])"), 4],
    "nested type argument" => [ID + main("id[Array[Int]]([1, 2, 3])[2]"), 3],
    "generic over a struct" => [USER + ID + main("u = id[User](User.new(age: 31))", "u.age"), 31],
    "generic recursion with its own parameter" => [COUNT + main("count[Int](1, 5) + count[String](\"a\", 3)"), 8],
    "user generic enum, full" => [BOX + main("unbox[Int](Full(4), 0)"), 4],
    "user generic enum, empty" => [BOX + main("unbox[Int](Empty, 7)"), 7],
    "user generic enum with two instances" =>
      [BOX + main("unbox[Int](Full(4), 0) + bytesize(unbox[String](Full(\"abc\"), \"\"))"), 7],
    "user generic enum local and case" =>
      [BOX + main("b: Box[Int] = Full(9)", "case b\nin Full(v)\n  v + 1\nin Empty\n  0\nend"), 10],
    "user generic enum of Option" =>
      [BOX + OPTS + main("unwrap_or[Int](unbox[Option[Int]](Full(Some(3)), None), 0)"), 3],
    "user generic enum with two type parameters" =>
      [PAIR + main("p: Pair[Int, String] = Both(2, \"abc\")",
                   "case p\nin Both(a, b)\n  a + bytesize(b)\nin Neither\n  0\nend"), 5],
    "user generic enum in an array" =>
      [BOX + main("xs: Array[Box[Int]] = []", "xs.push(Full(6))", "xs.push(Empty)",
                  "unbox[Int](xs[0], 0) + unbox[Int](xs[1], 1)"), 7]
  }.freeze

  # 名前 => ソース。全経路でtrap(code・メッセージ・Span)が一致する。
  TRAPS = {
    "division by zero inside a generic function" =>
      "def div_by[T](x: T, n: Int): Int\n  10 / n\nend\n#{main('div_by[String]("a", 0)')}",
    "index out of range inside a generic function" =>
      "def at[T](xs: Array[T], i: Int): T\n  xs[i]\nend\n#{main('xs: Array[Int] = [1]', 'at[Int](xs, 3)')}",
    "trap in the argument of a generic call" => ID + main("id[Int](1 / 0)"),
    "trap in a generic enum payload" => BOX + main("unbox[Int](Full(1 % 0), 0)"),
    "recursion limit in a generic function" =>
      "def loop[T](x: T): Int\n  1 + loop[T](x)\nend\n#{main('loop[Int](1)')}"
  }.freeze
end

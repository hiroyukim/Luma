# frozen_string_literal: true

require "generic_programs"

# ジェネリックな関数 `def f[T]` と型適用 `f[Int](x)`(Issue #21 と #16 の残り、ADR 0022)のテストで共有するソースと期待値。
module GenericFnPrograms
  include GenericPrograms

  ID = "def id[T](x: T): T\n  x\nend\n"

  # ID を含む(relay が id を呼ぶ)。
  FNS = ID + <<~LUMA
    def first[A, B](a: A, b: B): A
      a
    end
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
    def relay[T](x: T): T
      id[T](x)
    end
    def push_twice[T](xs: Array[T], x: T): Unit
      xs.push(x)
      xs.push(x)
    end
    def ok_or[T, E](o: Option[T], e: E): Result[T, E]
      case o
      in Some(v)
        Ok(v)
      in None
        Err(e)
      end
    end
    def lift[T, E](r: Result[T, E]): Result[T, E]
      v = try(r)
      Ok(v)
    end
    def times[T](n: Int, x: T, f: (T) -> Int): Int
      total = 0
      i = 0
      while i < n
        total = total + f(x)
        i = i + 1
      end
      total
    end
  LUMA

  # [本体の行, 期待値]。差分テスト(参照評価器・VM・GC stress)で使う。
  VALUES = {
    "identity Int" => [[ID, GenericPrograms.main("id[Int](3)")], 3],
    "identity Bool picks a branch" => [[ID, GenericPrograms.main("if id[Bool](true)\n    5\n  else\n    6\n  end")], 5],
    "identity String" => [[ID, GenericPrograms.main("bytesize(id[String](\"héllo\"))")], 6],
    "two instances of one function" => [[ID, GenericPrograms.main("id[Int](4) + bytesize(id[String](\"ab\"))")], 6],
    "two type parameters" => [[FNS, GenericPrograms.main("first[Int, Bool](7, false)")], 7],
    "generic result is an Option" => [
      [FNS, GenericPrograms.main("unwrap_or[Int](wrap[Int](5), 9) * 10 + unwrap_or[Int](None, 9)")], 59
    ],
    "None typed from the return type" => [
      [FNS, GenericPrograms.main("unwrap_or[Int](none_of[Int](), 8)")], 8
    ],
    "generic calls generic" => [[FNS, GenericPrograms.main("relay[Int](12)")], 12],
    "generic over arrays" => [
      [FNS, GenericPrograms.main("xs: Array[Int] = []", "push_twice[Int](xs, 4)", "xs[0] + xs[1]")], 8
    ],
    "nested type argument" => [[ID, GenericPrograms.main("id[Array[Int]]([1, 2, 3])[2]")], 3],
    "Option of Option" => [
      [FNS, GenericPrograms.main("o = wrap[Option[Int]](Some(2))",
                                 "case o\nin Some(i)\n#{GenericPrograms.case_int('i', 'v', '0')}\nin None\n  0\nend")],
      2
    ],
    "Result with two type parameters" => [
      [FNS, GenericPrograms.main("case ok_or[Int, String](None, \"no\")\nin Ok(v)\n  v\nin Err(e)\n  bytesize(e)\n" \
                                 "end")],
      2
    ],
    "try inside a generic function" => [
      [FNS, GenericPrograms.main("case lift[Int, String](Ok(6))\nin Ok(v)\n  v\nin Err(e)\n  0\nend")], 6
    ],
    "generic with a do block" => [
      [FNS, GenericPrograms.main("times[Int](3, 5) do |x|\n    x * 2\n  end")], 30
    ]
  }.transform_values { |(parts, expected)| [parts.join, expected] }.freeze
end

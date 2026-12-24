# frozen_string_literal: true

require "enum_helpers"

# Option/Result・最小のジェネリクス・try のテストで共有するLumaのソース(Issue #16 の2番目の単位、ADR 0019)。
module GenericSources
  include EnumHelpers

  OPTION_FNS = <<~LUMA
    def pick(b: Bool): Option[Int]
      if b
        Some(7)
      else
        None
      end
    end
    def get(o: Option[Int]): Int
      case o
      in Some(v)
        v
      in None
        -1
      end
    end
  LUMA

  RESULT_FNS = <<~LUMA
    def div(a: Int, b: Int): Result[Int, String]
      if b == 0
        Err("div by zero")
      else
        Ok(a / b)
      end
    end
    def show(r: Result[Int, String]): Int
      case r
      in Ok(v)
        v
      in Err(e)
        bytesize(e)
      end
    end
  LUMA

  GENERIC_ENUMS = <<~LUMA
    enum Pair[A, B]
      Both(A, B)
    end
    enum Seq[T]
      Nil
      Cons(T, Seq[T])
    end
    def total(s: Seq[Int]): Int
      case s
      in Nil
        0
      in Cons(h, t)
        h + total(t)
      end
    end
  LUMA

  TRY_FNS = <<~LUMA
    def positive(n: Int): Result[Int, String]
      if n > 0
        Ok(n)
      else
        Err("not positive")
      end
    end
    def add(a: Int, b: Int): Result[Int, String]
      x = try(positive(a))
      y = try(positive(b))
      Ok(x + y)
    end
    def inline(a: Int, b: Int): Result[Int, String]
      Ok(try(positive(a)) * 10 + try(positive(b)))
    end
    def flag(a: Int): Result[Bool, String]
      v = try(positive(a))
      Ok(v > 1)
    end
    def value(r: Result[Int, String]): Int
      case r
      in Ok(v)
        v
      in Err(e)
        0 - bytesize(e)
      end
    end
    def trace(log: Array[Int], a: Int): Result[Int, String]
      log.push(1)
      x = try(positive(a))
      log.push(2)
      Ok(x)
    end
  LUMA
end

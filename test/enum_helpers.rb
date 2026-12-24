# frozen_string_literal: true

require "struct_helpers"

# 列挙型・case/in(Issue #16 の最初の単位、ADR 0016・0018)のテストで共有するソースと補助。
module EnumHelpers
  include StructHelpers

  SHAPE = <<~LUMA
    enum Shape
      Circle(Int)
      Rect(Int, Int)
      Empty
    end
  LUMA

  AREA = <<~LUMA
    def area(s: Shape): Int
      case s
      in Circle(r)
        3 * r * r
      in Rect(w, h)
        w * h
      in Empty
        0
      end
    end
  LUMA

  # `case` の腕を並べた関数 f を、SHAPEと main の前後に置いたプログラム。armsは `arm` で作る。
  def prog(arms, subject: "s", ret: "Int")
    "#{SHAPE}def f(s: Shape): #{ret}\n  case #{subject}\n#{arms}  end\nend\n#{main_of('0')}"
  end

  def arm(pattern, body = "1") = "  in #{pattern}\n    #{body}\n"

  def with_shape(body) = "#{SHAPE}#{AREA}#{main_of(body)}"

  def check(text) = Luma::TypeChecker.new.check(parse(text))

  # 型検査の結果と警告の両方を返す。
  def check_with_warnings(text)
    checker = Luma::TypeChecker.new
    checker.check(parse(text))
    checker.warnings
  end

  def span_text(text, diag) = text.byteslice(diag.primary_span.start_byte, diag.primary_span.length)
end

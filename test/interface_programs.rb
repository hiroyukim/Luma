# frozen_string_literal: true

require "struct_helpers"

# interface / impl(Issue #22、ADR 0026)のテストで共有するソースと補助。
module InterfacePrograms
  include StructHelpers

  SHAPE = <<~LUMA
    interface Shape
      def area: Int
      def scale(k: Int): Int
    end
  LUMA

  RECT = <<~LUMA
    struct Rect
      w: Int
      h: Int
    end
    impl Shape for Rect
      def area: Int
        self.w * self.h
      end
      def scale(k: Int): Int
        self.area() * k
      end
    end
  LUMA

  CIRCLE = <<~LUMA
    struct Circle
      r: Int
    end
    impl Shape for Circle
      def area: Int
        self.r * self.r * 3
      end
      def scale(k: Int): Int
        self.area() + k
      end
    end
  LUMA

  # 1メソッドのインターフェースと構造体(実装を書き足して使う)。
  ONE_METHOD = "interface I\n  def a: Int\nend\nstruct S\n  v: Int\nend\n"

  def self.main_text(body) = "def main: Int\n#{body.lines.map { |line| "  #{line}" }.join}end\n"

  MAIN = "r = Rect.new(w: 3, h: 4)\nc = Circle.new(r: 2)\nr.area() + r.scale(2) + c.area() + c.scale(5)\n"
  PROGRAM = "#{SHAPE}#{RECT}#{CIRCLE}#{main_text(MAIN)}".freeze
  PROGRAM_VALUE = 12 + 24 + 12 + 17

  # mainを付けて診断を取る。
  def diag_of(declarations, body = "0")
    error_of("#{declarations}#{main_of(body)}")
  end

  def check(text) = Luma::TypeChecker.new.check(parse(text))

  def assert_diag(code, text, span)
    diag = error_of(text)
    assert_equal code, diag.code, diag.message
    assert_equal span, span_text(text, diag)
    diag
  end

  def span_text(text, diagnostic)
    span = diagnostic.primary_span
    text.b.byteslice(span.start_byte, span.end_byte - span.start_byte).force_encoding("UTF-8")
  end

  def items(text) = parse(text).items
end

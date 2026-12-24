# frozen_string_literal: true

require "struct_helpers"

# module と名前解決(Issue #19、ADR 0023)のテストで共有するソースと補助。
module ModulePrograms
  include StructHelpers

  # Geometry の中の `square(a)` は Geometry 自身の関数、トップレベルの `square` とは別の名前。
  GEOMETRY = <<~LUMA
    module Geometry
      def square(x: Int): Int
        x * x
      end
      def hyp2(a: Int, b: Int): Int
        square(a) + square(b)
      end
    end
  LUMA

  UTIL = <<~LUMA
    module Util
      def twice(x: Int): Int
        Geometry::square(x) + Geometry::square(x)
      end
    end
  LUMA

  TOP_SQUARE = "def square(x: Int): Int\n  x + 1000\nend\n"

  MAIN = "def main: Int\n  Geometry::hyp2(3, 4) + Util::twice(2) + square(1)\nend\n"
  PROGRAM = [GEOMETRY, UTIL, TOP_SQUARE, MAIN].join.freeze
  PROGRAM_VALUE = 25 + 8 + 1001

  # 診断のSpanが指す元のテキスト。
  def span_text(text, diagnostic)
    span = diagnostic.primary_span
    text.b.byteslice(span.start_byte, span.end_byte - span.start_byte).force_encoding("UTF-8")
  end

  def items(text) = parse(text).items
end

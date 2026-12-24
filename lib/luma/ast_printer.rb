# frozen_string_literal: true

module Luma
  # ASTの観察用出力。ASTは変更せず、表示用のHashを新しく組み立てる(ADR 0007)。
  class ASTPrinter
    def initialize(source)
      @source = source
    end

    # {type, span, line, column, children} の木。Intだけ value を持つ。
    # valueはIntが任意精度のため、JSON数値ではなく10進文字列にする。
    def to_h(node)
      loc = @source.location(node.span.start_byte)
      hash = { type: type_name(node), span: node.span.to_h, line: loc.line, column: loc.column }
      hash[:value] = node.value.to_s if node.is_a?(AST::Int)
      hash[:children] = children(node).map { |child| to_h(child) }
      hash
    end

    private

    def type_name(node) = node.class.name.split("::").last

    def children(node)
      case node
      when AST::Program then [node.expression]
      when AST::Unary then [node.operand]
      when AST::Binary then [node.left, node.right]
      else []
      end
    end
  end
end

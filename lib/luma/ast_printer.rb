# frozen_string_literal: true

module Luma
  # ASTの観察用出力。ASTは変更せず、表示用のHashを新しく組み立てる(ADR 0007)。
  class ASTPrinter
    def initialize(source)
      @source = source
    end

    # {type, span, line, column, children} の木。Intは value(任意精度なので10進文字列)、
    # Boolは value(JSON真偽値)、名前を持つノード(Var/Call/Assign/Declare/Param/TypeRef/Def)は name を足す(ADR 0009)。
    def to_h(node)
      loc = @source.location(node.span.start_byte)
      hash = { type: type_name(node), span: node.span.to_h, line: loc.line, column: loc.column }
      hash[:value] = node.value.to_s if node.is_a?(AST::Int)
      hash[:value] = node.value if node.is_a?(AST::Bool)
      hash[:name] = node.name if node.respond_to?(:name)
      hash[:children] = self.class.children_of(node).map { |child| to_h(child) }
      hash
    end

    # 子ノードを、表示順(ソース上の順)で返す。
    def self.children_of(node)
      case node
      when AST::Program then node.items
      when AST::Unary then [node.operand]
      when AST::Binary then [node.left, node.right]
      when AST::Block then node.statements
      when AST::Call then node.arguments
      else structural_children(node)
      end
    end

    def self.structural_children(node)
      case node
      when AST::Assign then [node.value]
      when AST::Declare then [node.type, node.value]
      when AST::If then [node.condition, node.then_branch, node.else_branch].compact
      when AST::While then [node.condition, node.body]
      when AST::Return then [node.value].compact
      when AST::Param then [node.type]
      when AST::Def then [*node.params, node.return_type, node.body]
      else []
      end
    end

    ARITHMETIC = [AST::Int, AST::Unary, AST::Add, AST::Sub, AST::Mul, AST::Div, AST::Rem].freeze

    # 現行のコンパイラ・評価器が扱える(M1〜M3の)式だけで構成されているか。
    def self.arithmetic_only?(node)
      return children_of(node).all? { |c| arithmetic_only?(c) } if node.is_a?(AST::Program)

      ARITHMETIC.any? { |klass| node.is_a?(klass) } && children_of(node).all? { |c| arithmetic_only?(c) }
    end

    private

    def type_name(node) = node.class.name.split("::").last
  end
end

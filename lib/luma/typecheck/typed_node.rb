# frozen_string_literal: true

module Luma
  # 型付きAST。元のASTノードを変更せず、ノードと型と型付きの子を対にして返す(Issue #12)。
  # AST本体(M1)に型フィールドを足すと不変ASTの役割が混ざるため、別の木にする。
  # typeは :Int :Bool :Unit :String :Bytes のいずれか。:Never は return で終わる(値を生まない)ブロック専用の内部型。
  # Defの子は本体Blockだけ(引数・型注釈は型検査の入力であり、値を持つ式ではない)。
  # enumsはプログラム全体の根だけが持つ、単相化済みの列挙型表([[型名, [[コンストラクタ名, 引数の型の列], ...]], ...])。
  TypedNode = Struct.new(:node, :type, :children, :enums) do
    def initialize(node, type, children = [], enums = nil)
      super(node, type, children.freeze, enums&.freeze)
      freeze
    end

    def span = node.span

    def to_s
      return "#{node.class.name.split('::').last}:#{type}" if children.empty?

      "#{node.class.name.split('::').last}:#{type}(#{children.join(', ')})"
    end
  end
end

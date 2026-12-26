# frozen_string_literal: true

module Luma
  module AST
    # M4で加わったノード: 比較・論理、リテラル、変数・呼出し、文、関数定義。
    class Eq < Binary; end
    class Ne < Binary; end
    class Lt < Binary; end
    class Le < Binary; end
    class Gt < Binary; end
    class Ge < Binary; end
    class And < Binary; end
    class Or < Binary; end

    Bool = Struct.new(:value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Bool(#{value})"
    end

    Unit = Struct.new(:span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Unit"
    end

    # ローカル変数の参照。裸の識別子は呼出しではない(設計書3.3)。
    Var = Struct.new(:name, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Var(#{name})"
    end

    # 関数呼出し。括弧が必須なので、引数なしでも Call になる。blockは末尾の `do ... end`(DoBlock)かnil(ADR 0021)。
    # type_argsは型適用 `f[Int](x)` の型引数(TypeRefの列。通常は空。ADR 0022)。
    Call = Struct.new(:name, :arguments, :span, :block, :type_args, keyword_init: true) do
      def initialize(name:, arguments:, span:, block: nil, type_args: [])
        super(name: name, arguments: arguments, span: span, block: block, type_args: type_args.freeze)
        freeze
      end

      def to_s = "Call(#{[name, *type_args, *arguments, block].compact.join(', ')})"
    end

    # 型注釈。M4では名前だけ(Int/Bool/Unit)。名前が実在するかは型検査の責務。
    # `Array[Int]` のように型引数を持てる(argsはTypeRefの列、通常は空。ADR 0017)。
    TypeRef = Struct.new(:name, :args, :span, keyword_init: true) do
      def initialize(name:, span:, args: [])
        super(name: name, args: args.freeze, span: span)
        freeze
      end

      def to_s = args.empty? ? name : "#{name}[#{args.join(', ')}]"
    end

    # 文の並び。最後の式がブロックの値になる(設計書3.3)。空ブロックはUnit。
    Block = Struct.new(:statements, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Block(#{statements.join(', ')})"
    end

    Assign = Struct.new(:name, :value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Assign(#{name}, #{value})"
    end

    # 明示的ローカル宣言 `name: Type = expr`。初期値は必須(ADR 0008)。
    Declare = Struct.new(:name, :type, :value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Declare(#{name}, #{type}, #{value})"
    end

    # elsifは else 側のBlockに入れたIfとして表す(ADR 0008)。else_branchはnilなら省略。
    If = Struct.new(:condition, :then_branch, :else_branch, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "If(#{[condition, then_branch, else_branch].compact.join(', ')})"
    end

    While = Struct.new(:condition, :body, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "While(#{condition}, #{body})"
    end

    # valueがnilなら値なしreturn(Unitを返す)。
    Return = Struct.new(:value, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Return(#{value})"
    end

    Param = Struct.new(:name, :type, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Param(#{name}, #{type})"
    end

    # type_paramsはジェネリックな関数 `def f[T, U]` の型パラメータ名(文字列の列。通常は空。ADR 0022)。
    # boundsは境界 `[T: Iface]` で、type_paramsと同じ長さの列。境界の無い要素は nil、ある要素はインターフェース名の
    # TypeRef(Spanつき。型パラメータごとに1つ。ADR 0080・0085)。名前の列と分けるのは、既存の型検査が名前の列を
    # そのまま使うため(境界は型検査が未対応と拒否する)。
    Def = Struct.new(:name, :params, :return_type, :body, :span, :type_params, :bounds, keyword_init: true) do
      def initialize(type_params: [], bounds: nil, **fields)
        super(type_params: type_params.freeze, bounds: (bounds || Array.new(type_params.length)).freeze, **fields)
        freeze
      end

      def bounded? = bounds.any?

      def to_s = "Def(#{[name, *type_param_labels].join(', ')}, [#{params.join(', ')}], #{return_type}, #{body})"

      private

      def type_param_labels = type_params.zip(bounds).map { |param, bound| bound ? "#{param}: #{bound}" : param }
    end
  end
end

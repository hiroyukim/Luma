# frozen_string_literal: true

module Luma
  module AST
    # インターフェース `interface Name ... end`(ADR 0026)。signaturesはMethodSigの宣言順の列。
    InterfaceDef = Struct.new(:name, :signatures, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Interface(#{name}, [#{signatures.join(', ')}])"
    end

    # メソッドのシグネチャ `def name(params): Type`(本体なし)。`self` は暗黙で、paramsに含めない。
    MethodSig = Struct.new(:name, :params, :return_type, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Sig(#{name}, [#{params.join(', ')}], #{return_type})"
    end

    # 実装 `impl Iface for Type ... end`(ADR 0026)。typeはTypeRef、defsは本体つきのDefの宣言順の列(`self` は暗黙)。
    ImplDef = Struct.new(:interface, :interface_span, :type, :defs, :span, keyword_init: true) do
      def initialize(**)
        super
        freeze
      end

      def to_s = "Impl(#{interface}, #{type}, [#{defs.join(', ')}])"
    end
  end
end

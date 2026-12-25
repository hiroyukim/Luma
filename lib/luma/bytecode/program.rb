# frozen_string_literal: true

module Luma
  module Bytecode
    # 命令。operandは定数表・ローカルのslot・分岐先の添字など(オペランド無しはnil)。
    # CALLだけは [関数表の添字, 引数個数] の配列を持つ。
    Instruction = Struct.new(:opcode, :operand, keyword_init: true) do
      def initialize(opcode:, operand: nil)
        super
        freeze
      end

      def to_s = operand.nil? ? opcode.to_s : "#{opcode} #{Array(operand).join(',')}"
    end

    # 関数表の1項目。命令列は1本で、関数はentryから次の関数のentry(または末尾)までを占める。
    # paramsは引数の型(:Int/:Bool/:Unit/:String/:Bytes/構造体名)、localsは引数を含むローカルslotの総数(引数がslot 0から並ぶ)。
    Function = Struct.new(:name, :params, :return_type, :locals, :entry, keyword_init: true) do
      def initialize(name:, params:, return_type:, locals:, entry:)
        super(name: name, params: params.dup.freeze, return_type: return_type, locals: locals, entry: entry)
        freeze
      end

      def arity = params.length
    end

    # 構造体表の1項目(ADR 0013)。fieldsは宣言順の [フィールド名, 型] の列。型は組込み型か構造体名のシンボル。
    StructType = Struct.new(:name, :fields, keyword_init: true) do
      def initialize(name:, fields:)
        super(name: name, fields: fields.map { |field| field.dup.freeze }.freeze)
        freeze
      end
    end

    # 列挙型表の1項目(ADR 0018)。variantsは宣言順の [コンストラクタ名, 引数の型の列] の列。型は組込み型・構造体名・列挙型名。
    # 不正な形でも構築できる(Verifierが LUMA-V015 で拒否するため、ここでは形を検査しない)。
    EnumType = Struct.new(:name, :variants, keyword_init: true) do
      def initialize(name:, variants:)
        super(name: name, variants: variants.is_a?(Array) ? variants.map { |v| freeze_variant(v) }.freeze : variants)
        freeze
      end

      private

      def freeze_variant(variant)
        return variant unless variant.is_a?(Array)

        variant.map { |part| part.is_a?(Array) ? part.dup.freeze : part }.freeze
      end
    end

    # バイトコード列・定数表・命令ごとのSpan表。spansはinstructionsと同じ長さで、i番目の命令の由来を示す。
    # 先頭から最初の関数のentryまでが「入口コード」で、HALTで終わる。式モードでは式そのもの、
    # 関数モードでは `CALL main; HALT`。top_localsは入口コードが使うローカルslot数。
    # array_types は配列型の記号(:"Array[Int]" など)の表で、NEW_ARRAY が空配列の型を持つために参照する(ADR 0017)。
    # enums は列挙型表で、NEW_VARIANT・IS_VARIANT・GET_VARIANT_FIELD が添字で参照する(ADR 0018)。
    # block_types は関数型(ブロックの型、:"Fn[Int,Int]" など)の表で、MAKE_BLOCK が添字で参照する(ADR 0021)。
    # map_types は Map型の記号(:"Map[Int,String]" など)の表で、NEW_MAP が添字で参照する(ADR 0061)。
    Program = Struct.new(:instructions, :constants, :spans, :functions, :top_locals, :structs, :array_types, :enums,
                         :block_types, :map_types, keyword_init: true) do
      def initialize(instructions:, constants:, spans:, functions: [], top_locals: 0, structs: [], array_types: [], # rubocop:disable Metrics/ParameterLists -- 表の数だけ必要
                     enums: [], block_types: [], map_types: [])
        super
        instructions.freeze
        constants.freeze
        spans.freeze
        functions.freeze
        structs.freeze
        array_types.freeze
        map_types.freeze
        enums.freeze
        block_types.freeze
        freeze
      end

      # 入口コードの範囲の末尾(含まない)。
      def top_end = functions.empty? ? instructions.length : functions.first.entry
    end
  end
end

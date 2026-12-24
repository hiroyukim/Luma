# frozen_string_literal: true

module Luma
  module Bytecode
    # 命令。operandは定数表の添字など(オペランド無しはnil)。
    Instruction = Struct.new(:opcode, :operand, keyword_init: true) do
      def initialize(opcode:, operand: nil)
        super
        freeze
      end

      def to_s = operand.nil? ? opcode.to_s : "#{opcode} #{operand}"
    end

    # バイトコード列・定数表・命令ごとのSpan表。spansはinstructionsと同じ長さで、i番目の命令の由来を示す。
    Program = Struct.new(:instructions, :constants, :spans, keyword_init: true) do
      def initialize(**)
        super
        instructions.freeze
        constants.freeze
        spans.freeze
        freeze
      end
    end
  end
end

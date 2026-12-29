# frozen_string_literal: true

require_relative "listing"

module Luma
  module Native
    # MIR → ELF。CodeGen(機械語)と ELF(書出し)を結ぶ。CLI が使う。
    class Compiler
      Output = Data.define(:elf, :assembled)

      def initialize(codegen_class: CodeGen)
        @codegen_class = codegen_class
      end

      def compile(program, render:)
        assembled = @codegen_class.new(program, render: render).generate
        Output.new(elf: ELF.build(assembled.bytes), assembled: assembled)
      end
    end
  end
end

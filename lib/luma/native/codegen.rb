# frozen_string_literal: true

require_relative "codegen_validation"
require_relative "codegen_runtime"
require_relative "codegen_operations"

module Luma
  module Native
    # MIR(Verifier 通過後、最適化前、可変ローカルの形)から x86-64 の機械語を作る(ADR 0121 N1-0、ADR 0122)。
    # すべての値(ValueId)とローカル(SymbolId)を、関数のスタックフレームの1語のスロットに置く単純な生成。物理レジスタ割当ては
    # しない(原因の切り分けを容易にするため。性能は断言しない)。
    #
    # 値の表現: Int は最下位ビットを 0 にした 63 ビットの小整数(n を n*2 として持つ。最下位ビット 1 は将来の多倍長のために
    # 空けてある)。Bool は 0/1、Unit は 0。63 ビットを超える演算結果は、`add`・`sub`・`imul`・`neg` のあふれフラグ(jo)で
    # 検出し、「未対応」(終了コード2)で止める(黙って誤値を出さない)。
    # 呼出し規約(自前): 引数を先頭から順にスタックへ push し、call する。結果は rax。呼出し側が引数を片づける。
    # r15 は呼出しの深さ(main を 1 として数える)。呼出しの前に 1000 以上なら LUMA-R002 でtrapする。
    class CodeGen
      include CodeGenValidation
      include CodeGenRuntime
      include CodeGenOperations

      # render は、診断(Diagnostic)を `luma run` と同じ文字列にする呼出し可能オブジェクト(CLI が渡す)。
      def initialize(program, render:)
        @program = program
        @render = render
        @types = program.types
        @asm = Assembler.new
        @functions = program.functions.to_h { |function| [function.symbol, function] }
        @traps = {} # 診断文 => ラベル
        @strings = {} # 文字列 => ラベル
      end

      def generate
        validate
        emit_start
        @program.functions.each { |function| emit_function(function) }
        emit_stubs
        @asm.assemble
      end

      # 演算ごとの命令の選択。差分テストの変異(ネイティブ側の演算をわざと間違える)が、サブクラスでここを上書きする。
      def alu_for(operator) = operator
      def condition_for(operator) = COMPARISONS.fetch(operator)

      private

      # 関数 ----------------------------------------------------------------------------------------------------------

      def function_label(function) = :"#{function.name}##{function.symbol}"

      def block_label(function, id) = :"#{function_label(function)}.#{id}"

      def emit_function(function)
        @function = function
        @slots = slot_table(function)
        @asm.label(function_label(function))
        @asm.comment("function #{function.name}(#{function.params.length} 引数, #{@slots.length} スロット)")
        emit_prologue(function)
        function.blocks.each { |block| emit_block(function, block) }
      end

      # 値とローカルのスロット(rbp からの負のオフセット)。出現順に割り当てる(決定的)。
      def slot_table(function)
        keys = function.locals.map(&:symbol)
        function.blocks.each do |block|
          block.instructions.each { |instruction| keys << instruction.dest if instruction.dest }
        end
        keys.each_with_index.to_h { |key, i| [key, -8 * (i + 1)] }
      end

      def emit_prologue(function)
        @asm.push(:rbp)
        @asm.mov_rr(:rbp, :rsp)
        @asm.alu_ri(:sub, :rsp, 8 * @slots.length) unless @slots.empty?
        count = function.params.length
        function.params.each_with_index do |param, i|
          @asm.mov_rm(:rax, :rbp, 16 + (8 * (count - 1 - i)))
          store(param)
        end
      end

      def load(key, reg = :rax) = @asm.mov_rm(reg, :rbp, @slots.fetch(key))

      def store(key, reg = :rax) = @asm.mov_mr(:rbp, @slots.fetch(key), reg)

      def emit_block(function, block)
        @asm.label(block_label(function, block.id))
        block.instructions.each do |instruction|
          @asm.comment(MIR::Printer.new.describe(@types, function, instruction))
          emit_instruction(instruction)
        end
        @asm.comment(MIR::Printer.new.describe(@types, function, block.terminator))
        emit_terminator(function, block.terminator)
      end

      def emit_instruction(instruction)
        case instruction
        when MIR::Const then emit_const(instruction)
        when MIR::LoadLocal
          load(instruction.local)
          store(instruction.dest)
        when MIR::StoreLocal
          load(instruction.source)
          store(instruction.local)
        when MIR::Unary then emit_neg(instruction)
        when MIR::Binary then emit_binary(instruction)
        when MIR::Call then emit_call(instruction)
        end
      end

      def emit_const(instruction)
        value = instruction.value
        encoded = case value
                  when Integer then value * 2
                  when true then 1
                  else 0 # false・Unit
                  end
        @asm.mov_ri(:rax, encoded)
        store(instruction.dest)
      end
    end
  end
end

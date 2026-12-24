# frozen_string_literal: true

module Luma
  module MIR
    # MIRの観察用の表示(`luma ir`)。ブロックごとに、命令を1行ずつ、最後に終端を出す。
    # 例: `v2 = binary add v0, v1 : Int`、`branch v3, bb1, bb2`、`trap division-by-zero (/)`。
    class Printer
      def print(program)
        @types = program.types
        lines = ["mir program (main = #{program.main})"]
        program.functions.each { |function| lines.concat(function_lines(function)) }
        "#{lines.join("\n")}\n"
      end

      # 1つの命令または終端の表示(最適化ログが使う)。locals・型の表示にfunctionとtypesが要る。
      def describe(types, function, node)
        @types = types
        @locals = function.locals.to_h { |local| [local.symbol, local] }
        node.respond_to?(:successors) ? terminator_text(node) : instruction_text(node)
      end

      private

      def function_lines(function)
        @locals = function.locals.to_h { |local| [local.symbol, local] }
        params = function.params.map { |symbol| local_text(symbol, typed: true) }.join(", ")
        ret = @types.name_of(function.return_type)
        ssa = function.form == :ssa
        ["function #{function.name}##{function.symbol}(#{params}) -> #{ret}#{' [ssa]' if ssa}",
         *(ssa ? [] : [locals_line(function)]),
         *function.blocks.flat_map { |block| block_lines(block, block.id == function.entry) }]
      end

      def locals_line(function)
        hidden = function.locals.reject { |local| function.params.include?(local.symbol) }
        text = hidden.map { |local| local_text(local.symbol, typed: true) }.join(", ")
        "  locals: #{text.empty? ? '(none)' : text}"
      end

      def local_text(symbol, typed: false)
        local = @locals.fetch(symbol)
        text = "#{local.name}##{symbol}"
        typed ? "#{text}: #{@types.name_of(local.type)}" : text
      end

      def block_lines(block, entry)
        ["  #{block.id}#{' (entry)' if entry}:",
         *block.instructions.map { |instruction| "    #{instruction_text(instruction)}" },
         "    #{terminator_text(block.terminator)}"]
      end

      def instruction_text(instruction)
        return "store #{local_text(instruction.local)}, #{instruction.source}" if instruction.is_a?(StoreLocal)

        "#{instruction.dest} = #{operation_text(instruction)} : #{type(instruction)}"
      end

      def operation_text(instruction)
        case instruction
        when Const then "const #{instruction.value == UNIT ? '()' : instruction.value}"
        when LoadLocal then "load #{local_text(instruction.local)}"
        when Param, Phi then ssa_text(instruction)
        when Unary then "#{instruction.op} #{instruction.source}"
        when Binary then "#{instruction.op} #{instruction.left}, #{instruction.right}"
        when Call then "call #{instruction.name}##{instruction.callee}(#{instruction.arguments.join(', ')})"
        end
      end

      def ssa_text(instruction)
        return "param #{local_text(instruction.local)}" if instruction.is_a?(Param)

        "phi [#{instruction.sources.map { |pred, value| "#{pred}: #{value}" }.join(', ')}]"
      end

      def terminator_text(terminator)
        case terminator
        when Jump then "jump #{terminator.target}"
        when Branch then "branch #{terminator.condition}, #{terminator.then_target}, #{terminator.else_target}"
        when Return then "return #{terminator.value}"
        when Trap then "trap #{terminator.kind.to_s.tr('_', '-')} (#{terminator.operator})"
        end
      end

      def type(instruction) = @types.name_of(instruction.type)
    end
  end
end

# frozen_string_literal: true

require_relative "printer_blocks"
require_relative "printer_defers"

module Luma
  module MIR
    # MIRの観察用の表示(`luma ir`)。ブロックごとに、命令を1行ずつ、最後に終端を出す。
    # 例: `v2 = binary add v0, v1 : Int`、`branch v3, bb1, bb2`、`trap division-by-zero (/)`。
    class Printer
      include DeferText
      include BlockText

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
        ret = @types.display_name(function.return_type)
        ssa = function.form == :ssa
        ["function #{function.name}##{function.symbol}(#{params}) -> #{ret}#{' [ssa]' if ssa}" \
         "#{' [defer-body]' if function.defer_body}#{' [block-body]' if function.block_body}",
         *locals_lines(function, ssa),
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
        typed ? "#{text}: #{@types.display_name(local.type)}" : text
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
        else heap_text(instruction)
        end
      end

      def heap_text(instruction)
        case instruction
        when NewString then "new_string #{instruction.value.inspect}"
        when Concat then "concat #{instruction.parts.join(', ')}"
        when ToS then "to_s #{instruction.source}"
        when StrMeasure then "str_measure #{instruction.op} #{instruction.source}"
        else array_text(instruction)
        end
      end

      def array_text(instruction)
        case instruction
        when NewArray then ["new_array", instruction.elements.join(", ")].reject(&:empty?).join(" ")
        when ArrayGet then "array_get #{instruction.array}, #{instruction.index}"
        when ArrayPush then "array_push #{instruction.array}, #{instruction.value}"
        when ArraySet then "array_set #{instruction.array}, #{instruction.index}, #{instruction.value}"
        else struct_text(instruction)
        end
      end

      def struct_text(instruction)
        case instruction
        when NewStruct then ["new_struct", instruction.fields.join(", ")].reject(&:empty?).join(" ")
        when FieldGet then "get_field #{instruction.object}, #{instruction.index} (#{instruction.field})"
        else enum_text(instruction)
        end
      end

      # 例: `new_variant Rect, v1, v2`・`new_variant Empty`・`is_variant v3, Circle`・`variant_field v3, Rect.1`。
      def enum_text(instruction)
        case instruction
        when NewVariant then ["new_variant #{instruction.constructor}", *instruction.fields].join(", ")
        when IsVariant then "is_variant #{instruction.value}, #{instruction.constructor}"
        when VariantField then "variant_field #{instruction.value}, #{instruction.constructor}.#{instruction.index}"
        else defer_text(instruction)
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

      def type(instruction) = @types.display_name(instruction.type)
    end
  end
end

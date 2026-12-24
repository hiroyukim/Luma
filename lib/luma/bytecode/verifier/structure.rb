# frozen_string_literal: true

require_relative "operands"
require_relative "struct_table"
require_relative "array_table"
require_relative "enum_table"
require_relative "defer_table"

module Luma
  module Bytecode
    class Verifier
      # コード領域。入口コード(functionがnil)か、関数1つ分。localsはその領域のローカルslot数。
      Region = Struct.new(:range, :function, :locals)

      # 診断の作成。indexが負なら命令に紐づかない違反(Spanなし)。
      module Reporting
        private

        def fail_at(index, code, message)
          span = index >= 0 ? @program.spans[index] : nil
          raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
        end
      end

      # 到達可能性に関係なく全命令を見る検査。成功するとコード領域の一覧を返す。
      class Structure
        include Reporting
        include Operands
        include StructTable
        include ArrayTable
        include EnumTable
        include DeferTable

        TYPES = %i[Int Bool Unit String Bytes].freeze
        # opcode => [オペランドの種別, 取り出す個数, 積む個数]。型は流れ検査で見る。CALLの個数は関数表で決まる。
        SHAPES = {
          CONST: [:constant, 0, 1], NEG: [nil, 1, 1],
          ADD: [nil, 2, 1], SUB: [nil, 2, 1], MUL: [nil, 2, 1], DIV: [nil, 2, 1], REM: [nil, 2, 1],
          EQ: [nil, 2, 1], NE: [nil, 2, 1], LT: [nil, 2, 1], LE: [nil, 2, 1], GT: [nil, 2, 1], GE: [nil, 2, 1],
          TO_S: [nil, 1, 1], CONCAT: [:count, nil, 1],
          STR_BYTESIZE: [nil, 1, 1], STR_SCALARS: [nil, 1, 1], STR_TO_BYTES: [nil, 1, 1], BYTES_SIZE: [nil, 1, 1],
          NEW_STRUCT: [:struct, nil, 1], GET_FIELD: [:field, 1, 1],
          NEW_VARIANT: [:variant, nil, 1], IS_VARIANT: [:variant, 1, 1], GET_VARIANT_FIELD: [:variant_field, 1, 1],
          NEW_ARRAY: [:array, nil, 1], INDEX_GET: [nil, 2, 1], ARRAY_PUSH: [nil, 2, 1], ARRAY_SET: [nil, 3, 1],
          LOAD_LOCAL: [:slot, 0, 1], STORE_LOCAL: [:slot, 1, 0], POP: [nil, 1, 0],
          JUMP: [:target, 0, 0], JUMP_IF_FALSE: [:target, 1, 0],
          CALL: [:call, nil, 1], RETURN: [nil, 1, 0], RETURN_UNWIND: [nil, 1, 0], HALT: [nil, 0, 0],
          DEFER: [:defer, 0, 0], DEFER_END: [nil, 0, 0], RES_OPEN: [nil, 1, 1], RES_CLOSE: [nil, 1, 1]
        }.freeze

        def initialize(program)
          @program = program
        end

        def check
          unless @program.spans.length == @program.instructions.length
            fail_at(-1, "LUMA-V006", "spans table length differs from instructions")
          end
          fail_at(-1, "LUMA-V005", "bytecode is empty") if @program.instructions.empty?
          check_enum_names
          check_struct_table
          check_enum_variants
          check_array_table
          check_function_table
          regions = build_regions
          regions.each do |region|
            check_region(region)
            check_defer_regions(region)
          end
          check_top_end
          regions
        end

        private

        def build_regions
          functions = @program.functions
          top_locals = @program.top_locals
          unless top_locals.is_a?(Integer) && top_locals >= 0
            fail_at(-1, "LUMA-V011", "top_locals must be a non-negative integer")
          end
          regions = [Region.new(0...@program.top_end, nil, top_locals)]
          functions.each_with_index do |function, i|
            finish = i + 1 < functions.length ? functions[i + 1].entry : @program.instructions.length
            regions << Region.new(function.entry...finish, function, function.locals)
          end
          regions
        end

        def check_function_table
          previous = 0
          @program.functions.each_with_index do |function, index|
            check_function_shape(function, index)
            unless function.entry > previous && function.entry < @program.instructions.length
              fail_at(-1, "LUMA-V011", "function #{function.name.inspect} entry #{function.entry} is out of order " \
                                       "or out of range")
            end
            previous = function.entry
          end
        end

        def check_function_shape(function, index)
          bad_type = ([function.return_type] + function.params).find { |t| !known_type?(t) }
          fail_at(-1, "LUMA-V011", "function ##{index} has unknown type #{bad_type.inspect}") if bad_type
          valid = function.entry.is_a?(Integer) && function.locals.is_a?(Integer) && function.locals >= function.arity
          fail_at(-1, "LUMA-V011", "function ##{index} has an invalid entry or locals count") unless valid
        end

        def check_region(region)
          region.range.each do |index|
            instruction = @program.instructions[index]
            shape = SHAPES[instruction.opcode]
            fail_at(index, "LUMA-V001", "unknown opcode: #{instruction.opcode.inspect}") unless shape
            check_operand(instruction, index, shape.first, region)
            check_terminator(instruction.opcode, index, region)
          end
        end

        # HALTは入口コードの最後だけ、RETURN/RETURN_UNWINDは関数の中だけ。
        def check_terminator(opcode, index, region)
          case opcode
          when :HALT
            return if region.function.nil? && index == region.range.end - 1

            if region.function
              fail_at(index, "LUMA-V011", "HALT inside a function")
            else
              fail_at(index, "LUMA-V005", "instruction after HALT")
            end
          when :RETURN, :RETURN_UNWIND
            fail_at(index, "LUMA-V011", "#{opcode} outside a function") if region.function.nil?
          end
        end

        def check_top_end
          last = @program.top_end - 1
          return if @program.instructions[last].opcode == :HALT

          fail_at(last, "LUMA-V005", "bytecode does not end with HALT")
        end
      end
    end
  end
end

# frozen_string_literal: true

require_relative "operands"
require_relative "struct_table"
require_relative "array_table"
require_relative "map_table"
require_relative "enum_table"
require_relative "defer_table"
require_relative "block_table"
require_relative "function_table"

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
        include MapTable
        include EnumTable
        include DeferTable
        include BlockTable
        include FunctionTable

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
          DEFER: [:defer, 0, 0], DEFER_END: [nil, 0, 0], RES_OPEN: [nil, 1, 1], RES_CLOSE: [nil, 1, 1],
          BYTES_TO_ARRAY: [nil, 1, 1], HOST_WRITE: [nil, 1, 1], HOST_READ: [nil, 1, 1], HOST_TAKE: [nil, 1, 1],
          HOST_ERROR: [nil, 1, 1],
          FD_OPEN: [nil, 2, 1], FD_READ: [nil, 2, 1], FD_WRITE: [nil, 2, 1], FD_CLOSE: [nil, 1, 1],
          HOST_ARGS: [nil, 0, 1], HOST_TAKE_ERROR: [nil, 0, 1], HOST_TAKE_BYTES: [nil, 0, 1],
          MAKE_BLOCK: [:block, 0, 1], BLOCK_END: [nil, 0, 0], CALL_BLOCK: [:call_block, nil, 1], ARRAY_LEN: [nil, 1, 1],
          ARRAY_POP: [:enum, 1, 1],
          BYTES_GET: [nil, 2, 1], BYTES_SLICE: [nil, 3, 1], BYTES_CONCAT: [nil, 2, 1], BYTES_FROM_ARRAY: [nil, 1, 1],
          STR_FROM_BYTES: [:enum, 1, 1],
          NEW_MAP: [:map, 0, 1], MAP_SET: [nil, 3, 1], MAP_GET: [:enum, 2, 1], MAP_HAS: [nil, 2, 1],
          MAP_REMOVE: [nil, 2, 1], MAP_LEN: [nil, 1, 1], MAP_KEYS: [nil, 1, 1]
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
          check_map_table
          check_block_table
          check_function_table
          regions = build_regions
          regions.each do |region|
            check_region(region)
            check_defer_regions(region)
            check_block_regions(region)
          end
          check_top_end
          regions
        end

        private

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

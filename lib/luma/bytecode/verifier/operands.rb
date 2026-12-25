# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # オペランドの形と範囲の検査(定数表・ローカルslot・分岐先・CALL)。Structureが使う。
      module Operands
        private

        def check_operand(instruction, index, kind, region)
          operand = instruction.operand
          return if kind.nil? && operand.nil?

          fail_at(index, "LUMA-V002", "#{instruction.opcode} takes no operand") if kind.nil?
          case kind
          when :constant then check_index(instruction, index, @program.constants.length, "constants")
          when :slot then check_index(instruction, index, region.locals, "locals")
          when :target then check_target(index, operand, region)
          when :count then check_count(instruction, index)
          when :call then check_call_operand(operand, index)
          else check_compound_operand(instruction, index, kind, region) # :struct と :field(ADR 0013)、:array(ADR 0017)
          end
        end

        def check_index(instruction, index, limit, what)
          operand = instruction.operand
          return if operand.is_a?(Integer) && operand >= 0 && operand < limit

          fail_at(index, "LUMA-V002", "#{instruction.opcode} operand #{operand.inspect} is outside #{what}")
        end

        def check_compound_operand(instruction, index, kind, region)
          operand = instruction.operand
          case kind
          when :defer then check_defer_operand(index, operand, region)
          when :block then check_block_operand(index, operand, region)
          when :call_block then check_call_block_operand(index, operand, region)
          when :array then check_array_operand(operand, index)
          when :enum then check_index(instruction, index, @program.enums.length, "the enum table")
          when :map then check_index(instruction, index, @program.map_types.length, "the map type table")
          when :variant, :variant_field then check_variant_operand(operand, index, kind)
          else check_struct_operand(instruction, index, kind)
          end
        end

        # NEW_STRUCTは構造体表の添字、GET_FIELDは [構造体表の添字, フィールドの添字]。
        def check_struct_operand(instruction, index, kind)
          return check_index(instruction, index, @program.structs.length, "the struct table") if kind == :struct
          return if field_operand?(instruction.operand)

          fail_at(index, "LUMA-V002", "GET_FIELD operand #{instruction.operand.inspect} is not [struct, field]")
        end

        def field_operand?(operand)
          return false unless operand.is_a?(Array) && operand.length == 2 && operand.all?(Integer)

          struct = @program.structs[operand[0]] if operand[0] >= 0
          !struct.nil? && operand[1].between?(0, struct.fields.length - 1)
        end

        # NEW_ARRAYは [配列型表の添字, 要素数]。要素数は0以上(ADR 0017)。
        def check_array_operand(operand, index)
          valid = operand.is_a?(Array) && operand.length == 2 && operand.all?(Integer) &&
                  operand[0].between?(0, @program.array_types.length - 1) && operand[1] >= 0
          return if valid

          fail_at(index, "LUMA-V002", "NEW_ARRAY operand #{operand.inspect} is not [array type, count]")
        end

        # NEW_VARIANT・IS_VARIANTは [列挙型表の添字, コンストラクタの添字]、GET_VARIANT_FIELDはさらに引数の添字(ADR 0018)。
        def check_variant_operand(operand, index, kind)
          size = kind == :variant ? 2 : 3
          return if variant_operand?(operand, size)

          fail_at(index, "LUMA-V002", "variant operand #{operand.inspect} is not valid " \
                                      "(#{kind == :variant ? '[enum, variant]' : '[enum, variant, field]'})")
        end

        def variant_operand?(operand, size)
          return false unless operand.is_a?(Array) && operand.length == size && operand.all?(Integer)

          variant = variant_at(operand)
          !variant.nil? && (size == 2 || operand[2].between?(0, variant[1].length - 1))
        end

        def variant_at(operand)
          enum = @program.enums[operand[0]] if operand[0] >= 0
          enum.variants[operand[1]] if enum && operand[1] >= 0
        end

        # CONCATの部分の個数。1以上の整数。
        def check_count(instruction, index)
          operand = instruction.operand
          return if operand.is_a?(Integer) && operand >= 1

          fail_at(index, "LUMA-V002", "#{instruction.opcode} operand #{operand.inspect} must be a positive integer")
        end

        # 分岐先は同じコード領域の命令番号だけ(命令境界)。関数の外・負数・整数でない値は拒否する。
        def check_target(index, target, region)
          return if target.is_a?(Integer) && region.range.cover?(target)

          fail_at(index, "LUMA-V007", "branch target #{target.inspect} is not an instruction of the same function")
        end

        def check_call_operand(operand, index)
          unless operand.is_a?(Array) && operand.length == 2 && operand.all?(Integer)
            fail_at(index, "LUMA-V002", "CALL operand must be [function, argc]")
          end
          function = @program.functions[operand[0]] if operand[0] >= 0
          fail_at(index, "LUMA-V002", "CALL function #{operand[0]} is not in the function table") unless function
          return if operand[1] == function.arity

          fail_at(index, "LUMA-V010",
                  "CALL argc #{operand[1]} differs from #{function.name.inspect} arity #{function.arity}")
        end
      end
    end
  end
end

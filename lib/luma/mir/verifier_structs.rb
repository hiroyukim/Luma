# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # 構造体命令の型検査(ADR 0035)。TypeChecksが使う(@types・@value_types・fail_block・expect_type はVerifier側)。
      module StructChecks
        private

        # Ref型と即値型の取り違えは M013、フィールドの型・個数・位置の不一致は M015。他の値の型の不一致(returnなど)は M008。
        def check_struct_types(block, instruction)
          case instruction
          when NewStruct then check_new_struct(block, instruction)
          when FieldGet then check_field_get(block, instruction)
          else check_enum_types(block, instruction)
          end
        end

        def check_new_struct(block, instruction)
          declared = struct_fields(block, instruction, instruction.type, "new_struct result")
          unless declared.length == instruction.fields.length
            message = "new_struct of #{@types.name_of(instruction.type)} has #{instruction.fields.length} " \
                      "field value(s), expected #{declared.length}"
            fail_block(block, "LUMA-M015", message, instruction)
          end
          declared.zip(instruction.fields).each do |(name, type), value|
            expect_field(block, instruction, @value_types.fetch(value), type, "field '#{name}'")
          end
        end

        def check_field_get(block, instruction)
          object_type = @value_types.fetch(instruction.object)
          declared = struct_fields(block, instruction, object_type, "get_field operand")
          name, type = declared[instruction.index] if instruction.index.between?(0, declared.length - 1)
          unless name == instruction.field
            fail_block(block, "LUMA-M015", "struct #{@types.name_of(object_type)} has no field " \
                                           "#{instruction.field.inspect} at index #{instruction.index}", instruction)
          end
          expect_field(block, instruction, instruction.type, type, "get_field result")
        end

        # 構造体型の宣言順のフィールド。構造体型でなければ M013。
        def struct_fields(block, instruction, type, what)
          fields = @types.fields_of(type)
          return fields if fields

          fail_block(block, "LUMA-M013", "#{what} has type #{@types.display_name(type)}, expected a struct reference",
                     instruction)
        end

        def expect_field(block, instruction, actual, expected, what)
          return if actual == expected

          fail_block(block, "LUMA-M015", "#{what} has type #{@types.display_name(actual)}, but the declared field " \
                                         "type is #{@types.display_name(expected)}", instruction)
        end
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # 列挙型命令の型検査(ADR 0039)。TypeChecksが使う(@types・@value_types・fail_block・expect_type はVerifier側)。
      module EnumChecks
        private

        # Ref型と即値型の取り違え(列挙型でない値)は M013、コンストラクタ・payloadの型・個数・位置の不一致は M016。
        # IsVariant の結果がBoolでないなどの値の型の不一致は M008。
        def check_enum_types(block, instruction)
          case instruction
          when NewVariant then check_new_variant(block, instruction)
          when IsVariant
            variants = enum_variants(block, instruction, @value_types.fetch(instruction.value), "is_variant operand")
            check_constructor(block, instruction, variants)
            expect_type(block, instruction, instruction.type, @types.id_of(:Bool), "is_variant result")
          when VariantField then check_variant_field(block, instruction)
          end
        end

        def check_new_variant(block, instruction)
          variants = enum_variants(block, instruction, instruction.type, "new_variant result")
          _name, declared = check_constructor(block, instruction, variants)
          unless declared.length == instruction.fields.length
            fail_block(block, "LUMA-M016", "new_variant #{instruction.constructor} has #{instruction.fields.length} " \
                                           "payload value(s), expected #{declared.length}", instruction)
          end
          declared.zip(instruction.fields).each_with_index do |(type, value), index|
            expect_payload(block, instruction, @value_types.fetch(value), type, "payload #{index}")
          end
        end

        def check_variant_field(block, instruction)
          object_type = @value_types.fetch(instruction.value)
          variants = enum_variants(block, instruction, object_type, "variant_field operand")
          _name, declared = check_constructor(block, instruction, variants)
          unless instruction.index.between?(0, declared.length - 1)
            fail_block(block, "LUMA-M016", "constructor #{instruction.constructor} of #{@types.name_of(object_type)} " \
                                           "has no payload at index #{instruction.index}", instruction)
          end
          expect_payload(block, instruction, instruction.type, declared[instruction.index], "variant_field result")
        end

        # 列挙型の宣言順の [コンストラクタ名, payloadの型] の列。列挙型でなければ M013。
        def enum_variants(block, instruction, type, what)
          variants = @types.variants_of(type)
          return variants if variants

          fail_block(block, "LUMA-M013", "#{what} has type #{@types.display_name(type)}, expected an enum reference",
                     instruction)
        end

        # 命令の variant の位置が範囲内で、名前が宣言と一致するか。一致すれば宣言の [名前, payloadの型の列]。
        def check_constructor(block, instruction, variants)
          declared = variants[instruction.variant] if instruction.variant.between?(0, variants.length - 1)
          return declared if declared && declared.first == instruction.constructor

          fail_block(block, "LUMA-M016", "enum has no constructor #{instruction.constructor.inspect} at index " \
                                         "#{instruction.variant}", instruction)
        end

        def expect_payload(block, instruction, actual, expected, what)
          return if actual == expected

          fail_block(block, "LUMA-M016", "#{what} has type #{@types.display_name(actual)}, but the declared payload " \
                                         "type is #{@types.display_name(expected)}", instruction)
        end
      end
    end
  end
end

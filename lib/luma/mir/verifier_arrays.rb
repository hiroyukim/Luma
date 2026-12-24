# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # 配列命令の型検査(ADR 0033)。TypeChecksが使う(@types・@value_types・fail_block・expect_type はVerifier側)。
      module ArrayChecks
        private

        # Ref型と即値型の取り違えは M013、要素型の不一致は M014、添字・Unitの結果などの値の型の不一致は M008。
        def check_array_types(block, instruction)
          case instruction
          when NewArray then check_new_array(block, instruction)
          when ArrayGet
            element = element_type(block, instruction, instruction.array)
            expect_element(block, instruction, instruction.type, element, "array_get result")
            check_index(block, instruction)
          when ArrayPush, ArraySet then check_array_write(block, instruction)
          else check_struct_types(block, instruction)
          end
        end

        def check_index(block, instruction)
          expect_type(block, instruction, @value_types.fetch(instruction.index), @types.id_of(:Int), "array index")
        end

        def check_new_array(block, instruction)
          element = array_element(block, instruction, instruction.type, "new_array result")
          instruction.elements.each do |value|
            expect_element(block, instruction, @value_types.fetch(value), element, "array element")
          end
        end

        def check_array_write(block, instruction)
          element = element_type(block, instruction, instruction.array)
          expect_element(block, instruction, @value_types.fetch(instruction.value), element, "stored array element")
          check_index(block, instruction) if instruction.is_a?(ArraySet)
          expect_type(block, instruction, instruction.type, @types.id_of(:Unit), "array write result")
        end

        # 配列オペランドの要素型。配列(Ref[Array[T]])でなければ M013。
        def element_type(block, instruction, array)
          array_element(block, instruction, @value_types.fetch(array), "array operand")
        end

        def array_element(block, instruction, type, what)
          element = @types.element_of(type) if @types.heap_ref?(type)
          return element if element

          fail_block(block, "LUMA-M013", "#{what} has type #{@types.display_name(type)}, expected Ref[Array[T]]",
                     instruction)
        end

        def expect_element(block, instruction, actual, element, what)
          return if actual == element

          fail_block(block, "LUMA-M014", "#{what} has type #{@types.display_name(actual)}, but the array element " \
                                         "type is #{@types.display_name(element)}", instruction)
        end
      end
    end
  end
end

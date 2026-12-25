# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 定数・ローカルの読み出しの型と、比較できない型の判定。Effectsが使う。
      module ValueEffects
        private

        def constant_type(index, instruction)
          value = @program.constants[instruction.operand]
          case value
          when Integer then :Int
          when true, false then :Bool
          when UNIT then :Unit
          when String then string_constant_type(index, instruction, value)
          else fail_at(index, "LUMA-V002", "constant #{instruction.operand} has an unsupported value #{value.inspect}")
          end
        end

        # 文字列定数はUTF-8として正しいものだけ(BytesはBINARY。定数にはできない)。
        def string_constant_type(index, instruction, value)
          return :String if value.encoding == Encoding::UTF_8 && value.valid_encoding?

          fail_at(index, "LUMA-V002", "constant #{instruction.operand} is not valid UTF-8 text")
        end

        def local_type(index, instruction, locals)
          locals[instruction.operand] ||
            fail_at(index, "LUMA-V009", "local #{instruction.operand} may be read before it is assigned")
        end

        # 構造体・配列・列挙型・関数型は参照や閉包なので、==/!= で比較しない(ADR 0013・0017・0018・0021)。
        def opaque_type?(type)
          struct_type?(type) || Types.array?(type) || Types.map?(type) || enum_type?(type) || Types.function?(type)
        end
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  class VM
    # 文字列の連結(ADR 0012)と構造体命令(ADR 0013)。VMが使う。
    module ValueOps
      include ArrayOps
      include MapOps
      include BytesOps

      ENUM_OPCODES = %i[NEW_VARIANT IS_VARIANT GET_VARIANT_FIELD].freeze

      private

      # 文字列・Bytes定数は実行時にヒープへ割り当てる(定数表自体はRubyの値のまま)。
      def load_constant(value)
        value.is_a?(String) ? allocate_text(value) : value
      end

      # 割当てを伴う命令は、オペランドを値スタックに残したまま割り当てる(回収されない)。後で取り除く。
      def concat(count)
        parts = @stack.last(count).map { |ref| @heap.string(ref) }
        result = @heap.allocate_string(Builtins.concat(parts))
        @stack.pop(count)
        push(result)
      end

      # 引数1個の組込み命令。引数がObjRefなら中身へ戻して適用し、結果がString/Bytesならヒープへ割り当てる。
      def builtin(opcode, program, index)
        return resource_op(opcode, program.spans[index]) if Builtins::HOST_OPCODES.include?(opcode)
        return bytes_op(program, program.instructions[index], program.spans[index]) if bytes_opcode?(opcode)
        return Builtins.exit!(@stack.last, program.spans[index]) if opcode == Builtins::EXIT_OPCODE # ADR 0073
        return fd_op(opcode) if Builtins::FD_OPCODES.include?(opcode)

        operand = @stack.last
        value = operand.is_a?(ObjRef) ? @heap.string(operand) : operand
        result = Builtins.apply(opcode, value)
        @stack.pop
        push(allocate_result(result))
      end

      def bytes_opcode?(opcode) = Builtins::BYTES_OPCODES.include?(opcode)

      def allocate_text(text)
        text.encoding == Encoding::BINARY ? @heap.allocate_bytes(text) : @heap.allocate_string(text)
      end

      def compound_op(program, ins, index)
        return struct_op(program, ins) if %i[NEW_STRUCT GET_FIELD].include?(ins.opcode)
        return enum_op(program, ins, program.spans[index]) if ENUM_OPCODES.include?(ins.opcode)
        return map_op(program, ins) if MapOps::OPCODES.include?(ins.opcode)

        array_op(program, ins, program.spans[index])
      end

      # 列挙型命令(ADR 0018)。生成は引数の値をn個取り出し、判定と引数の読み出しは値を1個取り出す。
      def enum_op(program, ins, span)
        enum = program.enums[ins.operand[0]]
        variant = enum.variants[ins.operand[1]]
        case ins.opcode
        when :NEW_VARIANT then new_variant(enum, variant)
        when :IS_VARIANT then push(variant_of(@stack.pop) == [enum.name, variant[0]])
        else push(variant_field(enum, variant, ins.operand[2], span))
        end
      end

      def new_variant(enum, variant)
        count = variant[1].length
        ref = @heap.allocate_enum(enum.name, variant[0], @stack.last(count))
        @stack.pop(count)
        push(ref)
      end

      def variant_of(ref) = @heap.fetch(ref).payload

      # 検証は変種までは証明できない。コンパイラは判定の後にだけ読むが、手書きの列でも安全にtrapする。
      def variant_field(enum, variant, position, span)
        object = @heap.fetch(@stack.pop)
        unless object.payload == [enum.name, variant[0]]
          raise Trap.variant_mismatch(span, "#{enum.name}.#{variant[0]}", object.payload.join("."))
        end

        object.fields.fetch(position)
      end

      # 生成: 宣言順のフィールド値をn個取り出す。参照: 値のフィールドを、宣言順の添字で読む。
      def struct_op(program, ins)
        if ins.opcode == :NEW_STRUCT
          type = program.structs[ins.operand]
          ref = @heap.allocate_struct(type.name, @stack.last(type.fields.length))
          @stack.pop(type.fields.length)
          push(ref)
        else
          push(@heap.fields(@stack.pop).fetch(ins.operand[1]))
        end
      end
    end
  end
end

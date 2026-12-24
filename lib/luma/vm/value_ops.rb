# frozen_string_literal: true

module Luma
  class VM
    # 文字列の連結(ADR 0012)と構造体命令(ADR 0013)。VMが使う。
    module ValueOps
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

        operand = @stack.last
        value = operand.is_a?(ObjRef) ? @heap.string(operand) : operand
        result = Builtins::STREAM_OPCODES.include?(opcode) ? stream_op(opcode, value) : Builtins.apply(opcode, value)
        @stack.pop
        push(allocate_result(result))
      end

      def allocate_text(text)
        text.encoding == Encoding::BINARY ? @heap.allocate_bytes(text) : @heap.allocate_string(text)
      end

      def compound_op(program, ins, index)
        return struct_op(program, ins) if %i[NEW_STRUCT GET_FIELD].include?(ins.opcode)
        return enum_op(program, ins, program.spans[index]) if ENUM_OPCODES.include?(ins.opcode)

        array_op(ins, program.spans[index])
      end

      # 配列命令(ADR 0017)。オペランドは値スタックに残したまま処理し、最後に取り除く。範囲外は命令のSpanでtrap。
      def array_op(ins, span)
        case ins.opcode
        when :NEW_ARRAY then new_array(ins.operand[1])
        when :INDEX_GET then index_get(span)
        when :ARRAY_PUSH then array_push
        when :ARRAY_LEN then push(@heap.fields(@stack.pop).length) # `each` の反復が使う(ADR 0021)
        else array_set(span)
        end
      end

      def new_array(count)
        ref = @heap.allocate_array(@stack.last(count))
        @stack.pop(count)
        push(ref)
      end

      def index_get(span)
        array, position = @stack.last(2)
        element = @heap.fields(array).fetch(checked_position(array, position, span))
        @stack.pop(2)
        push(element)
      end

      def array_push
        array, value = @stack.last(2)
        @heap.array_push(array, value)
        @stack.pop(2)
        push(UNIT)
      end

      def array_set(span)
        array, position, value = @stack.last(3)
        @heap.array_set(array, checked_position(array, position, span), value)
        @stack.pop(3)
        push(UNIT)
      end

      def checked_position(array, position, span)
        length = @heap.fields(array).length
        raise Trap.index_out_of_range(span, position, length) unless position.between?(0, length - 1)

        position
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

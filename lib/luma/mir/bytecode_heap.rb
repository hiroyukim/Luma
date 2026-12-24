# frozen_string_literal: true

module Luma
  module MIR
    class BytecodeGen
      # 文字列・配列(ヒープ値)の命令の出力(ADR 0030・0033)。BytecodeGenが使う(@slots・@array_types・emit・MEASURES は
      # BytecodeGen側)。
      module HeapOps
        private

        # ヒープ命令(ADR 0030)。結果のObjRefは値のslotに入る。slotはフレームのローカルなので、VMのGCルートになる
        # (オペランドもslotにあるので、割当て中に回収されない)。
        def generate_heap_operation(instruction, span)
          case instruction
          when Concat
            instruction.parts.each { |part| emit(:LOAD_LOCAL, @slots.fetch(part), span) }
            emit(:CONCAT, instruction.parts.length, span)
          when ToS
            emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
            emit(:TO_S, nil, span)
          when StrMeasure
            emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
            emit(MEASURES.fetch(instruction.op), nil, span)
          else generate_array_operation(instruction, span)
          end
        end

        # 配列(ADR 0033)。オペランドを評価順(対象・添字・値)に積み、VM命令1つにする。範囲の検査はVMの命令が行う。
        # 結果(ObjRef・要素・Unit)は値のslotに入る。配列型表は、使った型を現れた順に並べる(NEW_ARRAY が添字で参照する)。
        def generate_array_operation(instruction, span)
          case instruction
          when NewArray
            instruction.elements.each { |element| emit(:LOAD_LOCAL, @slots.fetch(element), span) }
            emit(:NEW_ARRAY, [array_type_index(instruction.type), instruction.elements.length], span)
          when ArrayGet then emit_operands(instruction, :INDEX_GET, %i[array index], span)
          when ArrayPush then emit_operands(instruction, :ARRAY_PUSH, %i[array value], span)
          when ArraySet then emit_operands(instruction, :ARRAY_SET, %i[array index value], span)
          end
        end

        def emit_operands(instruction, opcode, fields, span)
          fields.each { |field| emit(:LOAD_LOCAL, @slots.fetch(instruction.public_send(field)), span) }
          emit(opcode, nil, span)
        end

        def array_type_index(type)
          name = type_name(type)
          @array_types << name unless @array_types.include?(name)
          @array_types.index(name)
        end
      end
    end
  end
end

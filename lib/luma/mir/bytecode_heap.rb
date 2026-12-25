# frozen_string_literal: true

module Luma
  module MIR
    class BytecodeGen
      # 文字列・配列・構造体・列挙型(ヒープ値)の命令の出力(ADR 0030・0033・0035・0039)。BytecodeGenが使う(@slots・@array_types・@struct_ids・
      # @value_types・emit・MEASURES は BytecodeGen側)。
      module HeapOps
        private

        def bytecode_program(functions)
          Bytecode::Program.new(instructions: @instructions, constants: @constants, spans: @spans, functions: functions,
                                top_locals: 0, array_types: @array_types, structs: struct_table, enums: enum_table,
                                block_types: @block_types)
        end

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
          else generate_struct_operation(instruction, span)
          end
        end

        # 構造体(ADR 0035)。フィールドの値を宣言順に積んで NEW_STRUCT、対象を積んで GET_FIELD [構造体表の添字, フィールドの位置]。
        # 構造体表(Bytecode::Program#structs)は generate が型表から作る。結果(ObjRef・フィールドの値)は値のslotに入る。
        def generate_struct_operation(instruction, span)
          case instruction
          when NewStruct
            instruction.fields.each { |field| emit(:LOAD_LOCAL, @slots.fetch(field), span) }
            emit(:NEW_STRUCT, struct_table_index(instruction.type), span)
          when FieldGet
            emit(:LOAD_LOCAL, @slots.fetch(instruction.object), span)
            emit(:GET_FIELD, [struct_table_index(@value_types.fetch(instruction.object)), instruction.index], span)
          else generate_enum_operation(instruction, span)
          end
        end

        # 列挙型(ADR 0039)。payloadを宣言順に積んで NEW_VARIANT [列挙型表の添字, コンストラクタの位置]、対象を積んで IS_VARIANT・
        # GET_VARIANT_FIELD [列挙型表の添字, コンストラクタの位置, payloadの位置]。列挙型表(Bytecode::Program#enums)は generate が型表から作る。
        def generate_enum_operation(instruction, span)
          case instruction
          when NewVariant
            instruction.fields.each { |field| emit(:LOAD_LOCAL, @slots.fetch(field), span) }
            emit(:NEW_VARIANT, [enum_table_index(instruction.type), instruction.variant], span)
          when IsVariant
            emit(:LOAD_LOCAL, @slots.fetch(instruction.value), span)
            emit(:IS_VARIANT, [enum_table_index(@value_types.fetch(instruction.value)), instruction.variant], span)
          when VariantField then emit_variant_field(instruction, span)
          else generate_defer_operation(instruction, span)
          end
        end

        def emit_variant_field(instruction, span)
          emit(:LOAD_LOCAL, @slots.fetch(instruction.value), span)
          enum = enum_table_index(@value_types.fetch(instruction.value))
          emit(:GET_VARIANT_FIELD, [enum, instruction.variant, instruction.index], span)
        end

        # 列挙型表。型表にある列挙型を、表の順に、宣言順の [コンストラクタ名, payloadの型の列] で並べる。
        def enum_table
          @enum_ids.map do |id|
            variants = @types.variants_of(id).map { |name, types| [name, types.map { |type| type_name(type) }] }
            Bytecode::EnumType.new(name: type_name(id).to_s, variants: variants)
          end
        end

        def enum_table_index(type) = @enum_ids.index(type)

        # 構造体表(ADR 0035)。型表にある構造体を、表の順(フィールドの型が先)に、宣言順の [フィールド名, 型] で並べる。
        def struct_table
          @struct_ids.map do |id|
            fields = @types.fields_of(id).map { |name, type| [name, type_name(type)] }
            Bytecode::StructType.new(name: type_name(id).to_s, fields: fields)
          end
        end

        def struct_table_index(type) = @struct_ids.index(type)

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

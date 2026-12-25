# frozen_string_literal: true

module Luma
  module MIR
    class Interpreter
      # ヒープ命令(文字列・配列・構造体、ADR 0030・0033・0035)の実行。Interpreterが使う(自作Heapは @heap)。
      module HeapOps
        private

        # phiは enter_phis が入れるので、ここでは何もしない。割当ては、オペランドを値環境(ルート)に置いたまま行う。
        # 回収は割当ての前なので、結果のObjRefは回収されない。
        def heap_step(instruction, values)
          case instruction
          when NewString then values[instruction.dest] = @heap.allocate_string(instruction.value)
          when Concat then values[instruction.dest] = @heap.allocate_string(concat_text(instruction, values))
          when ToS then values[instruction.dest] = allocate_display(instruction, values)
          when StrMeasure then values[instruction.dest] = measure(instruction.op, source_text(instruction, values))
          else array_step(instruction, values)
          end
        end

        # 配列(ADR 0033)。要素は即値かObjRefで、配列オブジェクトの fields に持つ(GCが走査する)。範囲外はこの命令がtrapする。
        # 割当て(NewArray)は、要素を値環境(ルート)に置いたまま行う。
        def array_step(instruction, values)
          case instruction
          when NewArray then values[instruction.dest] = allocate_array(instruction, values)
          when ArrayGet then values[instruction.dest] = array_get(instruction, values)
          when ArrayPush
            @heap.array_push(values.fetch(instruction.array), values.fetch(instruction.value))
            values[instruction.dest] = UNIT
          when ArraySet
            @heap.array_set(values.fetch(instruction.array), checked_index(instruction, values),
                            values.fetch(instruction.value))
            values[instruction.dest] = UNIT
          else struct_step(instruction, values)
          end
        end

        # 構造体(ADR 0035)。フィールド(即値かObjRef)は構造体オブジェクトの fields に持つ(GCが走査する)。割当て(NewStruct)は、
        # フィールドの値を値環境(ルート)に置いたまま行う。フィールドの読み出しはtrapしない。
        def struct_step(instruction, values)
          case instruction
          when NewStruct
            fields = instruction.fields.map { |field| values.fetch(field) }
            values[instruction.dest] = @heap.allocate_struct(@types.name_of(instruction.type).to_s, fields)
          when FieldGet then values[instruction.dest] =
                               @heap.fields(values.fetch(instruction.object)).fetch(instruction.index)
          else variant_step(instruction, values)
          end
        end

        # 列挙型(ADR 0039)。payload(即値かObjRef)は列挙値オブジェクトの fields に持つ(GCが走査する)。割当て(NewVariant)は、
        # payloadの値を値環境(ルート)に置いたまま行う。判定はtrapしない。読み出しは、別の変種ならtrapする(LUMA-R004。VMと同じ)。
        def variant_step(instruction, values)
          case instruction
          when NewVariant
            fields = instruction.fields.map { |field| values.fetch(field) }
            values[instruction.dest] = @heap.allocate_enum(@types.name_of(instruction.type).to_s,
                                                           instruction.constructor, fields)
          when IsVariant then values[instruction.dest] = variant_name(values.fetch(instruction.value)) ==
                                                         instruction.constructor
          when VariantField then values[instruction.dest] = variant_payload(instruction, values)
          else defer_step(instruction, values)
          end
        end

        def variant_name(ref) = @heap.fetch(ref).payload.last

        def variant_payload(instruction, values)
          object = @heap.fetch(values.fetch(instruction.value))
          unless object.payload.last == instruction.constructor
            raise Luma::Trap.variant_mismatch(instruction.span, "#{object.payload.first}.#{instruction.constructor}",
                                              object.payload.join("."))
          end

          object.fields.fetch(instruction.index)
        end

        def allocate_array(instruction, values)
          @heap.allocate_array(instruction.elements.map { |element| values.fetch(element) })
        end

        def array_get(instruction, values)
          array = values.fetch(instruction.array)
          @heap.fields(array).fetch(checked_index(instruction, values))
        end

        # 対象・添字・値はすべて評価済み。ここで初めて範囲を検査する(ADR 0017)。
        def checked_index(instruction, values)
          length = @heap.fields(values.fetch(instruction.array)).length
          index = values.fetch(instruction.index)
          raise Luma::Trap.index_out_of_range(instruction.span, index, length) unless index.between?(0, length - 1)

          index
        end

        def concat_text(instruction, values)
          Builtins.concat(instruction.parts.map { |part| text_of(values.fetch(part)) })
        end

        def allocate_display(instruction, values)
          @heap.allocate_string(Builtins.display(source_text(instruction, values)))
        end

        def source_text(instruction, values) = text_of(values.fetch(instruction.source))

        # ObjRefは中身の文字列へ戻す。即値(Int/Bool/Unit)はそのまま。
        def text_of(value) = value.is_a?(ObjRef) ? @heap.string(value) : value

        def measure(operator, text) = operator == :bytesize ? text.bytesize : text.length
      end
    end
  end
end

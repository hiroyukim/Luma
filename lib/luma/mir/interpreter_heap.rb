# frozen_string_literal: true

module Luma
  module MIR
    class Interpreter
      # ヒープ命令(文字列、ADR 0030)の実行。Interpreterが使う(自作Heapは @heap)。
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
          end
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

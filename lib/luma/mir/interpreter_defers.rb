# frozen_string_literal: true

module Luma
  module MIR
    class Interpreter
      # 登録済みのdefer。本体の関数と、登録時の値の写し(本体の仮引数の順)。
      Deferred = Struct.new(:callee, :arguments)

      # deferの登録・実行と、資源の開閉(ADR 0020・0048)。Interpreterが使う(@frames・@functions・@resources・@heapはInterpreter側)。
      module Defers
        private

        # 関数を実行し、終わり方(値・return・Err伝播・trap)によらず、登録済みのdeferを逆順に実行する。戻り値は値環境(ルート)に
        # 残したまま本体を動かす。本体の失敗は、最初の失敗(元のtrap。無ければ最初に失敗した本体)に付加する。元が値の返却なら、
        # 失敗した本体のtrapが主になり、値は捨てる(ADR 0020 3)。呼出しごとのRubyのフレームを増やさないよう、`call` と
        # `execute` の間の1段だけにする(再帰の上限1000がRubyのスタックに収まるように)。
        def run_frame(function, frame)
          value = begin
            execute(function, frame)
          rescue Luma::Trap => e
            raise run_defers(frame, e)
          end
          failure = run_defers(frame, nil)
          raise failure if failure

          value
        end

        # 後に登録したものから実行する。本体がtrapしても残りは実行し、最初の失敗に付加して返す(失敗が無ければnil)。
        # 本体から呼んだ関数のtrapは、その関数のdeferを先に実行して(巻き戻し)からここへ届く。
        def run_defers(frame, failure)
          until frame.defers.empty?
            deferred = frame.defers.pop
            begin
              call_body(@functions.fetch(deferred.callee), deferred.arguments)
            rescue Luma::Trap => e
              failure = failure ? failure.attach(e) : e
            end
          end
          failure
        end

        # 本体は、VMではフレームの中で動くので、呼出しの深さを増やさない(上限 R002 の発生位置をそろえる)。値環境とローカルは別。
        def call_body(function, arguments)
          frame = Frame.new({}, function.params.zip(arguments).to_h, [])
          @frames.push(frame)
          begin
            run_frame(function, frame)
          ensure
            @frames.pop
          end
        end

        def values_of(ids, values) = ids.map { |id| values.fetch(id) }

        # 呼出しの [呼び先, 評価済みの引数, Span]。呼出し自体は step の中で行う(Rubyのフレームを増やさない)。
        def call_operands(instruction, values)
          [@functions.fetch(instruction.callee), arguments_of(instruction, values), instruction.span]
        end

        def arguments_of(instruction, values) = values_of(instruction.arguments, values)

        # DeferPush(登録)と ResourceOp(資源の開閉)。
        def defer_step(instruction, values)
          case instruction
          when DeferPush then register_defer(instruction, values)
          when ResourceOp then values[instruction.dest] = resource_step(instruction, values)
          when MakeBlock, ArrayLen then values[instruction.dest] = block_step(instruction, values)
          end
        end

        # 本体は登録時の値の写しを持つだけで、実行しない。実行は関数の終了時(run_defers)。
        def register_defer(instruction, values)
          @frames.last.defers.push(Deferred.new(instruction.callee, arguments_of(instruction, values)))
          values[instruction.dest] = UNIT
        end

        # 資源の開閉。開いていないハンドルのcloseはtrap(LUMA-R005。VMと同じ)。
        def resource_step(instruction, values)
          operand = values.fetch(instruction.source)
          return @resources.open(text_of(operand)) if instruction.op == :open

          raise Luma::Trap.invalid_resource(instruction.span, operand) unless @resources.open?(operand)

          @resources.close(operand)
          UNIT
        end
      end
    end
  end
end

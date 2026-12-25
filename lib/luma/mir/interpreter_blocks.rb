# frozen_string_literal: true

module Luma
  module MIR
    class Interpreter
      # 閉包(ADR 0052)。本体の関数と、それを作ったフレームのローカル(共有する値の置き場)の組。ヒープの値ではない。
      # 作ったフレームは、閉包を受けた関数の呼出しの間ずっと @frames にあり、そのローカルがGCのルートなので、閉包は別のルートを持たない。
      Closure = Struct.new(:function, :owner) do
        def to_s = "<block #{function.name}>"
        alias_method :inspect, :to_s
      end

      # ブロックの本体のフレームのローカル。本体の captures は、作ったフレームのローカルをそのまま読み書きし(コピーしない)、
      # それ以外(引数・本体だけのローカル)は本体のフレームが持つ。GCのルートは本体自身の分だけ(共有分は作ったフレームが持つ)。
      class BlockLocals
        def initialize(own, captures, owner)
          @own = own
          @captures = captures.to_set
          @owner = owner
        end

        def fetch(symbol) = @captures.include?(symbol) ? @owner.fetch(symbol) : @own.fetch(symbol)

        def []=(symbol, value)
          @captures.include?(symbol) ? @owner[symbol] = value : @own[symbol] = value
        end

        def each_value(&) = @own.each_value(&)
      end

      # doブロックの閉包の作成と呼出し(ADR 0052)。Interpreterが使う(@frames・@depth・@functions はInterpreter側)。
      module Blocks
        private

        # 閉包を作る MakeBlock は、いま動いているフレームのローカルを共有する。ArrayLen は配列の長さを読む。CallBlock は、再帰の深さが
        # Rubyのスタックに収まるよう、Interpreter#step が直接 call_block を呼ぶ(関数の Call と同じ段数にする)。
        def block_step(instruction, values)
          return @heap.fields(values.fetch(instruction.array)).length if instruction.is_a?(ArrayLen)

          Closure.new(@functions.fetch(instruction.callee), @frames.last.locals)
        end

        # 呼出しの深さは、関数の呼出しと同じ上限(R002)で数える(VMのCALL_BLOCKと同じ。位置は呼出し式)。本体は、作ったフレームの
        # ローカルを共有する新しいフレームで動く。
        def call_block(instruction, values)
          raise Luma::Trap.stack_overflow(instruction.span) if @depth >= MAX_CALL_DEPTH

          closure = values.fetch(instruction.closure)
          function = closure.function
          own = function.params.zip(values_of(instruction.arguments, values)).to_h
          frame = Frame.new({}, BlockLocals.new(own, function.captures, closure.owner), [])
          @depth += 1
          @frames.push(frame)
          begin
            run_frame(function, frame)
          ensure
            @frames.pop
            @depth -= 1
          end
        end
      end
    end
  end
end

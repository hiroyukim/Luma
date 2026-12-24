# frozen_string_literal: true

module Luma
  class VM
    # deferの登録・実行と、終了の全経路(return・Err伝播・trap)での巻き戻し(ADR 0020)。VMが使う。
    # 実行は、関数の終了時に登録の逆順。本体がtrapしても残りを実行し、最初の失敗に付加する。
    module Defers
      private

      # 登録時点のローカルの写しと本体の入口を残し、本体を飛ばして続ける(本体は関数の終了時に実行する)。
      def register_defer(ins, index)
        frame = @frames.last
        (frame.defers ||= []) << Deferred.new(index + 1, frame.locals.dup)
        ins.operand + 1
      end

      # 戻り値は値スタックの先頭(deferの実行中も根として残る)に置いたまま、登録済みのdeferを逆順に実行してから
      # 呼出し元の次の命令へ戻る。deferが失敗したらその失敗を投げる(残りのフレームは呼出し側が巻き戻す)。
      def return_from_call(program)
        frame = @frames.last
        failure = run_defers(program, frame, nil)
        raise failure if failure

        @frames.pop.return_pc
      end

      # 先頭のフレームからkeep個になるまで、各フレームのdeferを実行しながら巻き戻す。途中の値は捨てる。
      # 巻き戻し中の追加のtrapは、最初のtrapに付加する。最終的な(付加済みの)Trapを返す。
      def unwind(program, failure, keep)
        while @frames.length > keep
          frame = @frames.last
          @stack.slice!(frame.base..)
          failure = run_defers(program, frame, failure)
          @frames.pop
        end
        failure
      end

      # frameの登録済みdeferを、後に登録したものから実行する。本体がtrapしても残りを続け、最初の失敗(failure。
      # 無ければ最初に起きた追加のtrap)に付加して返す。失敗が無ければnil。
      def run_defers(program, frame, failure)
        depth = @frames.length # frameはこの時点の先頭。本体から呼ばれた関数のフレームは、これより上に積まれる
        until frame.defers.nil? || frame.defers.empty?
          deferred = frame.defers.pop
          height = @stack.length
          begin
            run_defer_body(program, frame, deferred)
          rescue Trap => e
            extra = unwind(program, e, depth)
            @stack.slice!(height..)
            failure = failure ? failure.attach(extra) : extra
          end
        end
        failure
      end

      # 本体を、登録時のローカルの写しをフレームのローカルとして、DEFER_ENDまで実行する。
      def run_defer_body(program, frame, deferred)
        (frame.parked ||= []) << frame.locals
        frame.locals = deferred.locals
        pc = deferred.entry
        pc = step(program, pc) until program.instructions[pc].opcode == :DEFER_END
      ensure
        frame.locals = frame.parked.pop
      end
    end
  end
end

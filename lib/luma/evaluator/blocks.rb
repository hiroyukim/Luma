# frozen_string_literal: true

module Luma
  class Evaluator
    # do ブロックと最小閉包(ADR 0021)。閉包は、ブロックのASTと、それを作ったときの環境(同じHash)。
    # ブロックを呼ぶと、その環境の上で本体を評価する(外側のローカルを読み書きできる)。引数と、本体で作った新しい
    # 名前は、本体が終わったら環境から取り除き(同名の外側の値は元に戻し)、ブロックの外へ出さない。
    module Blocks
      private

      # 呼出しの深さはVMのフレームと同じ数え方(関数の呼出しと同じ上限、R002)。spanは呼出し式。
      def call_block(closure, arguments, span)
        raise Trap.stack_overflow(span) if @depth >= MAX_CALL_DEPTH

        env = closure.env
        names = closure.block.params.map(&:name)
        before = env.keys
        shadowed = names.to_h { |name| [name, env.fetch(name, MISSING)] }
        saved = @env
        @env = env
        @depth += 1
        begin
          names.zip(arguments) { |name, value| env[name] = value }
          # 関数の呼出しと同じく専用のFiberで評価する(再帰がRubyのスタック上限より先に尽きないように)。
          Fiber.new { eval_node(closure.block.body) }.resume
        ensure
          @depth -= 1
          @env = saved
          leave_block(env, before, shadowed)
        end
      end

      def leave_block(env, before, shadowed)
        env.each_key.to_a.each { |name| env.delete(name) unless before.include?(name) }
        shadowed.each { |name, old| old.equal?(MISSING) ? env.delete(name) : env[name] = old }
      end

      # `array.each do |item| ... end`。長さは反復のたびに読む(VMの ARRAY_LEN と同じ)。
      def eval_each(node)
        array = eval_node(node.object)
        closure = BlockClosure.new(node.block, @env)
        index = 0
        while index < array.length
          call_block(closure, [array[index]], node.span)
          index += 1
        end
        UNIT
      end
    end
  end
end

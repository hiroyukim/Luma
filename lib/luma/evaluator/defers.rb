# frozen_string_literal: true

module Luma
  class Evaluator
    # deferの登録と、関数の終了の全経路(値・return・Err伝播・trap)での実行(ADR 0020)。
    # 状態(@env/@defers)はEvaluatorが持つ。
    module Defers
      private

      # deferは実行時に登録する(本体はまだ実行しない)。登録時点のローカルの写しを一緒に持つ(ADR 0020)。
      def eval_defer(node)
        @defers << [node.body, @env.dup]
        UNIT
      end

      # 本体の終わり方(値・return・Err伝播・trap)によらず、登録されたdeferを逆順に実行する。
      # 本体がtrapした場合は、それが元の失敗で、defer中の追加失敗は付加される。
      def run_body(definition)
        saved = @defers
        @defers = own = []
        value, failure = run_guarded(definition)
        failure = run_defers(own, failure)
        raise failure if failure

        value
      ensure
        @defers = saved
      end

      def run_guarded(definition)
        [eval_node(definition.body), nil]
      rescue ReturnSignal => e
        [e.value, nil]
      rescue Trap => e
        [nil, e]
      end

      # 後に登録したものから実行する。deferの本体がtrapしても残りは実行し、最初の失敗に付加する。
      def run_defers(list, failure)
        until list.empty?
          body, env = list.pop
          failure = run_defer_body(body, env, failure)
        end
        failure
      end

      def run_defer_body(body, env, failure)
        saved = @env
        @env = env
        eval_node(body)
        failure
      rescue Trap => e
        failure ? failure.attach(e) : e
      ensure
        @env = saved
      end
    end
  end
end

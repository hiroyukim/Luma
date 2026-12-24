# frozen_string_literal: true

module Luma
  class VM
    # GCのルート供給(設計書7節)。Heapがマーク時に呼ぶ。
    module GCRoots
      attr_reader :heap

      # 言語にグローバル変数はまだ無い。ルートの種類としてだけ用意する。
      def globals = (@globals ||= [])

      # 値スタック、全フレームのローカル(呼出し引数はここに入る)、グローバル。
      # 定数表はRubyの値だけでObjRefを持たない(CONSTが実行時に割り当てる)。タスク・チャネルはM10。
      def each_gc_root(&block)
        @stack&.each(&block)
        @frames&.each { |frame| frame_roots(frame, &block) }
        globals.each(&block)
      end

      private

      # ローカルに加えて、登録済みdeferのローカルの写しと、deferの本体の実行中に退避している本来のローカル。
      def frame_roots(frame, &block)
        frame.locals.each(&block)
        frame.defers&.each { |deferred| deferred.locals.each(&block) }
        frame.parked&.each { |locals| locals.each(&block) }
      end
    end
  end
end

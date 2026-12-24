# frozen_string_literal: true

module Luma
  class Compiler
    # 関数ごとのローカルslotの割当て。Compilerが使う(状態の @slots / @slot_count はCompilerが持つ)。
    module Slots
      private

      def start_function(param_names)
        @slots = {}
        @slot_count = 0
        param_names&.each { |name| slot_for(name) }
      end

      def slot_for(name) = @slots[name] ||= new_slot

      # 名前に結びつかない隠しslotや、同名の外側のローカルを隠す束縛のslotも、ここで割り当てる。
      def new_slot
        @slot_count += 1
        @slot_count - 1
      end
    end
  end
end

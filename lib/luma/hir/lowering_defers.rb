# frozen_string_literal: true

require_relative "walk"

module Luma
  module HIR
    # `defer do ... end`(ADR 0020・0048)。本体はHIRでは式の木のまま持ち、登録時に写し取るローカル(captures)と、本体の中だけで
    # 使うローカル(locals)に分ける。本体は関数の終了時に実行されるので、MIRで別関数に切り出す(Issue #39)。
    # capturesは「登録より前に宣言済みで、本体が(代入より先に)読む」ローカル(宣言順)。型検査が、これらは登録時に代入済みと保証している(T002・T003)。
    Defer = Data.define(:body, :captures, :locals, :type, :span)

    class Lowering
      # deferの下げ方。Loweringが使う(ローカルの表 @local_list はLoweringが持つ)。
      module Defers
        private

        def lower_defer(typed, type)
          before = @local_list.to_set(&:symbol)
          body = lower_expr(typed.children.first)
          reads = ExposedReads.of(body)
          used = Walk.symbols(body)
          captures = @local_list.map(&:symbol).select { |symbol| before.include?(symbol) && reads.include?(symbol) }
          locals = @local_list.select { |local| used.include?(local.symbol) && !captures.include?(local.symbol) }
          Defer.new(body: body, captures: captures.freeze, locals: locals.freeze, type: type, span: typed.span)
        end
      end
    end
  end
end

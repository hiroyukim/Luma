# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # deferと資源の組込みの下げ方(ADR 0020・0048)。Loweringが使う(状態はLoweringが持つ)。
      # 方式は「解放リスト」: deferは実行時に登録するので(ifやwhileの中なら実行された回数だけ)、終了の経路ごとに本体を複製せず、
      # 登録の命令(DeferPush)と、本体を切り出した別関数(defer_body)にする。関数の終了(Return・trap)は、実行時の解放リストを
      # 逆順に実行する(MIRインタプリタ・VMの意味。MIRの命令列に実行の位置は現れない)。
      module Defers
        RESOURCE_OPS = { "open_resource" => :open, "close_resource" => :close }.freeze

        private

        # 登録時の値(本体が読むローカルの写し)を先に読み、本体の関数を作って、登録の命令を置く。
        def lower_defer(expr)
          arguments = expr.captures.map do |symbol|
            define(LoadLocal, expr.span, type: local_type(symbol), local: symbol)
          end
          callee = lower_defer_body(expr)
          define(DeferPush, expr.span, type: @unit, callee: callee.symbol, name: callee.name,
                                       arguments: arguments.freeze)
        end

        def local_type(symbol) = @locals.find { |local| local.symbol == symbol }.type

        # 本体を、仮引数が登録時の写しの関数として下げる。構築中の関数の状態を退避して、終わったら戻す。
        def lower_defer_body(expr)
          @defer_count += 1
          name = "#{@function_name}$defer#{@defer_count}"
          symbol = SymbolId.new(@next_symbol)
          @next_symbol += 1
          by_symbol = @locals.to_h { |local| [local.symbol, local] }
          locals = expr.captures.map { |captured| by_symbol.fetch(captured) } + expr.locals
          body = HIR::Function.new(symbol: symbol, name: name, params: expr.captures, locals: locals,
                                   return_type: @unit, body: expr.body, span: expr.span)
          function = with_saved_function_state { lower_function(body).with(defer_body: true) }
          @defer_functions << function
          function
        end

        def with_saved_function_state
          saved = [@locals, @drafts, @live, @value_count, @current, @function_name, @defer_count, @block_count]
          yield
        ensure
          @locals, @drafts, @live, @value_count, @current, @function_name, @defer_count, @block_count = saved
        end

        def lower_resource_op(expr)
          source = lower_expr(expr.arguments.first)
          define(ResourceOp, expr.span, type: expr.type, op: RESOURCE_OPS.fetch(expr.name), source: source)
        end
      end
    end
  end
end

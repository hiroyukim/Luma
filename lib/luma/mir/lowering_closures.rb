# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # doブロックと最小閉包(Issue #40、ADR 0021・0052)の下げ方。Loweringが使う(状態はLoweringが持つ)。
      # - ブロックの本体は、deferの本体(ADR 0048)と同じく別の関数(block_body)に切り出す。ただし値の写しではなく、外側の関数のローカルを
      #   共有する(captures)。閉包は MakeBlock が作る値で、ヒープには置かない。
      # - 受ける関数の `block(x)` は、関数型のローカルを読んで CallBlock する。
      # - `each` は、配列の長さを反復のたびに読むループ(ArrayLen・ArrayGet・CallBlock)に展開する。
      # 非局所returnは無い(本体のreturnは、本体の値を返すだけ。型検査がブロックの中の return・try を拒否する)。
      module Closures
        private

        def lower_closure_node(expr)
          case expr
          when HIR::DoBlock then lower_do_block(expr)
          when HIR::BlockCall then lower_block_call(expr)
          else lower_each(expr)
          end
        end

        def lower_do_block(expr)
          callee = lower_block_body(expr)
          define(MakeBlock, expr.span, type: expr.type, callee: callee.symbol, name: callee.name)
        end

        # 本体を、仮引数がブロック引数、共有するローカルが captures の関数として下げる。構築中の関数の状態を退避して、終わったら戻す。
        def lower_block_body(expr)
          @block_count += 1
          name = "#{@function_name}$block#{@block_count}"
          symbol = SymbolId.new(@next_symbol)
          @next_symbol += 1
          by_symbol = @locals.to_h { |local| [local.symbol, local] }
          locals = expr.locals + expr.captures.map { |captured| by_symbol.fetch(captured) }
          body = HIR::Function.new(symbol: symbol, name: name, params: expr.params, locals: locals,
                                   return_type: @types.function_return(expr.type), body: expr.body, span: expr.span)
          function = with_saved_function_state { lower_function(body).with(block_body: true, captures: expr.captures) }
          @block_functions << function
          function
        end

        def lower_block_call(expr)
          arguments = expr.arguments.map { |argument| lower_expr(argument) }
          closure = define(LoadLocal, expr.span, type: local_type(expr.block), local: expr.block)
          define(CallBlock, expr.span, type: expr.type, closure: closure, arguments: arguments.freeze)
        end

        # 配列 → ブロックの順に評価(VM・評価器と同じ)。添字は隠しローカルで、長さは反復のたびに読む(ブロックがpushしても増えた分まで回る)。
        def lower_each(expr)
          span = expr.span
          array = lower_expr(expr.array)
          closure = lower_expr(expr.block)
          index = new_temp(@int)
          push(StoreLocal.new(local: index, source: define(Const, span, type: @int, value: 0), span: span))
          head, body, exit_block = Array.new(3) { new_block }
          jump(head, span)
          start(head)
          more = define(Binary, span, type: @bool, op: :lt, left: define(LoadLocal, span, type: @int, local: index),
                                      right: define(ArrayLen, span, type: @int, array: array))
          branch(more, body, exit_block, span)
          start(body)
          each_step(expr, array, closure, index)
          jump(head, span)
          start(exit_block)
          unit_value(span)
        end

        def each_step(expr, array, closure, index)
          span = expr.span
          at = define(LoadLocal, span, type: @int, local: index)
          element = define(ArrayGet, span, type: @types.function_params(expr.block.type).first, array: array, index: at)
          define(CallBlock, span, type: @unit, closure: closure, arguments: [element].freeze)
          step = define(Binary, span, type: @int, op: :add, left: define(LoadLocal, span, type: @int, local: index),
                                      right: define(Const, span, type: @int, value: 1))
          push(StoreLocal.new(local: index, source: step, span: span))
        end
      end
    end
  end
end

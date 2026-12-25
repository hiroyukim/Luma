# frozen_string_literal: true

require_relative "walk"

module Luma
  module HIR
    class Lowering
      # doブロックと最小閉包(ADR 0021・0052)の下げ方。Loweringが使う(ローカルの表 @locals・@local_list はLoweringが持つ)。
      # ブロックは、外側にすでにあるローカルを共有(captures)し、引数と本体で初めて作った名前はブロックの中だけ(locals)に置く。
      # 外へ出ないので、ブロックの後で外側が同じ名前を別の型で作ってもよい(型検査と同じ規則)。
      module Blocks
        private

        def lower_do_block(typed, type)
          node = typed.node
          scope = @locals.dup
          mark = @local_list.length
          params = block_params(node, Types.function_params(typed.type))
          body = lower_expr(typed.children.first)
          own = @local_list.slice!(mark..)
          @locals = scope
          used = Walk.symbols(body)
          captures = @local_list.map(&:symbol).select { |symbol| used.include?(symbol) }
          DoBlock.new(params: params.freeze, captures: captures.freeze, locals: own.freeze, body: body, type: type,
                      span: node.span)
        end

        # 引数は、外側の同名のローカルを隠す新しいローカル(ADR 0021 3)。型は受ける関数の関数型から決まる。
        def block_params(node, types)
          node.params.zip(types).map { |param, name| declare_local(param.name, type_id(name, param.span)) }
        end

        def lower_block_call(typed, type)
          node = typed.node
          BlockCall.new(block: local_symbol(node), arguments: lower_all(typed.children), type: type, span: node.span)
        end

        # `array.each do |x| ... end`。配列を評価してから、ブロックを作る(VM・評価器と同じ順)。
        def lower_each(typed, type)
          array, block = lower_all(typed.children)
          Each.new(array: array, block: block, type: type, span: typed.node.span)
        end
      end
    end
  end
end

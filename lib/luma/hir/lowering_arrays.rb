# frozen_string_literal: true

module Luma
  module HIR
    class Lowering
      # 配列(ADR 0017・0033)の下げ方。Loweringが使う。対象・添字・値は左から右に下げる(評価順は評価器・VMと同じ)。
      # 範囲外のtrapは実行時の振る舞いなので、HIRでは検査せず、MIRの命令が行う。
      module Arrays
        private

        def lower_array(typed, type)
          node = typed.node
          case node
          when AST::ArrayLit then ArrayLit.new(elements: lower_all(typed.children), type: type, span: node.span)
          when AST::Index then lower_index(typed, type)
          else lower_array_method(typed, type)
          end
        end

        def lower_index(typed, type)
          array, index = lower_all(typed.children)
          Index.new(array: array, index: index, type: type, span: typed.node.span)
        end

        # `push`/`set` だけ(型検査が名前と個数を検査済み)。ブロック付き(each)は `do` ブロックなので未対応。
        def lower_array_method(typed, type)
          node = typed.node
          unsupported!("method call with a block", node.span) if node.block
          array, *arguments = lower_all(typed.children)
          case node.name
          when "push" then ArrayPush.new(array: array, value: arguments.first, type: type, span: node.span)
          when "set" then ArraySet.new(array: array, index: arguments.first, value: arguments.last, type: type,
                                       span: node.span)
          else unsupported!("method '#{node.name}'", node.span)
          end
        end
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # 制御構造(if・while・短絡・除算の0判定・return)の下げ方。Loweringが使う(状態はLoweringが持つ)。
      module Control
        private

        def lower_return(expr)
          value = expr.value ? lower_expr(expr.value) : unit_value(expr.span)
          finish(Return.new(value: value, span: expr.span))
          start(new_block) # returnの後は、どこからも飛んでこない(捨てられる)
          unit_value(expr.span)
        end

        # 除数が0ならTrap終端へ。評価は左→右→0判定→除算の順で、評価器・VMと同じ。
        def guard_division(expr, left, right)
          zero = define(Const, expr.span, type: @int, value: 0)
          is_zero = define(Binary, expr.span, type: @bool, op: :eq, left: right, right: zero)
          trap, ok = Array.new(2) { new_block }
          branch(is_zero, trap, ok, expr.span)
          start(trap)
          finish(Trap.new(kind: :division_by_zero, operator: expr.op == :div ? "/" : "%", span: expr.span))
          start(ok)
          define(Binary, expr.span, type: expr.type, op: expr.op, left: left, right: right)
        end

        # a && b: aがfalseならbを評価せずfalse。a || b: aがtrueならbを評価せずtrue。
        def lower_logical(expr)
          result = new_temp(@bool)
          left = lower_expr(expr.left)
          rhs, short, join = Array.new(3) { new_block }
          and_op = expr.op == :and
          branch(left, and_op ? rhs : short, and_op ? short : rhs, expr.span)
          start(short)
          store_and_jump(result, define(Const, expr.span, type: @bool, value: !and_op), join, expr.span)
          start(rhs)
          store_and_jump(result, lower_expr(expr.right), join, expr.span)
          start(join)
          define(LoadLocal, expr.span, type: @bool, local: result)
        end

        def store_and_jump(local, value, join, span)
          push(StoreLocal.new(local: local, source: value, span: span))
          jump(join, span)
        end

        # 値を持つif(Int/Bool/Ref[String])は隠しローカルへ代入して合流する。Unit・Neverのifは、合流で値を作る。
        def lower_if(expr)
          result = [@int, @bool].include?(expr.type) || @types.heap_ref?(expr.type) ? new_temp(expr.type) : nil
          condition = lower_expr(expr.condition)
          then_block, else_block, join = Array.new(3) { new_block }
          branch(condition, then_block, else_block, expr.span)
          start(then_block)
          lower_arm(expr.then_branch, result, join, expr.span)
          start(else_block)
          lower_else(expr, result, join)
          start(join)
          result ? define(LoadLocal, expr.span, type: expr.type, local: result) : unit_value(expr.span)
        end

        def lower_else(expr, result, join)
          expr.else_branch ? lower_arm(expr.else_branch, result, join, expr.span) : jump(join, expr.span)
        end

        def lower_arm(branch, result, join, span)
          value = lower_expr(branch)
          push(StoreLocal.new(local: result, source: value, span: span)) if result
          jump(join, span)
        end

        def lower_while(expr)
          head, body, exit_block = Array.new(3) { new_block }
          jump(head, expr.span)
          start(head)
          branch(lower_expr(expr.condition), body, exit_block, expr.span)
          start(body)
          lower_expr(expr.body)
          jump(head, expr.span)
          start(exit_block)
          unit_value(expr.span)
        end
      end
    end
  end
end

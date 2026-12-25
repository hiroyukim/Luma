# frozen_string_literal: true

require_relative "lowering_blocks"
require_relative "lowering_control"
require_relative "lowering_heap"
require_relative "lowering_enums"
require_relative "lowering_defers"
require_relative "lowering_closures"

module Luma
  module MIR
    # HIRからMIRへ下げる(ADR 0027)。評価順(左から右、短絡、除数の0判定の位置)と、ゼロ除算・再帰上限のtrapを保つ。
    # - if/while/&&/|| は、ブロックとjump/branchに展開する。値を持つifと&&/||は、隠しローカル(temp)に代入して合流する
    #   (phiは#27のSSAまで使わない)。
    # - case/in は、腕ごとの IsVariant の判定とbranchに展開する(ADR 0039)。値を持つcaseは、ifと同じく隠しローカルへ代入して合流する。
    # - `/` と `%` は「除数 == 0 を比べる → branch → 0ならTrap終端、そうでなければ除算」の形にする。
    # - returnの後など、どこからも飛んでこないブロックは作らない(値のIDも使わない)。
    class Lowering
      include Blocks
      include Control
      include HeapValues
      include Variants
      include Defers
      include Closures

      def lower(hir)
        @types = hir.types
        @unit = @types.id_of(:Unit)
        @bool = @types.id_of(:Bool)
        @int = @types.id_of(:Int)
        @next_symbol = hir.symbol_count
        @defer_functions = []
        @block_functions = []
        functions = hir.functions.flat_map do |function|
          [lower_function(function), *@defer_functions.slice!(0..), *@block_functions.slice!(0..)] # 本体は、登録・作る関数の直後に置く
        end
        Program.new(types: @types, functions: functions, main: hir.main, span: hir.span)
      end

      private

      def lower_function(function)
        @function_name = function.name
        @defer_count = 0
        @block_count = 0
        @locals = function.locals.dup
        @drafts = []
        @live = []
        @value_count = 0
        entry = new_block
        entry.preds = 1
        start(entry)
        result = lower_expr(function.body)
        finish(Return.new(value: result, span: function.body.span))
        blocks = renumber(@live)
        Function.new(symbol: function.symbol, name: function.name, params: function.params, locals: @locals.freeze,
                     return_type: function.return_type, blocks: blocks, entry: blocks.first.id, span: function.span)
      end

      # 値を定義する命令を作って積み、そのValueIdを返す。
      def define(klass, span, **fields)
        dest = new_value
        push(klass.new(dest: dest, span: span, **fields))
        dest
      end

      def lower_expr(expr)
        case expr
        when HIR::Const then lower_const(expr)
        when HIR::LocalGet then define(LoadLocal, expr.span, type: expr.type, local: expr.symbol)
        when HIR::LocalSet then lower_set(expr)
        when HIR::Unary then define(Unary, expr.span, type: expr.type, op: expr.op, source: lower_expr(expr.operand))
        when HIR::Binary then lower_binary(expr)
        when HIR::Call then lower_call(expr)
        else lower_control(expr)
        end
      end

      def lower_control(expr)
        case expr
        when HIR::Logical then lower_logical(expr)
        when HIR::If then lower_if(expr)
        when HIR::While then lower_while(expr)
        when HIR::Block then lower_block(expr)
        when HIR::Return then lower_return(expr)
        when HIR::Interp then lower_interp(expr)
        when HIR::BuiltinCall then lower_builtin(expr)
        when HIR::Case, HIR::Try, HIR::Defer, HIR::DoBlock, HIR::BlockCall, HIR::Each then lower_enum_node(expr)
        else lower_array_node(expr)
        end
      end

      def unit_value(span) = define(Const, span, type: @unit, value: UNIT)

      def lower_set(expr)
        value = lower_expr(expr.value)
        push(StoreLocal.new(local: expr.symbol, source: value, span: expr.span))
        unit_value(expr.span)
      end

      def lower_block(expr)
        return unit_value(expr.span) if expr.statements.empty?

        expr.statements.map { |statement| lower_expr(statement) }.last
      end

      def lower_call(expr)
        arguments = expr.arguments.map { |argument| lower_expr(argument) }
        define(Call, expr.span, type: expr.type, callee: expr.callee, name: expr.name, arguments: arguments.freeze)
      end

      def lower_binary(expr)
        left = lower_expr(expr.left)
        right = lower_expr(expr.right)
        return guard_division(expr, left, right) if %i[div rem].include?(expr.op)

        define(Binary, expr.span, type: expr.type, op: expr.op, left: left, right: right)
      end
    end
  end
end

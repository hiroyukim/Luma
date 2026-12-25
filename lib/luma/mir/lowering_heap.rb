# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # 文字列・配列・構造体(ヒープ値)の下げ方(ADR 0030・0033・0035)。Loweringが使う(値のID・型表などの状態はLoweringが持つ)。
      # 評価順は左から右: 補間の部分は先頭から順に評価し、すべて評価し終えてからConcatする。
      module HeapValues
        private

        # 即値の定数はConst、文字列はNewString(結果はRef型。実行のたびに割り当てる)。
        def lower_const(expr)
          return define(Const, expr.span, type: expr.type, value: expr.value) unless expr.value.is_a?(String)

          define(NewString, expr.span, type: expr.type, value: expr.value)
        end

        # 部分を左から右に評価し、String以外はToSで表示変換して、Concatで1つの文字列にする(設計書3.6)。
        def lower_interp(expr)
          parts = expr.parts.map do |part|
            value = lower_expr(part)
            part.type == expr.type ? value : define(ToS, part.span, type: expr.type, source: value)
          end
          define(Concat, expr.span, type: expr.type, parts: parts.freeze)
        end

        # 配列。対象 → 添字 → 値の順(ADR 0017)に左から右へ下げてから、命令を置く。範囲の検査は命令が行う。
        def lower_array_node(expr)
          case expr
          when HIR::ArrayLit
            elements = expr.elements.map { |element| lower_expr(element) }
            define(NewArray, expr.span, type: expr.type, elements: elements.freeze)
          when HIR::Index then define(ArrayGet, expr.span, type: expr.type, **operands(expr, :array, :index))
          when HIR::ArrayPush then define(ArrayPush, expr.span, type: expr.type, **operands(expr, :array, :value))
          when HIR::ArraySet
            define(ArraySet, expr.span, type: expr.type, **operands(expr, :array, :index, :value))
          else lower_struct_node(expr)
          end
        end

        # 構造体(ADR 0035)。フィールドの値を宣言順(=左から右)にすべて評価してから割り当てる。参照は対象を評価してから読む。
        def lower_struct_node(expr)
          case expr
          when HIR::StructNew
            fields = expr.fields.map { |field| lower_expr(field) }
            define(NewStruct, expr.span, type: expr.type, fields: fields.freeze)
          when HIR::FieldGet
            object = lower_expr(expr.object)
            index = @types.field_index(expr.object.type, expr.name)
            define(FieldGet, expr.span, type: expr.type, object: object, index: index, field: expr.name)
          else lower_variant_new(expr)
          end
        end

        # 子の式を、フィールドの並び順(=評価順)に下げて、名前付きの値にする。
        def operands(expr, *fields) = fields.to_h { |field| [field, lower_expr(expr.public_send(field))] }

        def lower_builtin(expr)
          return lower_resource_op(expr) if Defers::RESOURCE_OPS.key?(expr.name)

          source = lower_expr(expr.arguments.first)
          define(StrMeasure, expr.span, type: expr.type, op: expr.name.to_sym, source: source)
        end
      end
    end
  end
end

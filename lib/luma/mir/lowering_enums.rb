# frozen_string_literal: true

module Luma
  module MIR
    class Lowering
      # 列挙型(ADR 0039)の下げ方。Loweringが使う(値のID・ブロックなどの状態はLoweringが持つ)。
      # - コンストラクタ: payloadを左から右にすべて評価してから NewVariant で割り当てる。
      # - case/in: 対象を1回だけ評価して値(ObjRef)にし、腕を上から順に、`IsVariant → branch` で試す。選ばれた腕のブロックの
      #   先頭で、束縛するpayloadだけを VariantField で読んで腕のローカルへ入れる(判定の前には読まない。読みは別の変種だとtrapするため)。
      #   最後の腕は、`else` でなくても判定しない(型検査が網羅を保証済み。VMの case と同じ)。
      #   値を持つcaseは、隠しローカルへ代入して合流する(if と同じ。phiはSSA構築で作る)。
      module Variants
        private

        def lower_variant_new(expr)
          fields = expr.fields.map { |field| lower_expr(field) }
          define(NewVariant, expr.span, type: expr.type, variant: expr.variant, constructor: expr.constructor,
                                        fields: fields.freeze)
        end

        # `try(e)`(ADR 0019・0041): eを1回評価し、`IsVariant Ok` で分岐する。Errの側は、payloadを読み、関数の戻り型のErrとして
        # 作り直して(Okの型が違ってよいので、同じ値は使えない)、その場で Return する。Okの側は、payloadを読んでそのまま続ける
        # (合流点も隠しローカルも作らない。Errの側は関数から出るので、Okの側だけが後続へ進む)。
        # 途中の式(`a + try(f())` の `a`)はMIRの値なので、Return で捨てるだけでよい(スタックが無い)。
        def lower_try(expr)
          operand = lower_expr(expr.operand)
          ok_block = new_block
          err_block = new_block
          test = define(IsVariant, expr.span, type: @bool, value: operand, variant: variant_of(expr.operand.type, "Ok"),
                                              constructor: "Ok")
          branch(test, ok_block, err_block, expr.span)
          start(err_block)
          finish(Return.new(value: rebuild_err(expr, operand), span: expr.span))
          start(ok_block)
          try_field(expr, operand, "Ok", expr.type)
        end

        def rebuild_err(expr, operand)
          payload = try_field(expr, operand, "Err", payload_type(expr.operand.type, "Err"))
          define(NewVariant, expr.span, type: expr.return_type, variant: variant_of(expr.return_type, "Err"),
                                        constructor: "Err", fields: [payload].freeze)
        end

        def try_field(expr, operand, constructor, type)
          variant = variant_of(expr.operand.type, constructor)
          define(VariantField, expr.span, type: type, value: operand, variant: variant, constructor: constructor,
                                          index: 0)
        end

        def variant_of(type, constructor) = @types.variant_index(type, constructor)

        def payload_type(type, constructor) = @types.variants_of(type).fetch(variant_of(type, constructor)).last.first

        def lower_enum_node(expr)
          case expr
          when HIR::Try then lower_try(expr)
          when HIR::Defer then lower_defer(expr)
          when HIR::Case then lower_case(expr)
          else lower_closure_node(expr)
          end
        end

        def lower_case(expr)
          result = value_temp(expr.type)
          subject = lower_expr(expr.subject)
          join = new_block
          last = expr.arms.length - 1
          expr.arms.each_with_index do |arm, position|
            lower_case_arm(arm, subject, expr, [result, join], tested: position != last && !arm.constructor.nil?)
          end
          start(join)
          result ? define(LoadLocal, expr.span, type: expr.type, local: result) : unit_value(expr.span)
        end

        # 値を持つ型(Int/Bool/ヒープ参照)なら隠しローカル。Unit・Neverは値を持たない(合流で Unit を作る)。
        def value_temp(type) = [@int, @bool].include?(type) || @types.heap_ref?(type) ? new_temp(type) : nil

        # tested が真なら、判定が偽のときの「次の腕」のブロックを作って、真のときだけ本体へ進む。
        def lower_case_arm(arm, subject, expr, (result, join), tested:)
          fallthrough = nil
          if tested
            fallthrough = new_block
            enter_tested_arm(arm, subject, fallthrough)
          end
          read_bindings(arm, subject, expr)
          value = lower_expr(arm.body)
          push(StoreLocal.new(local: result, source: value, span: arm.span)) if result
          jump(join, arm.span)
          start(fallthrough) if fallthrough
        end

        def enter_tested_arm(arm, subject, fallthrough)
          body = new_block
          test = define(IsVariant, arm.span, type: @bool, value: subject, variant: arm.variant,
                                             constructor: arm.constructor)
          branch(test, body, fallthrough, arm.span)
          start(body)
        end

        # 束縛(`_` を除く)ごとにpayloadを読み、腕のローカルへ入れる。
        def read_bindings(arm, subject, expr)
          arm.bindings.each_with_index do |symbol, index|
            next unless symbol

            type = @types.variants_of(expr.subject.type).fetch(arm.variant).last.fetch(index)
            field = define(VariantField, arm.span, type: type, value: subject, variant: arm.variant,
                                                   constructor: arm.constructor, index: index)
            push(StoreLocal.new(local: symbol, source: field, span: arm.span))
          end
        end
      end
    end
  end
end

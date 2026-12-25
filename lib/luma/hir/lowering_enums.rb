# frozen_string_literal: true

module Luma
  module HIR
    class Lowering
      # 列挙型(ADR 0018・0019・0039)の下げ方。Loweringが使う。コンストラクタのpayloadは左から右に下げる(評価順は評価器・VMと同じ)。
      # case/in の網羅性は型検査済みの前提で、ここでは検査しない。`defer` は範囲外(H001)。`try` はErrの早期return(ADR 0041)。
      module Enums
        private

        # 型検査が単相化した列挙型表の宣言(plainな列挙型)を、宣言順に型表へ載せる。payloadの型が範囲外(Bytesなど)なら H001。
        # 利用された Option/Result の具体的な型は、使われた位置(型注釈・式)で type_id が載せる(範囲外なら使用位置でH001)。
        def intern_enums(program)
          program.items.grep(AST::EnumDef).each do |definition|
            next unless definition.params.empty? # 雛形は載せない。単相化した `Box[Int]` が型表の入力にある(ADR 0044)
            next if @types.id_of(definition.name)

            reject_enum(definition)
          end
        end

        def reject_enum(definition)
          bad = definition.variants.flat_map(&:types).find { |ref| @types.id_of(TypeChecker.type_symbol(ref)).nil? }
          return unsupported!("enum '#{definition.name}'", definition.span) unless bad

          unsupported!("enum '#{definition.name}' with payload type #{TypeChecker.type_symbol(bad)}", bad.span)
        end

        # 引数なしのコンストラクタ(Var)か、ローカルの参照か。コンストラクタ名はローカル・関数の名前と衝突しない(型検査済み)ので、
        # 式の型の列挙型にその名前のコンストラクタがあるかで決まる。
        def lower_var(typed, type)
          node = typed.node
          variant = @types.variant_index(type, node.name)
          return lower_variant_new(typed, type, variant) if variant

          LocalGet.new(symbol: local_symbol(node), type: type, span: node.span)
        end

        def lower_variant_new(typed, type, variant)
          arguments = typed.node.is_a?(AST::Call) ? lower_all(typed.children) : [].freeze
          VariantNew.new(constructor: typed.node.name, variant: variant, fields: arguments, type: type,
                         span: typed.node.span)
        end

        # `try(operand)`。型検査がResultを返す関数の中であること・エラー型の一致を保証済み。囲む関数の戻り型を持たせる
        # (MIRがErrを作り直す型。Okの型は演算対象と違ってよい)。
        def lower_try(typed, type)
          operand = lower_expr(typed.children.first)
          Try.new(operand: operand, return_type: @return_type, type: type, span: typed.node.span)
        end

        # 対象を1回だけ下げ、腕をソース順に下げる。
        def lower_case(typed, type)
          node = typed.node
          subject, *bodies = typed.children
          subject = lower_expr(subject)
          arms = node.arms.each_with_index.map { |arm, i| lower_arm(arm, bodies.fetch(i), subject.type) }
          Case.new(subject: subject, arms: arms.freeze, type: type, span: node.span)
        end

        def lower_arm(arm, body, enum_type)
          return lower_else_arm(arm, body) unless arm.pattern

          variant = @types.variant_index(enum_type, arm.pattern.name)
          payload_types = @types.variants_of(enum_type).fetch(variant).last
          shadowed = {}
          bindings = arm.pattern.bindings.each_with_index.map do |binding, i|
            bind_payload(binding, payload_types.fetch(i), shadowed)
          end
          lowered = lower_expr(body)
          CaseArm.new(constructor: arm.pattern.name, variant: variant, bindings: bindings.freeze, body: lowered,
                      type: lowered.type, span: arm.span)
        ensure
          restore_shadowed(shadowed) if shadowed
        end

        def lower_else_arm(arm, body)
          lowered = lower_expr(body)
          CaseArm.new(constructor: nil, variant: nil, bindings: [].freeze, body: lowered, type: lowered.type,
                      span: arm.span)
        end

        # 束縛は腕ごとの新しいローカル。外側の同名のローカルは隠すだけで書き換えない(腕の後に元へ戻す)。`_` は束縛しない。
        def bind_payload(binding, type, shadowed)
          return nil if binding.name == "_"

          shadowed[binding.name] = @locals[binding.name] unless shadowed.key?(binding.name)
          declare_local(binding.name, type)
        end

        def restore_shadowed(shadowed)
          shadowed.each { |name, old| old ? @locals[name] = old : @locals.delete(name) }
        end
      end
    end
  end
end

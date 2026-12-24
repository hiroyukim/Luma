# frozen_string_literal: true

module Luma
  class TypeChecker
    # コンストラクタの型引数の決定(ADR 0019)。期待される型か、引数の型から、型パラメータを束縛する。
    module Inference
      private

      # 期待される型が同じ雛形の具体的な型なら、その型引数を型パラメータの束縛として返す。そうでなければ空。
      def expected_bindings(template, expected)
        parts = expected && Types.split(expected)
        return {} unless parts && parts[0] == template.name && parts[1].length == template.params.length

        template.params.zip(parts[1]).to_h
      end

      # 型パラメータを含む型(TypeRef)と、実際の型の記号を突き合わせて、型パラメータを束縛する。
      def unify(type_ref, type, bindings, params)
        if type_ref.args.empty?
          bindings[type_ref.name] ||= type if params.include?(type_ref.name)
          return
        end
        parts = Types.split(type)
        return unless parts && parts[0] == type_ref.name

        type_ref.args.zip(parts[1]).each { |ref, part| unify(ref, part, bindings, params) }
      end

      # 束縛済みの型パラメータだけで決まる型なら、その型。未束縛の型パラメータを含むならnil(期待型として使えない)。
      def known_type(type_ref, bindings, params)
        return nil if mentions_unbound?(type_ref, params - bindings.keys)

        with_type_params(bindings) { resolve_type(type_ref) }
      end

      def mentions_unbound?(type_ref, unbound)
        unbound.include?(type_ref.name) || type_ref.args.any? { |arg| mentions_unbound?(arg, unbound) }
      end
    end
  end
end

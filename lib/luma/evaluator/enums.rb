# frozen_string_literal: true

module Luma
  class Evaluator
    # 列挙型のコンストラクタと case/in の評価(ADR 0018)。状態(@env/@variants)はEvaluatorが持つ。
    module Enums
      private

      # コンストラクタ名 => 列挙型名。名前は全体で一意(型検査済み)。
      # 標準prelude(Option/Result)のコンストラクタも含む。型引数は実行時には持たないので、型名は雛形名。
      def variant_table(program)
        (TypeChecker::Generics::PRELUDE + program.items.grep(AST::EnumDef)).each_with_object({}) do |enum, table|
          enum.variants.each { |variant| table[variant.name] = enum.name }
        end
      end

      def eval_enum_expr(node)
        case node
        when AST::Try then eval_try(node)
        when AST::Defer then eval_defer(node)
        else eval_case(node)
        end
      end

      # `try(operand)`: Okなら中身。Errなら、その値をそのまま関数の戻り値にして呼出し境界まで戻る(ADR 0019)。
      # 型引数は実行時の値に無いので、同じErrを返してよい(VMは戻り型のErrへ作り直すが、値としては同じ)。
      def eval_try(node)
        value = eval_node(node.operand)
        raise ReturnSignal, value unless value.variant == "Ok"

        value.fields.first
      end

      def eval_constructor(node, arguments) = EnumValue.new(@variants.fetch(node.name), node.name, arguments)

      # コンストラクタ名は引数なしの値。それ以外はローカル(コンストラクタ名のローカルは型検査が拒否する)。
      def eval_var(node)
        @variants.key?(node.name) ? eval_constructor(node, []) : @env.fetch(node.name)
      end

      # 対象を評価し、上から順に腕を試す。束縛は腕の間だけ環境に入れ、同名の外側のローカルは終わりに戻す。
      def eval_case(node)
        value = eval_node(node.subject)
        arm = node.arms.find { |candidate| candidate.pattern.nil? || candidate.pattern.name == value.variant }
        return eval_node(arm.body) unless arm.pattern

        saved = bind_arm(arm.pattern, value)
        begin
          eval_node(arm.body)
        ensure
          saved.each { |name, old| old.equal?(MISSING) ? @env.delete(name) : @env[name] = old }
        end
      end

      # 束縛を環境に入れ、元の値(無ければMISSING)を返す。`_` は束縛しない。
      def bind_arm(pattern, value)
        saved = {}
        pattern.bindings.zip(value.fields).each do |binding, field|
          next if binding.name == "_"

          saved[binding.name] = @env.fetch(binding.name, MISSING)
          @env[binding.name] = field
        end
        saved
      end
    end
  end
end

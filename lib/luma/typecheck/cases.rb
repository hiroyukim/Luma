# frozen_string_literal: true

module Luma
  class TypeChecker
    # case/in の検査(ADR 0016・0018): パターンの解決、網羅性、束縛のスコープ、腕の型、警告。
    module Cases
      private

      def check_case(node, expected = nil)
        subject = check_expr(node.subject)
        info = case_enum(node, subject)
        entry = @flow
        seen = {}
        results = node.arms.map { |arm| check_arm(arm, info, seen, entry, expected) }
        check_exhaustive(node, info, seen)
        @flow = results.map(&:last).reduce { |first, second| join(first, second) }
        bodies = results.map(&:first)
        TypedNode.new(node, case_type(node, bodies), [subject, *bodies])
      end

      def case_enum(node, subject)
        @enums[subject.type.to_s] ||
          fail_at("LUMA-T018", "case subject must be an enum value, got #{subject.type}", node.subject.span)
      end

      # else があれば網羅の代わりになる。無ければ、全コンストラクタが現れること。
      def check_exhaustive(node, info, seen)
        return if node.arms.any? { |arm| arm.pattern.nil? }

        missing = info.variants.keys - seen.keys
        fail_at("LUMA-T016", "case is not exhaustive; missing #{missing.join(', ')}", node.span) unless missing.empty?
      end

      # 文として使う case(末尾以外)は、全腕が Unit(ADR 0016)。return で終わる腕だけの case も許す。
      def check_statement_cases(statements, children)
        statements.each_with_index do |statement, i|
          next unless statement.is_a?(AST::Case) && i < statements.length - 1
          next if %i[Unit Never].include?(children[i].type)

          fail_at("LUMA-T008", "a 'case' used as a statement must have Unit arms, got #{children[i].type}",
                  statement.span)
        end
      end

      # 各腕は case の対象を評価した直後の状態から始める。戻り値は [本体の型付きノード, 腕の終わりの@flow]。
      def check_arm(arm, info, seen, entry, expected)
        @flow = entry&.dup
        unless arm.pattern
          warn_redundant_else(arm, info, seen)
          return [check_block(arm.body, expected), @flow]
        end
        ctor = resolve_pattern(arm.pattern, info, seen)
        seen[ctor.name] = true
        body = with_bindings(arm.pattern, ctor) { check_block(arm.body, expected) }
        [body, @flow]
      end

      def warn_redundant_else(arm, info, seen)
        return unless (info.variants.keys - seen.keys).empty?

        warn_at("LUMA-W002", "'else' is unreachable because every constructor of #{info.name} is already matched",
                arm.span)
      end

      # 全腕の型を一致させる。return で終わる腕(:Never)は型を縛らない。
      def case_type(node, bodies)
        concrete = bodies.map(&:type).reject { |type| type == :Never }
        return :Never if concrete.empty?

        index = bodies.index { |body| body.type != :Never && body.type != concrete.first }
        return concrete.first unless index

        fail_at("LUMA-T008", "'case' arms have different types: #{concrete.first} and #{bodies[index].type}",
                node.arms[index].span)
      end

      def warn_at(code, message, span)
        @warnings << Diagnostic.new(code: code, severity: :warning, message: message, primary_span: span)
      end
    end
  end
end

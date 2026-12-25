# frozen_string_literal: true

module Luma
  class TypeChecker
    # 演算子と呼出しの検査。状態(@vars/@flow)はTypeCheckerが持つ。
    module Expressions
      ORDERING = [AST::Lt, AST::Le, AST::Gt, AST::Ge].freeze
      EQUALITY = [AST::Eq, AST::Ne].freeze
      LOGICAL = [AST::And, AST::Or].freeze

      private

      def compatible?(actual, expected) = actual == :Never || actual == expected

      def check_var(node, expected)
        return check_ctor_var(node, expected) if @ctors.key?(node.name)

        type = @vars[node.name]
        fail_at("LUMA-T002", "undefined variable '#{node.name}'", node.span) unless type
        reject_function_value(node.name, node.span) if Types.function?(type)
        if @flow && !@flow.include?(node.name)
          fail_at("LUMA-T003", "variable '#{node.name}' is not assigned on every path before this read", node.span)
        end
        leaf(node, type)
      end

      def check_unary(node)
        operand = expect_type(check_expr(node.operand), :Int, "operand of unary operator")
        TypedNode.new(node, :Int, [operand])
      end

      def check_binary(node)
        case node
        when *LOGICAL then check_logical(node)
        when *EQUALITY then check_equality(node)
        else
          left = expect_type(check_expr(node.left), :Int, "left operand")
          right = expect_type(check_expr(node.right), :Int, "right operand")
          TypedNode.new(node, ORDERING.include?(node.class) ? :Bool : :Int, [left, right])
        end
      end

      # 右辺は条件付きで評価される(短絡)ので、右辺内の代入は事前代入に数えない。
      def check_logical(node)
        left = expect_type(check_expr(node.left), :Bool, "left operand")
        after_left = @flow&.dup
        right = expect_type(check_expr(node.right), :Bool, "right operand")
        @flow = after_left
        TypedNode.new(node, :Bool, [left, right])
      end

      # 設計書3.1: 等値比較はIntとBoolで、両辺の型を一致させる。
      def check_equality(node)
        left = check_expr(node.left)
        right = check_expr(node.right)
        expect_type(left, :Int, "operand of ==/!=") unless %i[Int Bool].include?(left.type)
        expect_type(right, left.type, "right operand")
        TypedNode.new(node, :Bool, [left, right])
      end

      # 各部分は左から右に検査・評価する(設計書3.6)。表示変換できる型はInt/Bool/Unit/String(Bytesは不可)。
      def check_interpolation(node)
        parts = node.parts.map do |part|
          typed = check_expr(part)
          next typed if typed.type == :Never || Builtins::DISPLAYABLE.include?(typed.type)

          fail_at("LUMA-T001", "interpolated value must be Int, Bool, Unit or String, got #{typed.type}", part.span)
        end
        TypedNode.new(node, :String, parts)
      end

      def check_call(node)
        return check_generic_call(node) if @generic_fns.key?(node.name)

        sig = @functions[node.name]
        fail_at("LUMA-T002", "undefined function '#{node.name}'", node.span) unless sig
        unless node.type_args.empty?
          fail_at("LUMA-T024", "function '#{node.name}' is not generic and takes no type arguments", node.span)
        end
        args = check_arguments(node, explicit_params(node, sig), "function")
        args << check_do_block(node.block, sig.params.last) if node.block
        TypedNode.new(node, call_result_type(sig, node), args)
      end

      # 組込み `string_from_utf8` の Option[String] は、その時点で単相化して列挙型表に載せる(`pop` と同じ。ADR 0062)。
      def call_result_type(sig, node)
        return sig.return_type unless sig.return_type == Builtins::OPTION_OF_STRING

        instantiate(@templates.fetch("Option"), [:String], node.span)
      end

      # 引数の個数と型を検査して、型付きの引数の列を返す。whatは診断の文言(関数かブロックか)。
      def check_arguments(node, params, what)
        if node.arguments.length != params.length
          fail_at("LUMA-T009", "#{what} '#{node.name}' takes #{params.length} argument(s), " \
                               "got #{node.arguments.length}", node.span)
        end
        node.arguments.zip(params).map { |arg, type| expect_type(check_expr(arg, type), type, "argument") }
      end

      def check_condition(node, keyword)
        typed = check_expr(node)
        return typed if compatible?(typed.type, :Bool)

        fail_at("LUMA-T006", "'#{keyword}' condition must be Bool, got #{typed.type}", node.span)
      end
    end
  end
end

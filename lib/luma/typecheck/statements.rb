# frozen_string_literal: true

module Luma
  class TypeChecker
    # 定義と文(代入・宣言・if・while・return)の検査。状態(@vars/@flow)はTypeCheckerが持つ。
    module Statements
      private

      def check_def(definition)
        sig = @functions.fetch(definition.name)
        start_scope(sig.return_type)
        definition.params.zip(sig.params).each do |param, type|
          fail_at("LUMA-T005", "parameter '#{param.name}' is already declared", param.span) if @vars.key?(param.name)
          reject_constructor_name(param.name, param.span)
          bind(param.name, type)
        end
        body = check_block(definition.body, sig.return_type)
        check_body_type(definition, body)
        TypedNode.new(definition, sig.return_type, [body])
      end

      def check_body_type(definition, body)
        return if compatible?(body.type, @return_type)

        last = definition.body.statements.last
        fail_at("LUMA-T007", "function '#{definition.name}' must return #{@return_type} on every path, " \
                             "but its body has type #{body.type}", last ? last.span : definition.span)
      end

      def check_assign(node)
        reject_constructor_name(node.name, node.span)
        reject_function_value(node.name, node.span) if block_local?(node.name)
        value = check_expr(node.value, @vars[node.name])
        type = value.type == :Never ? :Unit : value.type
        known = @vars[node.name]
        if known && known != type
          fail_at("LUMA-T004", "cannot assign #{type} to '#{node.name}' of type #{known}", node.span)
        end
        bind(node.name, type)
        TypedNode.new(node, :Unit, [value])
      end

      def check_declare(node)
        reject_constructor_name(node.name, node.span)
        declared = resolve_type(node.type)
        fail_at("LUMA-T005", "'#{node.name}' is already declared in this scope", node.span) if @vars.key?(node.name)
        value = expect_type(check_initial_value(node.value, declared), declared, "initial value of '#{node.name}'")
        bind(node.name, declared)
        TypedNode.new(node, :Unit, [value])
      end

      def bind(name, type)
        @vars[name] = type
        @flow&.add(name)
      end

      def check_if(node, expected = nil)
        cond = check_condition(node.condition, "if")
        entry = @flow
        then_node, then_flow = check_branch(node.then_branch, entry, expected)
        else_node, else_flow = node.else_branch ? check_branch(node.else_branch, entry, expected) : [nil, entry]
        @flow = join(then_flow, else_flow)
        type = if_type(node, then_node, else_node)
        TypedNode.new(node, type, [cond, then_node, else_node].compact)
      end

      def check_branch(block, entry, expected = nil)
        @flow = entry&.dup
        [check_block(block, expected), @flow]
      end

      # 到達不能(nil)の分岐は、どの変数も代入済みとして扱う。
      def join(first, second)
        return second unless first
        return first unless second

        first & second
      end

      def if_type(node, then_node, else_node)
        unless else_node
          return :Unit if compatible?(then_node.type, :Unit)

          fail_at("LUMA-T008", "'if' without 'else' must have a Unit body, got #{then_node.type}", node.span)
        end
        return else_node.type if then_node.type == :Never
        return then_node.type if compatible?(else_node.type, then_node.type)

        fail_at("LUMA-T008", "'if' branches have different types: #{then_node.type} and #{else_node.type}", node.span)
      end

      def check_while(node)
        cond = check_condition(node.condition, "while")
        entry = @flow
        body = check_branch(node.body, entry).first
        @flow = entry # 本体は一度も実行されないことがあるので、本体内の代入は後に持ち越さない(ADR 0008)
        TypedNode.new(node, :Unit, [cond, body])
      end

      def check_return(node)
        fail_at("LUMA-T028", "'return' is not allowed in a defer body", node.span) if @in_defer
        fail_at("LUMA-T042", "'return' is not allowed in a do block", node.span) if @in_block
        fail_at("LUMA-T007", "'return' outside of a function", node.span) if @return_type.nil?
        value = node.value && check_expr(node.value, @return_type)
        actual = value ? value.type : :Unit
        unless compatible?(actual, @return_type)
          fail_at("LUMA-T007", "return type mismatch: expected #{@return_type}, got #{actual}",
                  node.value ? node.value.span : node.span)
        end
        @flow = nil
        TypedNode.new(node, :Never, [value].compact)
      end
    end
  end
end

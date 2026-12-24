# frozen_string_literal: true

require_relative "int_math"
require_relative "execution_result"

module Luma
  # 参照評価器。ASTを直接歩く。VMの結果を比較するための基準なので、最適化や共有状態を持たない。
  # 評価順は左から右(左オペランドを先に評価し、左でtrapすれば右は評価しない)。
  class Evaluator
    def evaluate(program)
      ExecutionResult.new(value: eval_node(program.expression))
    rescue Trap => e
      ExecutionResult.new(trap: e.diagnostic)
    end

    private

    def eval_node(node)
      case node
      when AST::Int then node.value
      when AST::Neg then -eval_node(node.operand)
      when AST::Pos then eval_node(node.operand)
      when AST::Binary then eval_binary(node)
      else raise ArgumentError, "unknown AST node: #{node.class}" # 実装バグ。trapにはしない
      end
    end

    def eval_binary(node)
      left = eval_node(node.left)
      right = eval_node(node.right)
      case node
      when AST::Add then left + right
      when AST::Sub then left - right
      when AST::Mul then left * right
      when AST::Div then divide(node, left, right, "/") { IntMath.div(left, right) }
      when AST::Rem then divide(node, left, right, "%") { IntMath.rem(left, right) }
      end
    end

    def divide(node, _left, right, operator)
      raise Trap.division_by_zero(node.span, operator) if right.zero?

      yield
    end
  end
end

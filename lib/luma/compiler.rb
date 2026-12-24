# frozen_string_literal: true

require_relative "bytecode/program"

module Luma
  # ASTから直接バイトコードを出す初期コンパイラ(設計書4節)。後置順に出すので左→右の評価順が保たれる。
  class Compiler
    BINARY_OPS = {
      AST::Add => :ADD, AST::Sub => :SUB, AST::Mul => :MUL, AST::Div => :DIV, AST::Rem => :REM
    }.freeze

    def compile(program)
      @instructions = []
      @constants = []
      @spans = []
      emit_node(program.expression)
      emit(:HALT, nil, program.span)
      Bytecode::Program.new(instructions: @instructions, constants: @constants, spans: @spans)
    end

    private

    def emit_node(node)
      case node
      when AST::Int then emit(:CONST, add_constant(node.value), node.span)
      when AST::Pos then emit_node(node.operand) # 値を変えないので命令は出さない
      when AST::Neg then emit_node(node.operand).then { emit(:NEG, nil, node.span) }
      when AST::Binary then emit_binary(node)
      else raise ArgumentError, "unknown AST node: #{node.class}"
      end
    end

    def emit_binary(node)
      emit_node(node.left)
      emit_node(node.right)
      emit(BINARY_OPS.fetch(node.class), nil, node.span)
    end

    def add_constant(value)
      @constants << value
      @constants.length - 1
    end

    def emit(opcode, operand, span)
      @instructions << Bytecode::Instruction.new(opcode: opcode, operand: operand)
      @spans << span
    end
  end
end

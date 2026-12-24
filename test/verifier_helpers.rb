# frozen_string_literal: true

require "test_helper"

# Verifierのテストで共有する、手書きバイトコードの組立て。
module VerifierM4Helpers
  B = Luma::Bytecode

  def ins(opcode, operand = nil) = B::Instruction.new(opcode: opcode, operand: operand)

  def fn(entry, params: [], ret: :Int, locals: nil, name: "f")
    B::Function.new(name: name, params: params, return_type: ret, locals: locals || params.length, entry: entry)
  end

  # 先頭は `CALL 0,0; HALT` の入口、関数0は2番目の命令から。
  def program(body, functions: nil, constants: [1, true], top: [ins(:CALL, [0, 0]), ins(:HALT)])
    code = top + body
    spans = Array.new(code.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    B::Program.new(instructions: code, constants: constants, spans: spans, functions: functions || [fn(top.length)])
  end

  def code_of(prog)
    Luma::Bytecode::Verifier.new.verify(prog)
    nil
  rescue Luma::CompileError => e
    e.diagnostic.code
  end
end

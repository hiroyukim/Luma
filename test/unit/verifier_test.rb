# frozen_string_literal: true

require "test_helper"
require "stringio"

class VerifierTest < Minitest::Test
  include LumaTestHelper

  def ins(opcode, operand = nil) = Luma::Bytecode::Instruction.new(opcode: opcode, operand: operand)

  def program(instructions, constants = [1, 2])
    spans = Array.new(instructions.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    Luma::Bytecode::Program.new(instructions: instructions, constants: constants, spans: spans)
  end

  def code_of(prog)
    Luma::Bytecode::Verifier.new.verify(prog)
    nil
  rescue Luma::CompileError => e
    e.diagnostic.code
  end

  def test_accepts_valid_program_and_returns_it
    prog = program([ins(:CONST, 0), ins(:CONST, 1), ins(:ADD), ins(:HALT)])
    assert_same prog, Luma::Bytecode::Verifier.new.verify(prog)
  end

  def test_rejects_unknown_opcode
    assert_equal "LUMA-V001", code_of(program([ins(:BOGUS), ins(:HALT)]))
  end

  def test_rejects_constant_index_out_of_range_and_bad_operands
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 2), ins(:HALT)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, -1), ins(:HALT)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST), ins(:HALT)]))
    assert_equal "LUMA-V002", code_of(program([ins(:CONST, 0), ins(:NEG, 0), ins(:HALT)]))
  end

  def test_rejects_stack_underflow
    assert_equal "LUMA-V003", code_of(program([ins(:CONST, 0), ins(:ADD), ins(:HALT)]))
    assert_equal "LUMA-V003", code_of(program([ins(:NEG), ins(:HALT)]))
  end

  def test_rejects_wrong_final_value_count
    assert_equal "LUMA-V004", code_of(program([ins(:HALT)]))
    assert_equal "LUMA-V004", code_of(program([ins(:CONST, 0), ins(:CONST, 1), ins(:HALT)]))
  end

  def test_rejects_missing_halt_and_code_after_halt_and_empty
    assert_equal "LUMA-V005", code_of(program([ins(:CONST, 0)]))
    assert_equal "LUMA-V005", code_of(program([ins(:CONST, 0), ins(:HALT), ins(:HALT)]))
    assert_equal "LUMA-V005", code_of(program([]))
  end

  def test_rejects_spans_length_mismatch
    prog = Luma::Bytecode::Program.new(instructions: [ins(:CONST, 0), ins(:HALT)], constants: [1], spans: [nil])
    assert_equal "LUMA-V006", code_of(prog)
  end

  def test_diagnostic_carries_instruction_span
    prog = program([ins(:CONST, 0), ins(:ADD), ins(:HALT)])
    error = assert_raises(Luma::CompileError) { Luma::Bytecode::Verifier.new.verify(prog) }
    assert_equal prog.spans[1], error.diagnostic.primary_span
  end

  def test_vm_verifies_before_running_and_runs_nothing_on_failure
    trace = StringIO.new
    prog = program([ins(:CONST, 0), ins(:ADD), ins(:HALT)])
    assert_raises(Luma::CompileError) { Luma::VM.new(trace: trace).run(prog) }
    assert_equal "", trace.string
  end

  def test_trace_does_not_change_result
    prog = Luma::Compiler.new.compile(
      Luma::Parser.new(Luma::Lexer.new(source("1 + 2 * 3")).tokens).parse
    )
    trace = StringIO.new
    plain = Luma::VM.new.run(prog)
    traced = Luma::VM.new(trace: trace).run(prog)
    assert_equal plain, traced
    assert_equal 5, trace.string.lines.length
    assert_includes trace.string, "=> [1, 6]"
  end
end

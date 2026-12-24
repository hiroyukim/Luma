# frozen_string_literal: true

require "m8_helpers"
require "luma/mir/egraph"
require_relative "egraph_helpers"

# e-graphのSSA書き戻し(Pass)のテスト補助。
module EGraphPassHelpers
  include M8Helpers

  M = Luma::MIR
  EG = Luma::MIR::EGraph

  def baseline(text) = optimized(text)

  def egraphed(text, **) = M::Optimizer.new(egraph: EG::Pass.new(**)).optimize(ssa(text))

  def egraph_function(text, name = "f", **) = egraphed(text, **).program.functions.find { |fn| fn.name == name }

  # 比較(eq)は、除算の0判定の分岐が使う。領域の演算と除算だけを見る。
  def binaries(function) = all_instructions(function).grep(M::Binary).select { |b| %i[add sub mul div].include?(b.op) }

  def ops(function) = binaries(function).map(&:op)

  def program_of(body, params = "x: Int, y: Int", args = "5, 3")
    "def f(#{params}): Int\n#{body.gsub(/^/, '  ')}\nend\ndef main: Int\n  f(#{args})\nend\n"
  end

  def value_of(text, program) = [run_interp_of(program).value, run_vm_of(program).value, run_reference(text).value]

  def assert_same_value(text)
    value = run_reference(text).value
    program = egraphed(text).program
    assert_equal value, run_interp_of(program).value
    assert_equal value, run_vm_of(program).value
  end
end

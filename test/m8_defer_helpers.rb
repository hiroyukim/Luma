# frozen_string_literal: true

require "m8_helpers"
require "defer_helpers"

# Issue #39(deferのMIR化)のテストで共有する補助。経路ごとに別の偽資源(Host::Resources)を注入し、値・trap(notes込み)・
# 資源のclose順を比べる。経路: 参照評価器 / AST経路VM / MIR→VM / MIRインタプリタ / SSA / 最適化(後ろ4つはVMとインタプリタ)。
module M8DeferHelpers
  include M8Helpers
  include DeferHelpers

  FUEL = 400_000
  PATHS = %w[evaluator ast-vm mir-vm mir-interp ssa-vm ssa-interp opt-vm opt-interp].freeze

  Run = Struct.new(:result, :resources) do
    def answer = [result.value, result.trap]
  end

  def defer_programs(text)
    plain = mir(text)
    ssa_program = Luma::MIR::SSABuilder.new.build(plain)
    optimized_program = Luma::MIR::Optimizer.new.optimize(ssa_program).program
    { plain: plain, ssa: ssa_program, opt: optimized_program }
  end

  # 8経路で実行する。
  def defer_runs(text)
    programs = defer_programs(text)
    runs = { "evaluator" => run_with_resources { |res, _| Luma::Evaluator.new(resources: res).evaluate(parse(text)) },
             "ast-vm" => run_with_resources { |res, heap| vm(res, heap).run(compile(text)) } }
    programs.each do |kind, program|
      runs["#{kind == :plain ? 'mir' : kind}-vm"] =
        run_with_resources { |res, heap| vm(res, heap).run(Luma::MIR::BytecodeGen.new.generate(program)) }
      runs["#{kind == :plain ? 'mir' : kind}-interp"] =
        run_with_resources do |res, heap|
          Luma::MIR::Interpreter.new(fuel: FUEL, heap: heap, resources: res).run(program)
        end
    end
    runs
  end

  def run_with_resources(stress: false)
    resources = Luma::Host::Resources.new
    Run.new(yield(resources, Luma::Heap.new(stress: stress)), resources)
  end

  def vm(resources, heap) = Luma::VM.new(resources: resources, heap: heap)

  # 全経路で、値・trap(notes込み)・資源のclose順・開きっぱなしの資源が評価器と一致することを確かめ、評価器の結果を返す。
  def assert_defer_agrees(text, label = text, stress: false)
    runs = stress ? defer_runs_stressed(text) : defer_runs(text)
    reference = runs.fetch("evaluator")
    runs.each do |name, run|
      assert_equal reference.answer, run.answer, "#{label}: #{name}: value/trap"
      assert_equal reference.resources.closed, run.resources.closed, "#{label}: #{name}: close order"
      assert_equal reference.resources.open_handles, run.resources.open_handles, "#{label}: #{name}: leaked handles"
    end
    reference
  end

  # gc-stress(毎割当てで回収)。MIR経路だけを、評価器の結果と比べる。
  def defer_runs_stressed(text)
    programs = defer_programs(text)
    runs = { "evaluator" => run_with_resources { |res, _| Luma::Evaluator.new(resources: res).evaluate(parse(text)) } }
    programs.each do |kind, program|
      runs["#{kind}-vm-stress"] = run_with_resources(stress: true) do |res, heap|
        vm(res, heap).run(Luma::MIR::BytecodeGen.new.generate(program))
      end
      runs["#{kind}-interp-stress"] = run_with_resources(stress: true) do |res, heap|
        Luma::MIR::Interpreter.new(fuel: FUEL, heap: heap, resources: res).run(program)
      end
    end
    runs
  end

  # 全経路で一致し、trapしない値を返す。
  def defer_value(text)
    result = assert_defer_agrees(text).result
    refute result.trapped?, result.trap.inspect
    result.value
  end

  def defer_trap(text)
    result = assert_defer_agrees(text).result
    assert result.trapped?
    result.trap
  end

  def hir_defers(text)
    found = []
    hir(text).functions.each do |function|
      Luma::HIR::Walk.each(function.body) { |node| found << node if node.is_a?(Luma::HIR::Defer) }
    end
    found
  end
end

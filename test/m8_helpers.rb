# frozen_string_literal: true

require "m4_helpers"

# M8(HIR・MIR)のテストで共有する補助。経路: 型付きAST → HIR → MIR → (バイトコード → VM | MIRインタプリタ)。
module M8Helpers
  include M4Helpers

  def typed(text) = Luma::TypeChecker.new.check(parse(text))

  def hir(text) = Luma::HIR::Lowering.new.lower(typed(text))

  def mir(text) = Luma::MIR::Lowering.new.lower(hir(text))

  def mir_function(text, name = "main") = mir(text).functions.find { |function| function.name == name }

  def run_mir_vm(text) = Luma::VM.new.run(Luma::MIR::BytecodeGen.new.generate(mir(text)))

  def run_mir_interp(text) = Luma::MIR::Interpreter.new.run(mir(text))

  def ssa(text) = Luma::MIR::SSABuilder.new.build(mir(text))

  def ssa_function(text, name = "main") = ssa(text).functions.find { |function| function.name == name }

  def optimized(text) = Luma::MIR::Optimizer.new.optimize(ssa(text))

  def opt_function(text, name = "main") = optimized(text).program.functions.find { |function| function.name == name }

  def run_vm_of(program) = Luma::VM.new.run(Luma::MIR::BytecodeGen.new.generate(program))

  def run_interp_of(program, fuel: nil) = Luma::MIR::Interpreter.new(fuel: fuel).run(program)

  def run_reference(text) = Luma::Evaluator.new.evaluate(parse(text))

  def run_ast_vm(text) = run_vm(text)

  def terminators(function) = function.blocks.map(&:terminator)

  def all_instructions(function) = function.blocks.flat_map(&:instructions)

  def bytes_of(span) = [span.start_byte, span.end_byte]

  # 診断のcodeを取り出す。診断が出なければ失敗。
  def diagnostic_of
    yield
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def each_node(node, &block)
    block.call(node)
    children(node).each { |child| each_node(child, &block) }
  end

  def children(node)
    case node
    when Luma::HIR::LocalSet then [node.value]
    when Luma::HIR::Unary then [node.operand]
    when Luma::HIR::Binary, Luma::HIR::Logical then [node.left, node.right]
    when Luma::HIR::If then [node.condition, node.then_branch, node.else_branch].compact
    when Luma::HIR::While then [node.condition, node.body]
    when Luma::HIR::Block then node.statements
    when Luma::HIR::Call then node.arguments
    when Luma::HIR::Return then [node.value].compact
    else []
    end
  end

  def find_node(root, klass)
    found = nil
    each_node(root) { |node| found ||= node if node.is_a?(klass) }
    found
  end
end

# frozen_string_literal: true

require "struct_helpers"

# 配列(Issue #14 の Array 単位、ADR 0017)のテストで共有する補助。
module ArrayHelpers
  include StructHelpers

  # 参照評価器・VM・--gc-stress のVMの3つで実行する。
  def all_three(text)
    ast = parse(text)
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(ast))
    [Luma::Evaluator.new.evaluate(ast), Luma::VM.new.run(program),
     Luma::VM.new(heap: Luma::Heap.new(stress: true)).run(program)]
  end
end

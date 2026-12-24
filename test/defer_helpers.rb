# frozen_string_literal: true

require "enum_helpers"

# defer(Issue #17、ADR 0020)のテストで共有するプログラムと補助。資源はHost経由の偽I/O(Host::Resources)で観察する。
module DeferHelpers
  include EnumHelpers

  Outcome = Struct.new(:ref, :vm, :ref_resources, :vm_resources)

  # 参照評価器とVMを、それぞれ別の偽資源で実行する。
  def outcome(text, stress: false)
    ast = parse(text)
    typed = Luma::TypeChecker.new.check(ast)
    ref_res = Luma::Host::Resources.new
    vm_res = Luma::Host::Resources.new
    ref = Luma::Evaluator.new(resources: ref_res).evaluate(ast)
    vm = Luma::VM.new(resources: vm_res, heap: Luma::Heap.new(stress: stress)).run(Luma::Compiler.new.compile(typed))
    Outcome.new(ref, vm, ref_res, vm_res)
  end

  # 値・trap(notes込み)・資源のclose順が、評価器とVM(通常・GC stress)で一致することを確かめて返す。
  def agreed(text)
    result = outcome(text)
    assert_equal answer(result.ref), answer(result.vm), "evaluator and VM differ"
    assert_equal result.ref_resources.closed, result.vm_resources.closed
    stressed = outcome(text, stress: true)
    assert_equal answer(result.vm), answer(stressed.vm), "GC stress changed the result"
    assert_equal result.vm_resources.closed, stressed.vm_resources.closed
    result
  end

  def answer(result) = [result.value, result.trap]

  # `main` の本体(1行ずつ)と、その前に置く関数。
  def defer_prog(functions, main_body) = "#{functions}#{main_of(main_body)}"

  ORDER = <<~LUMA
    def work(log: Array[Int]): Int
      defer do
        log.push(1)
      end
      defer do
        log.push(2)
      end
      log.push(0)
      10
    end
  LUMA

  EARLY_RETURN = <<~LUMA
    def work(log: Array[Int], early: Bool): Int
      defer do
        log.push(7)
      end
      if early
        return 5
      end
      log.push(1)
      6
    end
  LUMA

  ERR_PATH = <<~LUMA
    def inner(log: Array[Int], fail: Bool): Result[Int, String]
      defer do
        log.push(1)
      end
      if fail
        return Err("bad")
      end
      Ok(1)
    end
    def outer(log: Array[Int], fail: Bool): Result[Int, String]
      defer do
        log.push(2)
      end
      v = try(inner(log, fail))
      log.push(3)
      Ok(v + 1)
    end
  LUMA

  TWO_RESOURCES = <<~LUMA
    def work(z: Int): Int
      a = open_resource("a")
      defer do
        close_resource(a)
      end
      b = open_resource("b")
      defer do
        close_resource(b)
      end
      10 / z
    end
  LUMA
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "defer_helpers"

# Issue #17(登録時のローカルの写し、ループでの登録、Hostの注入、trace)。受け入れ条件: 逆順実行、return・Err伝播・trapの全経路、defer中の追加失敗は元の失敗に付加、
# 資源(Host経由の偽I/O)が全経路でclose。参照評価器とVM(通常・GC stress)の値・trap・close順が一致する。
# 根拠: compiler_blueprint 3.4(deferは関数終了時に逆順。return・Err伝播・trap。defer中の追加失敗は元の失敗に付加)、
# 12節 M6、ADR 0020。
class DeferSemanticsM6Test < Minitest::Test
  include DeferHelpers

  def value_of(text)
    result = agreed(text)
    refute result.vm.trapped?, result.vm.trap.inspect
    result.vm.value
  end

  def trap_of(text)
    result = agreed(text)
    assert result.vm.trapped?
    result.vm.trap
  end

  # 登録は実行時。ループの反復ごとに登録され、各登録は登録時点のローカルを見る(ハンドルが反復ごとに違う)。
  def test_defer_in_a_loop_registers_each_iteration_with_its_own_locals
    work = <<~LUMA
      def work(n: Int): Int
        i = 0
        while i < n
          h = open_resource("loop")
          defer do
            close_resource(h)
          end
          i = i + 1
        end
        i
      end
    LUMA
    result = agreed(defer_prog(work, "work(3)"))
    assert_equal 3, result.vm.value
    assert_equal [3, 2, 1], result.vm_resources.closed
  end

  def test_defer_not_reached_is_not_registered
    work = "def work(skip: Bool): Int\n  h = open_resource(\"h\")\n  if skip\n    return 0\n  end\n  " \
           "defer do\n    close_resource(h)\n  end\n  1\nend\n"
    result = agreed(defer_prog(work, "work(true)"))
    assert_empty result.vm_resources.closed
    assert_equal [1], result.vm_resources.open_handles
  end

  def test_body_sees_locals_as_they_were_when_the_defer_ran
    work = "def work(log: Array[Int]): Int\n  x = 1\n  defer do\n    log.push(x)\n  end\n  x = 2\n  x\nend\n"
    main = "log: Array[Int] = []\nr = work(log)\nr * 10 + log[0]"
    assert_equal 21, value_of(defer_prog(work, main))
  end

  def test_body_assignments_do_not_change_the_functions_locals
    work = "def work: Int\n  x = 1\n  defer do\n    x = 99\n  end\n  x\nend\n"
    assert_equal 1, value_of(defer_prog(work, "work()"))
  end

  def test_body_can_mutate_shared_arrays
    work = "def work(log: Array[Int]): Unit\n  defer do\n    log.push(5)\n    log.push(6)\n  end\nend\n"
    main = "log: Array[Int] = []\nwork(log)\nlog[0] * 10 + log[1]"
    assert_equal 56, value_of(defer_prog(work, main))
  end

  def test_defer_inside_case_arm_reads_the_arm_binding
    work = "def work(log: Array[Int]): Unit\n  case Some(8)\n  in Some(v)\n    defer do\n      log.push(v)\n    " \
           "end\n  " \
           "in None\n    log.push(0)\n  end\n  log.push(1)\nend\n"
    main = "log: Array[Int] = []\nwork(log)\nlog[0] * 10 + log[1]"
    assert_equal 18, value_of(defer_prog(work, main)) # 本体の push(1) の後に、defer の push(8)
  end

  def test_resources_come_from_the_injected_host_object
    recorder = Class.new(Luma::Host::Resources) do
      attr_reader :names

      def open(name)
        (@names ||= []) << name
        super
      end
    end.new
    ast = parse(defer_prog("", "h = open_resource(\"data.txt\")\nclose_resource(h)\n3"))
    typed = Luma::TypeChecker.new.check(ast)
    result = Luma::VM.new(resources: recorder).run(Luma::Compiler.new.compile(typed))
    assert_equal 3, result.value
    assert_equal ["data.txt"], recorder.names
  end

  def test_trace_runs_through_defer_bodies
    out = StringIO.new
    ast = parse(defer_prog(ORDER, "log: Array[Int] = []\nwork(log)"))
    Luma::VM.new(trace: out).run(Luma::Compiler.new.compile(Luma::TypeChecker.new.check(ast)))
    assert_includes out.string, "DEFER "
  end

  def test_diagnostic_format_prints_notes
    note = "a deferred block also failed: LUMA-R001"
    diagnostic = Luma::Diagnostic.new(code: "LUMA-R001", message: "m", primary_span: nil, notes: [note])
    assert_equal "error[LUMA-R001]: m\n  note: #{note}", diagnostic.format(nil)
  end
end

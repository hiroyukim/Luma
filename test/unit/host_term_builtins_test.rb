# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "host_fd_helpers"
require "host_term_helpers"

# Issue #102 受け入れ条件: 組込み `host_term_raw`・`host_term_size`・`host_poll` の型検査、参照評価器・VM・--gc-stress の一致、
# 復帰(`on=1` と `on=0` が対になる)を、正常終了・Err・trap・host_exit・Host の例外の経路で検査する(偽IO)。
# 根拠: ADR 0107「終了処理: 端末を必ず元に戻す規則」1〜3・6、ADR 0066 決定9(命令の追加)、ADR 0113。
class HostTermBuiltinsTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include HostFdHelpers
  include HostTermHelpers

  WARNING = "warning: terminal restored by host (raw mode was not closed)\n"

  # --- 型検査(ADR 0107 候補A の型。誤りは既存の診断) ---
  def test_the_builtin_signatures
    { "host_term_raw(0, 1)" => "Int", "host_term_size(1)" => "Int", "host_poll(0, 50)" => "Int" }.each do |expr, type|
      assert_nil error_code("def main: #{type}\n  #{expr}\nend\n"), expr
      refute_nil error_code("def main: Bool\n  #{expr}\nend\n"), "#{expr} must not be a Bool"
    end
  end

  def error_code(text)
    Luma::TypeChecker.new.check(parse(text))
    nil
  rescue Luma::CompileError => e
    e.diagnostic.code
  end

  def test_wrong_argument_types_are_rejected_with_existing_diagnostics
    [["host_term_raw(\"0\", 1)", "LUMA-T001"], ["host_term_raw(0, true)", "LUMA-T001"],
     ["host_term_raw(0)", "LUMA-T009"],
     ["host_term_size(to_bytes(\"a\"))", "LUMA-T001"], ["host_term_size()", "LUMA-T009"],
     ["host_poll(0, \"1\")", "LUMA-T001"], ["host_poll(0)", "LUMA-T009"],
     ["host_poll(0, 1, 2)", "LUMA-T009"]].each do |expr, code|
      assert_equal code, error_of(main_of("x = #{expr}\n0")).code, expr
    end
  end

  # --- 参照評価器・VM・--gc-stress の一致(固定の偽端末) ---
  ALL_THREE = <<~LUMA
    def main: Int
      a = host_term_raw(0, 1)
      s = host_term_size(0)
      p = host_poll(0, 20)
      b = host_term_raw(0, 0)
      msg = bytesize(host_take_error_message())
      a + b + msg + s + p * 7
    end
  LUMA

  # 参照評価器・VM・--gc-stress の VM を、それぞれ新しい偽の端末で実行して、[結果, 端末] の列を返す。
  def three_runs(text, **tty_options)
    ttys = Array.new(3) { FakeTty.new(**tty_options) }
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(text)))
    fdses = ttys.map { |tty| tty_fds(tty)[0] }
    results = [Luma::Evaluator.new(fds: fdses[0]).evaluate(parse(text)), Luma::VM.new(fds: fdses[1]).run(program),
               Luma::VM.new(fds: fdses[2], heap: Luma::Heap.new(stress: true)).run(program)]
    results.zip(ttys)
  end

  def test_all_three_executors_agree_and_the_terminal_is_restored
    three_runs(ALL_THREE, size: [30, 100], readable: true).each do |result, tty|
      assert_equal((30 * 65_536) + 100 + 7, result.value)
      assert_equal %i[raw! winsize wait_readable cooked!], tty.log
      assert_equal [0.02], tty.timeouts
    end
  end

  NON_TERMINAL = <<~LUMA
    def main: Int
      a = host_term_raw(0, 1)
      m = host_take_error_message()
      b = host_term_size(0)
      (0 - a) * 1000 + (0 - b) * 100 + bytesize(m)
    end
  LUMA

  # 3*1000 + 3*100 + bytesize("not a terminal") = 3314
  def test_non_terminal_failures_are_values_in_all_three_executors
    three_runs(NON_TERMINAL, tty: false).each do |result, tty|
      refute_predicate result, :trapped?, "trap にしない"
      assert_equal 3314, result.value
      assert_empty tty.log
    end
  end

  # --- 復帰: CLI の1回の実行ごとに、on=1 と on=0 が対になる(受け入れ条件。ADR 0107 終了処理6) ---
  def run_cli(source, tty, stdout: StringIO.new)
    Dir.mktmpdir("luma-term") do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, source)
      err = StringIO.new
      code = Luma::CLI.new(["run", path], stdout: stdout, stderr: err, stdin: tty).run
      [code, stdout.string, err.string]
    end
  end

  EDITOR = <<~LUMA
    require "std/error"

    def editor(body: Int): Result[Unit, Error]
      r = host_term_raw(0, 1)
      defer do
        c = host_term_raw(0, 0)
        ()
      end
      if body == 0
        Ok(())
      else
        Err(Error.new(kind: Failed, message: "failed"))
      end
    end

    def main: Result[Unit, Error]
      editor(BODY)
    end
  LUMA

  def editor_source(body) = EDITOR.sub("BODY", body.to_s)

  def test_normal_exit_with_defer_pairs_on_and_off_without_a_warning
    tty = FakeTty.new
    code, _out, err = run_cli(editor_source(0), tty)
    assert_equal 0, code
    assert_equal %i[raw! cooked!], tty.log
    assert_equal "", err
  end

  def test_err_path_with_defer_pairs_on_and_off
    tty = FakeTty.new
    code, _out, err = run_cli(editor_source(1), tty)
    assert_equal 1, code
    assert_equal "error: failed\n", err, "警告は無い(defer が戻した)"
    assert_equal %i[raw! cooked!], tty.log
  end

  RAW_WITH_DEFER = <<~LUMA
    def main: Int
      r = host_term_raw(0, 1)
      defer do
        c = host_term_raw(0, 0)
        ()
      end
      TAIL
    end
  LUMA

  def test_trap_path_with_defer_pairs_on_and_off
    source = RAW_WITH_DEFER.sub("TAIL", "1 / 0")
    tty = FakeTty.new
    code, _out, err = run_cli(source, tty)
    assert_equal 1, code
    assert_includes err, "LUMA-R001"
    refute_includes err, "warning:"
    assert_equal %i[raw! cooked!], tty.log
  end

  # host_exit は defer を走らせない(ADR 0073)。Host の終了処理が戻して、警告を stderr に出す(host_exit の経路でも)。
  def test_host_exit_path_is_restored_by_the_host_with_a_warning
    source = RAW_WITH_DEFER.sub("TAIL", "host_exit(3)\n  0")
    tty = FakeTty.new
    code, out, err = run_cli(source, tty)
    assert_equal [3, ""], [code, out]
    assert_equal WARNING, err
    assert_equal %i[raw! cooked!], tty.log
    refute_predicate tty, :raw?
  end

  def test_forgetting_to_restore_is_restored_by_the_host_with_a_warning
    tty = FakeTty.new
    code, out, err = run_cli("def main: Int\n  host_term_raw(0, 1)\nend\n", tty)
    assert_equal [0, "0\n"], [code, out]
    assert_equal WARNING, err
    refute_predicate tty, :raw?
  end

  # Host の例外(実装バグ。ここでは待機が例外を投げる偽の端末)でも、ensure で戻す。例外はそのまま伝わる。
  def test_host_exception_path_is_restored_by_the_host
    tty = FakeTty.new
    tty.define_singleton_method(:wait_readable) { |_seconds = nil| raise "host bug" }
    err = StringIO.new
    Dir.mktmpdir("luma-term") do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, "def main: Int\n  r = host_term_raw(0, 1)\n  host_poll(0, 1)\nend\n")
      assert_raises(RuntimeError) { Luma::CLI.new(["run", path], stdout: StringIO.new, stderr: err, stdin: tty).run }
    end
    refute_predicate tty, :raw?
    assert_equal %i[raw! cooked!], tty.log
    assert_equal WARNING, err.string
  end

  def test_gc_stress_run_pairs_on_and_off
    tty = FakeTty.new
    Dir.mktmpdir("luma-term") do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, editor_source(0))
      err = StringIO.new
      code = Luma::CLI.new(["run", "--gc-stress", path], stdout: StringIO.new, stderr: err, stdin: tty).run
      assert_equal [0, ""], [code, err.string]
    end
    assert_equal %i[raw! cooked!], tty.log
  end

  # 実の Host(別プロセス、--disable-gems)で、標準入力が端末でないときの動作。run_luma は stdin をパイプにする。
  def test_real_cli_with_a_non_terminal_stdin_returns_invalid_input_values
    Dir.mktmpdir("luma-term") do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, "def main: Int\n  a = host_term_raw(0, 1)\n  b = host_term_size(0)\n  " \
                      "c = host_term_raw(0, 0)\n  (0 - a) * 100 + (0 - b) * 10 + c\nend\n")
      out, err, code = run_luma("run", src, stdin_file: "")
      assert_equal ["330\n", "", 0], [out, err, code] # InvalidInput(3) を2回、off は 0
    end
  end
end

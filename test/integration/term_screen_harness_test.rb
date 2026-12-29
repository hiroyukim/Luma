# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "m4_helpers"
require "term_screen_helpers"
require "tmpdir"

# Issue #97 受け入れ条件: 偽端末つきの結合試験基盤(入力列 → 最終画面)。実端末・PTY・ネットワーク・実時計に依存しない。
# 根拠: Issue #97、ADR 0107(raw の対・非 TTY の InvalidInput)、ADR 0124。
class TermScreenHarnessTest < Minitest::Test
  include LumaTestHelper
  include M4Helpers
  include TermScreenHelpers

  # ESC[2J ESC[H(画面消去・ホーム)と ESC[2;3H(2行3列)を、Int の配列から作る。
  EDITOR = <<~LUMA
    def draw(k: Bytes): Int
      a = host_write(1, bytes_from_array([27, 91, 50, 74, 27, 91, 72]))
      b = host_write(1, to_bytes("hi"))
      c = host_write(1, bytes_from_array([27, 91, 50, 59, 51, 72]))
      d = host_write(1, k)
      a + b + c + d
    end

    def main: Int
      r = host_term_raw(0, 1)
      defer do
        c = host_term_raw(0, 0)
        ()
      end
      n = host_read(0, 1)
      k = host_take_bytes()
      draw(k)
      TAIL
    end
  LUMA

  def editor(tail = "0") = EDITOR.sub("TAIL", tail)

  # 受け入れ条件: 偽の端末が、キー入力・端末サイズ・書かれた出力を記録し、入力列 → 最終画面を検査できる。
  def test_key_sequence_to_final_screen
    _result, screen, stdin, stdout, err = run_on_screen(editor, input: "q")
    assert_equal ["hi", "  q"], screen.lines.first(2)
    assert_equal "", screen.lines.drop(2).join
    assert_equal [], screen.unknown
    assert_equal "", err
    assert_equal %i[raw! cooked!], stdin.log.grep(/raw!|cooked!/)
    assert_includes stdout.written, "\e[2J".b
  end

  def test_the_terminal_size_is_recorded_and_reaches_the_program
    source = "def main: Int\n  host_term_size(1)\nend\n"
    result, _screen, _stdin, stdout, = run_on_screen(source, size: [30, 100])
    assert_equal((30 * 65_536) + 100, result.value)
    assert_equal %i[winsize], stdout.log
  end

  # 受け入れ条件(固定 seed・偽時計): 同じ入力列は、何度実行しても同じ画面になる。
  def test_the_same_input_gives_the_same_screen
    screens = Array.new(2) { run_on_screen(editor, input: "z")[1].lines }
    assert_equal screens[0], screens[1]
    assert_equal "  z", screens[0][1]
  end

  # 受け入れ条件: raw の開始・終了が対で呼ばれる。trap の経路でも、画面の途中経過の後で戻る。
  def test_trap_path_restores_the_terminal_and_keeps_the_partial_screen
    fds, stdin, stdout, = screen_fds(input: "x")
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(editor("1 / 0"))))
    result = Luma::VM.new(fds: fds).run(program)
    assert_equal "LUMA-R001", result.trap.code
    fds.restore_terminals
    assert_equal %i[raw! cooked!], stdin.log.grep(/raw!|cooked!/), "defer が戻したので、安全網は何もしない"
    assert_equal "  x", VirtualScreen.new.feed(stdout.written).lines[1]
  end

  def test_forgotten_cooked_is_restored_by_the_host_with_a_warning
    source = "def main: Int\n  host_term_raw(0, 1)\nend\n"
    _result, _screen, stdin, _stdout, err = run_on_screen(source)
    assert_equal %i[raw! cooked!], stdin.log
    assert_includes err, "terminal restored by host"
  end

  # 受け入れ条件: 非 TTY(偽)。エラー種別は InvalidInput(3)の値で、診断 code の trap にならない。
  def test_non_tty_gives_invalid_input_values_and_does_not_touch_the_terminal
    fds, stdin, = screen_fds
    stdin.tty = false
    source = "def main: Int\n  0 - host_term_raw(0, 1)\nend\n"
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(source)))
    assert_equal 3, Luma::VM.new(fds: fds).run(program).value
    assert_equal [], stdin.log
  end

  # 受け入れ条件: CLI は別 Ruby プロセスで、stdout・stderr・終了コードを確認する。パイプ(非 TTY)の標準入力で、
  # 失敗の値を見て stderr へ書き、終了コード 2 で終わる。
  def test_cli_in_a_separate_process_on_pipes
    Dir.mktmpdir("luma-screen") do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, <<~LUMA)
        def main: Int
          r = host_term_raw(0, 1)
          if r < 0
            w = host_write(2, to_bytes(host_take_error_message()))
            host_exit(2)
          end
          0
        end
      LUMA
      out, err, code = run_luma("run", src, stdin_file: "")
      assert_equal ["", "not a terminal", 2], [out, err, code]
    end
  end
end

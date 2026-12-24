# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"

# Issue #16(列挙型・case/in): 診断と警告のCLI表示(別プロセス、--disable-gems)。診断はstderr、コンパイル不正は終了コード2、
# 警告は実行を止めない。根拠: compiler_blueprint 10節、ADR 0016(T016〜T018・W001・W002)、ADR 0018。
class EnumCLIDiagnosticsTest < Minitest::Test
  include EnumCLIHelpers

  def test_non_exhaustive_case_is_rejected_with_position
    text = PROGRAM.sub("  in Empty\n    0\n", "")
    out, err, code = run_text(text, "run")
    assert_equal ["", 2], [out, code]
    assert_match(/prog\.lm:7:3: error\[LUMA-T016\].*Empty/, err)
  end

  def test_unreachable_duplicate_arm_is_rejected
    text = PROGRAM.sub("  in Empty\n", "  in Circle(z)\n    1\n  in Empty\n")
    _out, err, code = run_text(text, "run")
    assert_equal 2, code
    assert_match(/error\[LUMA-T017\]/, err)
  end

  def test_warnings_go_to_stderr_and_do_not_stop_the_run
    text = PROGRAM.sub("  in Empty\n    0\n", "  in Empty\n    0\n  else\n    9\n")
    out, err, code = run_text(text, "run")
    assert_equal ["24\n", 0], [out, code]
    assert_match(/prog\.lm:\d+:\d+: warning\[LUMA-W002\]/, err)
  end

  def test_shadowing_warning
    text = "enum E\n  A(Int)\nend\ndef main: Int\n  v = 1\n  case A(5)\n  in A(v)\n    v\n  end\nend\n"
    out, err, code = run_text(text, "run")
    assert_equal ["5\n", 0], [out, code]
    assert_match(/warning\[LUMA-W001\]/, err)
  end
end

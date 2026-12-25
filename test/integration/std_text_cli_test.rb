# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"

# Issue #54: examples/text.lm を別プロセスで実行する(stdout・stderr・終了コード)。根拠: ADR 0057 決定2、ADR 0063。
class StdTextCLITest < Minitest::Test
  include EnumCLIHelpers

  def test_text_example_prints_line_and_column_in_scalars
    out, err, status = run_luma("run", "examples/text.lm")
    assert_equal [0, ""], [status, err]
    assert_equal "0 -> 1:1\n2 -> none\n5 -> 2:1\n8 -> 2:2\n99 -> none\n8 bytes\n", out
  end

  def test_bytes_trap_propagates_with_its_code_and_exit_one
    text = "require \"std/bytes\"\ndef main: Int\n  Std::Bytes.get(to_bytes(\"a\"), 1)\nend\n"
    out, err, status = run_text(text, "run")
    assert_equal [1, ""], [status, out]
    assert_match(/LUMA-R006/, err)
  end
end

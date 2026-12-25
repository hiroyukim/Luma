# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "enum_cli_helpers"

# Issue #56: examples/io_contract.lm を別プロセスで実行する(stdout・stderr・終了コード)。根拠: ADR 0056 決定3〜5、ADR 0064。
class IoContractCLITest < Minitest::Test
  include EnumCLIHelpers

  def test_io_contract_example_shows_partial_write_zero_progress_and_closed
    out, err, status = run_luma("run", "examples/io_contract.lm")
    assert_equal [0, ""], [status, err]
    assert_equal "ok calls=3 bytes=5\nWriteZero calls=1 bytes=0\nread 2 bytes\nclosed again: Err(Closed)\n", out
  end
end

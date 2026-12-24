# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "block_helpers"

# Issue #23: 実行の意味。評価器・VM・GC stress が値・trap・資源のclose順で一致する(差分テスト)。
# 根拠: compiler_blueprint 3.3(関数とdoブロックは最後に評価した式を返す)、3.1(スコープ)、3.4(deferは関数の終了処理)、
# 3.6(items.each do |item| ... end)、5節(Verifierが全工程を通す)、ADR 0021(閉包は定義したフレームのローカルを共有する)。
class BlockSemanticsM7Test < Minitest::Test
  include BlockHelpers

  def test_each_visits_the_elements_in_order
    sum = "items = [1, 2, 3]\nsum = 0\nitems.each do |item|\n  sum = sum + item\nend\nsum"
    assert_equal 6, block_value(with_blocks(sum))
    assert_equal 321, block_value(with_blocks("log: Array[Int] = []\n[1, 2, 3].each do |v|\n  log.push(v)\nend\n" \
                                              "log[0] + log[1] * 10 + log[2] * 100"))
  end

  def test_each_on_an_empty_array_and_the_unit_value_of_each
    assert_equal 7, block_value(with_blocks("xs: Array[Int] = []\nn = 7\nxs.each do |v|\n  n = 0\nend\nn"))
  end

  def test_each_sees_the_live_length_of_the_array
    text = with_blocks("xs = [1, 2]\nxs.each do |v|\n  if v < 3\n    xs.push(v + 5)\n  end\nend\n" \
                       "xs[0] + xs[1] + xs[2] + xs[3]")
    assert_equal 1 + 2 + 6 + 7, block_value(text)
  end

  def test_block_value_is_the_last_expression_and_feeds_the_callee
    assert_equal 12, block_value(with_blocks("apply(5) do |x|\n  x + 1\nend"))
    mapped = "out = map([1, 2, 3], 3) do |x|\n  y = x + 1\n  y\nend\nout[0] * 100 + out[1] * 10 + out[2]"
    assert_equal 234, block_value(with_blocks(mapped))
  end

  def test_block_attached_to_the_outer_call
    assert_equal 40, block_value(with_blocks("apply(inc(1)) do |x|\n  x * 10\nend"))
  end

  def test_block_mutates_outer_locals_and_the_change_is_visible_after
    assert_equal 6, block_value(with_blocks("total = 0\ntimes(4) do |i|\n  total = total + i\nend\ntotal"))
    assert_equal 10, block_value(with_blocks("n = 10\ntimes(0) do |i|\n  n = 99\nend\nn")) # 0回なら変わらない
  end

  def test_block_params_hide_outer_locals_without_changing_them
    assert_equal 10, block_value(with_blocks("x = 10\ntimes(2) do |x|\n  y = x + 1\nend\nx"))
  end

  def test_names_created_in_a_block_are_not_visible_outside_and_do_not_clash
    text = with_blocks("times(2) do |i|\n  tmp = i + 100\nend\ntmp = true\nif tmp\n  5\nelse\n  6\nend")
    assert_equal 5, block_value(text)
  end

  def test_nested_blocks_share_the_enclosing_locals
    nested = "total = 0\ntimes(2) do |i|\n  times(3) do |j|\n    total = total + i * 10 + j\n  end\nend\ntotal"
    text = with_blocks(nested)
    assert_equal 36, block_value(text)
  end

  def test_a_block_can_call_the_enclosing_functions_block
    extra = "def twice(block: (Int) -> Unit): Unit\n  times(2) do |i|\n    block(i + 5)\n  end\nend\n"
    text = with_blocks("t = 0\ntwice() do |v|\n  t = t + v\nend\nt", extra)
    assert_equal 5 + 6, block_value(text)
  end

  def test_block_in_a_recursive_function_counts_frames_like_calls
    extra = "def deep(n: Int, block: (Int) -> Int): Int\n  if n == 0\n    block(0)\n  else\n    " \
            "deep(n - 1) do |x|\n      block(x) + 1\n    end\n  end\nend\n"
    assert_equal 10, block_value(with_blocks("deep(10) do |x|\n  x\nend", extra))
    trap = block_trap(with_blocks("deep(600) do |x|\n  x\nend", extra))
    assert_equal "LUMA-R002", trap.code
  end

  def test_trap_inside_a_block_runs_the_enclosing_functions_defers
    extra = "def work: Int\n  a = open_resource(\"a\")\n  defer do\n    close_resource(a)\n  end\n  t = 0\n  " \
            "times(3) do |i|\n    t = t + 10 / (1 - i)\n  end\n  t\nend\n"
    result = agreed(with_blocks("work()", extra))
    assert_equal "LUMA-R001", result.vm.trap.code
    assert_equal [1], result.vm_resources.closed
    assert_equal result.ref.trap.primary_span, result.vm.trap.primary_span
  end

  def test_trap_in_a_block_is_reported_at_its_own_span_with_the_same_code
    text = with_blocks("times(2) do |i|\n  x = 1 / i\nend\n0")
    trap = block_trap(text)
    assert_equal "LUMA-R001", trap.code
    assert_equal "1 / i", text.byteslice(trap.primary_span.start_byte, trap.primary_span.length)
  end

  def test_blocks_inside_a_defer_body_use_the_registered_locals
    extra = "def work(log: Array[Int]): Int\n  xs = [4, 5]\n  defer do\n    xs.each do |x|\n      log.push(x)\n    " \
            "end\n  end\n  xs = [7]\n  1\nend\n"
    text = with_blocks("log: Array[Int] = []\nwork(log)\nlog[0] * 10 + log[1]", extra)
    assert_equal 45, block_value(text)
  end

  def test_blocks_survive_gc_stress_with_allocations_inside
    text = with_blocks("keep: Array[String] = []\ntimes(30) do |i|\n  keep.push(\"n=\#{i}\")\nend\n" \
                       "n = 0\nkeep.each do |s|\n  n = n + bytesize(s)\nend\nn")
    assert_equal((0..29).sum { |i| "n=#{i}".bytesize }, block_value(text))
  end

  def test_the_compiled_program_passes_the_verifier_and_uses_the_block_instructions
    program = compile(with_blocks("times(2) do |i|\n  tmp = i\nend\n0"))
    assert_nil code_of_program(program)
    opcodes = program.instructions.map(&:opcode)
    assert_includes opcodes, :MAKE_BLOCK
    assert_includes opcodes, :BLOCK_END
    assert_includes opcodes, :CALL_BLOCK
    assert_equal [:"Fn[Int,Unit]"], program.block_types
  end

  def code_of_program(program)
    Luma::Bytecode::Verifier.new.verify(program)
    nil
  rescue Luma::CompileError => e
    e.diagnostic.code
  end
end

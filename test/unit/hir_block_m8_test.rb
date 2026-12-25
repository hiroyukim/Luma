# frozen_string_literal: true

require "m8_helpers"
require "m8_block_programs"

# Issue #40 受け入れ条件1・2・6(HIR: doブロックと最小閉包。範囲外はH001)。
# 根拠: ADR 0021 3・7・9(外側のローカルの共有・新しい名前はブロックの中だけ・関数型は末尾の仮引数だけ・ブロックの中にreturn/tryなし)、
# ADR 0052(HIRの DoBlock / BlockCall / Each)。
class HIRBlockM8Test < Minitest::Test
  include M8Helpers

  TIMES = M8BlockPrograms::TIMES
  SRC = "#{TIMES}#{M8BlockPrograms.main('total = 0', 'times(4) do |i|', '  t = i + 1', '  total = total + t', 'end',
                                        'total')}".freeze

  def main_body(text = SRC) = hir(text).functions.find { |function| function.name == "main" }

  def do_block(text = SRC) = find_node(main_body(text).body, Luma::HIR::DoBlock)

  def names(locals) = locals.map(&:name)

  # ADR 0021 2・3: 外側のローカル(total)は共有(captures)、引数 i と新しい名前 t はブロックの中だけ(locals)。
  def test_do_block_separates_shared_locals_from_its_own
    function = main_body
    block = do_block
    assert_equal %w[i t], names(block.locals)
    assert_equal(["total"], block.captures.map { |symbol| function.locals.find { |l| l.symbol == symbol }.name })
    assert_equal 1, block.params.length
    assert_equal block.locals.first.symbol, block.params.first
  end

  def test_block_own_names_are_not_locals_of_the_creating_function
    assert_equal ["total"], names(main_body.locals)
  end

  # ブロックの型は関数型(Fn[Int,Unit])で、ヒープ値ではない(閉包は作ったフレームのローカルを指す。ADR 0052)。
  def test_do_block_has_a_function_type_that_is_not_a_heap_reference
    types = hir(SRC).types
    type = do_block.type
    assert_equal "Fn[Int,Unit]", types.display_name(type)
    refute types.heap_ref?(type)
  end

  def test_call_with_a_block_passes_the_block_as_the_last_argument
    call = find_node(main_body.body, Luma::HIR::Call)
    assert_equal "times", call.name
    assert_equal 2, call.arguments.length
    assert_instance_of Luma::HIR::DoBlock, call.arguments.last
  end

  # ADR 0021 7: 受ける関数の末尾の仮引数は関数型で、本体の `block(i)` は BlockCall になる。
  def test_invoking_a_block_parameter_is_a_block_call
    times = hir(SRC).functions.find { |function| function.name == "times" }
    call = find_node(times.body, Luma::HIR::BlockCall)
    refute_nil call
    assert_equal times.params.last, call.block
    assert_equal 1, call.arguments.length
    assert_equal "Fn[Int,Unit]", hir(SRC).types.display_name(times.locals.find { |l| l.symbol == call.block }.type)
  end

  def test_each_is_lowered_to_an_each_node_with_a_block
    each = find_node(main_body(M8Helpers::EACH_BLOCK).body, Luma::HIR::Each)
    refute_nil each
    assert_instance_of Luma::HIR::DoBlock, each.block
    assert_equal ["v"], names(each.block.locals)
  end

  # 入れ子のブロックは、内側が読む外側のローカルを、外側のブロックも共有として持つ(推移的)。
  NESTED_BODY = ["total = 0", "times(2) do |i|", "  times(3) do |j|", "    total = total + i + j", "  end", "end",
                 "total"].freeze
  NESTED = (TIMES + M8BlockPrograms.main(*NESTED_BODY)).freeze

  def test_nested_blocks_share_transitively
    outer = do_block(NESTED)
    inner = find_node(outer.body, Luma::HIR::DoBlock)
    assert_equal ["i"], names(outer.locals)
    assert_equal ["j"], names(inner.locals)
    assert_equal 1, outer.captures.length
    assert_equal 2, inner.captures.length
    assert_includes inner.captures, outer.captures.first
    assert_includes inner.captures, outer.params.first
  end

  # 外側で後から作った同名の名前は、ブロックの中の名前と別のローカル(型も違ってよい)。
  def test_a_name_made_later_outside_is_a_different_local
    text = TIMES + M8BlockPrograms.main("n = 0", "times(2) do |i|", "  t = i + 1", "  n = n + t", "end", 't = "after"',
                                        "n + bytesize(t)")
    function = main_body(text)
    block = do_block(text)
    outside_t = function.locals.find { |local| local.name == "t" }
    inside_t = block.locals.find { |local| local.name == "t" }
    refute_equal outside_t.symbol, inside_t.symbol
    refute_equal outside_t.type, inside_t.type
  end

  # ブロック引数は外側の同名ローカルを隠す: ブロックの中の参照は別のローカル、外側は共有されない。
  def test_block_parameter_shadows_without_sharing
    text = TIMES + M8BlockPrograms.main("x = 100", "times(2) do |x|", "  y = x + 1", "end", "x")
    block = do_block(text)
    assert_empty block.captures
    assert_equal %w[x y], names(block.locals)
  end

  # ジェネリックな関数へのブロックは、型検査が単相化した実体(`times[Int]`)ごとに下げられる(ADR 0044・0052)。
  def test_generic_function_with_a_block_is_lowered_per_instance
    text = "def times[T](n: Int, x: T, f: (T) -> Int): Int\n  f(x)\nend\n" \
           "def main: Int\n  times[Int](3, 5) do |x|\n    x * 2\n  end\nend\n"
    assert_includes hir(text).functions.map(&:name), "times[Int]"
    assert_equal 10, run_mir_vm(text).value
    assert_equal 10, run_mir_interp(text).value
  end

  # 範囲外は引き続き H001(Issue #40 受け入れ条件6)。ブロックの中のHost出力の組込みは、その呼出しの位置で拒否する。
  def test_out_of_scope_constructs_in_a_block_are_still_h001
    text = "def main: Int\n  a = [1]\n  a.each do |v|\n    host_write_line(\"x\")\n  end\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    assert_equal text.index("host_write_line"), diagnostic.primary_span.start_byte
  end

  def test_front_end_diagnostics_are_not_replaced_by_h001
    text = TIMES + M8BlockPrograms.main("times(2) do |i|", "  return 1", "end", "0")
    assert_equal "LUMA-T042", diagnostic_of { hir(text) }.code
  end
end

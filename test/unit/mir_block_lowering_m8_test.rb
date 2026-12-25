# frozen_string_literal: true

require "m8_helpers"
require "m8_block_programs"

# Issue #40 受け入れ条件1・2(MIRの閉包の表現と、ブロック付きメソッドの下げ方。非局所returnなし)。
# 根拠: ADR 0021 2・6、ADR 0052(MakeBlock / CallBlock / ArrayLen、block_body関数、captures)、compiler_blueprint 3節。
class MIRBlockLoweringM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  TIMES = M8BlockPrograms::TIMES
  SRC = TIMES + M8BlockPrograms.main("total = 0", "times(4) do |i|", "  total = total + i", "end", "total")

  def program(text = SRC) = mir(text)

  def fn(name, text = SRC) = program(text).functions.find { |function| function.name == name }

  def instructions(function, klass) = all_instructions(function).grep(klass)

  def test_make_block_defines_a_closure_value_passed_as_the_last_argument
    main = fn("main")
    make = instructions(main, M::MakeBlock).first
    call = instructions(main, M::Call).first
    assert_equal make.dest, call.arguments.last
    assert_equal "Fn[Int,Unit]", program.types.display_name(make.type)
    assert_empty make.used
  end

  # 本体は別の関数(block_body)で、作った関数のローカルを captures として共有する。
  def test_the_body_is_a_separate_block_body_function_sharing_captures
    body = body_of(fn("main"))
    assert body.block_body
    refute body.defer_body
    assert_equal "main$block1", body.name
    assert_equal 1, body.params.length
    assert_equal program.types.id_of(:Unit), body.return_type
  end

  def test_captures_are_the_creators_locals_and_are_declared_in_the_body
    total = fn("main").locals.find { |local| local.name == "total" }.symbol
    body = body_of(fn("main"))
    assert_equal [total], body.captures
    assert_includes body.locals.map(&:symbol), total
    refute fn("main").block_body
    assert_empty fn("main").captures
  end

  def body_of(function, text = SRC)
    make = instructions(function, M::MakeBlock).first
    program(text).functions.find { |candidate| candidate.symbol == make.callee }
  end

  def test_invoking_the_block_parameter_is_a_call_block
    times = fn("times")
    call = instructions(times, M::CallBlock).first
    load = instructions(times, M::LoadLocal).find { |l| l.dest == call.closure }
    assert_equal times.params.last, load.local
    assert_equal 1, call.arguments.length
    assert_equal program.types.id_of(:Unit), call.type
    assert_empty instructions(times, M::Call)
  end

  def test_there_is_no_return_in_a_body_other_than_the_final_value
    body = program.functions.find(&:block_body)
    returns = terminators(body).grep(M::Return)
    assert_equal 1, returns.length
    assert_equal 1, body.blocks.length
  end

  # each: 配列の長さを反復のたびに読み(ArrayLen)、要素を ArrayGet して CallBlock する。
  def test_each_is_a_loop_over_array_len_array_get_and_call_block
    main = fn("main", M8Helpers::EACH_BLOCK)
    [M::ArrayLen, M::CallBlock, M::MakeBlock].each { |klass| assert_equal 1, instructions(main, klass).length }
    assert_equal program(M8Helpers::EACH_BLOCK).types.id_of(:Int), instructions(main, M::ArrayLen).first.type
    assert_operator main.blocks.length, :>=, 4, "条件・本体・終わりのブロック"
  end

  def test_each_reads_the_element_in_the_loop_body_before_calling_the_block
    main = fn("main", M8Helpers::EACH_BLOCK)
    loop_block = main.blocks.find { |block| block.instructions.any?(M::CallBlock) }
    assert_includes loop_block.instructions.map(&:class), M::ArrayGet
  end

  def test_nested_blocks_make_nested_body_functions
    text = TIMES + M8BlockPrograms.main("total = 0", "times(2) do |i|", "  times(3) do |j|",
                                        "    total = total + i + j", "  end", "end", "total")
    bodies = program(text).functions.select(&:block_body)
    assert_equal ["main$block1", "main$block1$block1"], bodies.map(&:name).sort
    inner = bodies.find { |body| body.name.end_with?("$block1$block1") }
    assert_equal 2, inner.captures.length
  end

  def test_mir_passes_the_verifier
    [SRC, M8Helpers::EACH_BLOCK].each do |text|
      built = program(text)
      assert_same built, M::Verifier.new.verify(built)
    end
  end

  def test_printer_shows_the_closure_instructions
    out = M::Printer.new.print(program)
    assert_match(/^    v\d+ = make_block main\$block1#s\d+ : Fn\[Int,Unit\]$/, out)
    assert_match(/^    v\d+ = call_block v\d+\(v\d+\) : Unit$/, out)
    assert_match(/^function main\$block1#s\d+\(i#s\d+: Int\) -> Unit \[block-body\]$/, out)
    out = M::Printer.new.print(program(M8Helpers::EACH_BLOCK))
    assert_match(/^    v\d+ = array_len v\d+ : Int$/, out)
  end
end

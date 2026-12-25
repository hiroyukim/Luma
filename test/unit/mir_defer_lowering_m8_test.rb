# frozen_string_literal: true

require "m8_defer_helpers"
require "m8_defer_programs"

# Issue #39 受け入れ条件1・3・6(deferのMIR lowering。LIFOの表現、Host組込みの最小の範囲、範囲外はH001)。
# 根拠: ADR 0020(登録は実行時、本体は登録時のローカルの写しを見る)、ADR 0048(解放リスト方式、本体は別関数、写しは引数)、
# ADR 0027・0030(H001)、compiler_blueprint 7節・12節 M8。
class MIRDeferLoweringM8Test < Minitest::Test
  include M8DeferHelpers

  SRC = M8DeferPrograms.src(
    "def work(acc: Array[Int], n: Int): Int", "  x = n + 1", "  defer do", "    y = x * 2",
    "    acc.set(0, acc[0] + y)", "  end", "  defer do", "    acc.set(0, acc[0] + 1)", "  end", "  x = 100", "  x",
    "end"
  ) + M8DeferPrograms.main("acc = [0]", "work(acc, 4)")

  def function(program, name) = program.functions.find { |f| f.name == name }

  def pushes(function) = all_instructions(function).grep(Luma::MIR::DeferPush)

  # --- 受け入れ条件3: Host組込みは open_resource / close_resource だけ。 ---

  def test_other_host_builtins_remain_h001_at_the_call
    ["host_write_line(\"x\")\n0", "b = to_bytes(\"x\")\n0", "host_read_text(\"f\")"].each do |body|
      text = defer_prog("", body)
      diagnostic = diagnostic_of { hir(text) }
      assert_equal "LUMA-H001", diagnostic.code, body
      assert_equal text.index(body.split("(").first.sub(/\Ab = /, "")), diagnostic.primary_span.start_byte, body
    end
  end

  # --- 受け入れ条件1: MIRの表現(解放リスト方式)。本体は別関数、登録は DeferPush、deferの数だけ関数が増える。 ---

  def test_each_defer_becomes_a_push_and_a_body_function
    program = mir(SRC)
    work = function(program, "work")
    assert_equal 2, pushes(work).length
    bodies = program.functions.select(&:defer_body)
    assert_equal 2, bodies.length
    assert_equal bodies.map(&:symbol), pushes(work).map(&:callee) # 登録順に積む。実行順(逆順)は実行時の解放リストが決める
    assert_equal %w[work$defer1 work$defer2], bodies.map(&:name)
    refute work.defer_body
  end

  def test_body_function_takes_the_captures_as_parameters_and_returns_unit
    program = mir(SRC)
    first, second = program.functions.select(&:defer_body)
    unit = program.types.id_of(:Unit)
    assert_equal unit, first.return_type
    assert_equal 2, first.params.length
    assert_equal 1, second.params.length
    assert_equal first.params.length, pushes(function(program, "work")).first.arguments.length
  end

  def test_there_is_no_duplication_of_the_body_at_each_return
    text = M8DeferPrograms::VALUES.fetch("return from inside a loop").first
    program = mir(text)
    work = function(program, "work")
    assert_operator work.blocks.map(&:terminator).grep(Luma::MIR::Return).length, :>=, 2 # returnが複数あっても、本体は増えない
    assert_equal 1, program.functions.count(&:defer_body)
    assert_equal 1, pushes(work).length
  end

  # 登録時の値(写し)は、DeferPush の直前に読む。後のローカルの更新(x = 100)の前の値を渡す。
  def test_captured_values_are_read_at_the_registration_point
    instructions = function(mir(SRC), "work").blocks.first.instructions
    index = instructions.index { |i| i.is_a?(Luma::MIR::DeferPush) }
    loaded = instructions[0...index].grep(Luma::MIR::LoadLocal).map(&:dest)
    assert_empty instructions[index].arguments - loaded
    assert_operator instructions[index..].grep(Luma::MIR::StoreLocal).length, :>=, 1 # x = 100 は登録の後
  end

  def test_mir_printer_shows_the_push_and_the_body_function
    out = Luma::MIR::Printer.new.print(mir(SRC))
    assert_match(/^function work\$defer1#s\d+\(.*\) -> Unit \[defer-body\]$/, out)
    assert_match(/= defer_push work\$defer1#s\d+\(v\d+, v\d+\) : Unit$/, out)
  end

  def test_resource_builtins_lower_to_resource_ops
    text = defer_prog("", "h = open_resource(\"x\")\nclose_resource(h)\n0")
    ops = all_instructions(mir_function(text)).grep(Luma::MIR::ResourceOp)
    assert_equal %i[open close], ops.map(&:op)
    out = Luma::MIR::Printer.new.print(mir(text))
    assert_match(/= resource_op open v\d+ : Int$/, out)
    assert_match(/= resource_op close v\d+ : Unit$/, out)
  end

  # --- do ブロックは Issue #40(ADR 0052)でMIR化した(mir_block_*_m8_test.rb が検査する)。 ---

  def test_do_blocks_are_now_lowered
    assert(hir(EACH_BLOCK).functions.first)
  end

  # --- 検証器・SSA・最適化の後も検証を通る ---

  def test_mir_ssa_and_optimized_programs_pass_the_verifier
    programs = defer_programs(SRC)
    programs.each_value { |program| assert_same program, Luma::MIR::Verifier.new.verify(program) }
    assert(programs.values.all? { |program| program.functions.count(&:defer_body) == 2 })
  end
end

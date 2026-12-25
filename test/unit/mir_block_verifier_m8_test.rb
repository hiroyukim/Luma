# frozen_string_literal: true

require "m8_helpers"
require "m8_block_programs"

# Issue #40 受け入れ条件4(MIR検証器・SSA形式の検査)。新しい診断: LUMA-M019(MakeBlockの不一致)・M020(CallBlockの不一致)・
# M021(block本体の誤用)。コンパイラの内部不変条件なので、下げた正しいMIRを壊して確かめる。
# 根拠: ADR 0021(ブロックの型・引数の個数と型)、ADR 0027 3節(MIRの検証は内部不変条件)、ADR 0052、docs/diagnostics.md。
class MIRBlockVerifierM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  SRC = M8BlockPrograms::TIMES + M8BlockPrograms.main("total = 0", "times(4) do |i|", "  total = total + i", "end",
                                                      "total")

  def base(text = SRC) = mir(text)

  # 関数 name の klass の命令を、ブロックで書き換えた新しいプログラムを返す。
  def mutate(program, name, klass)
    functions = program.functions.map do |function|
      next function unless function.name == name

      blocks = function.blocks.map do |block|
        instructions = block.instructions.map { |i| i.is_a?(klass) ? yield(i, function) : i }
        M::Block.new(id: block.id, instructions: instructions, terminator: block.terminator)
      end
      function.with(blocks: blocks)
    end
    program.with(functions: functions)
  end

  def code_of(program)
    M::Verifier.new.verify(program)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic.code
  end

  def test_well_formed_blocks_pass_in_every_form
    [SRC, M8Helpers::EACH_BLOCK].each do |text|
      prog = base(text)
      assert_same prog, M::Verifier.new.verify(prog)
      built = Luma::MIR::SSABuilder.new.build(prog)
      assert_same built, M::Verifier.new.verify(built)
    end
  end

  # M019: MakeBlockの呼出し先は block 本体でなければならない。
  def test_make_block_of_a_plain_function_is_m019
    prog = mutate(base, "main", M::MakeBlock) do |i, _|
      main = base.functions.find { |f| f.name == "times" }
      i.with(callee: main.symbol, name: main.name)
    end
    assert_equal "LUMA-M019", code_of(prog)
  end

  def test_make_block_of_an_unknown_function_is_m007
    prog = mutate(base, "main", M::MakeBlock) { |i, _| i.with(callee: Luma::SymbolId.new(9999)) }
    assert_equal "LUMA-M007", code_of(prog)
  end

  # M019: 結果の型は、本体の仮引数・戻り型から決まる関数型と一致する。
  def test_make_block_with_a_non_function_type_is_m019
    prog = mutate(base, "main", M::MakeBlock) { |i, _| i.with(type: base.types.id_of(:Int)) }
    assert_equal "LUMA-M019", code_of(prog)
  end

  def test_make_block_with_a_different_function_type_is_m019
    prog = base
    other = prog.types.id_of(:"Fn[Bool,Unit]")
    prog = mutate(prog, "main", M::MakeBlock) { |i, _| i.with(type: other) }
    assert_equal "LUMA-M019", code_of(prog)
  end

  # M020: CallBlockの閉包は関数型の値。
  def test_call_block_of_a_non_closure_is_m020
    prog = base
    prog = mutate(prog, "times", M::CallBlock) do |i, function|
      int_value = function.blocks.flat_map(&:instructions).find { |x| x.is_a?(M::LoadLocal) && x.dest != i.closure }
      i.with(closure: int_value.dest)
    end
    assert_equal "LUMA-M020", code_of(prog)
  end

  def test_call_block_with_the_wrong_argument_count_is_m020
    prog = mutate(base, "times", M::CallBlock) { |i, _| i.with(arguments: [].freeze) }
    assert_equal "LUMA-M020", code_of(prog)
  end

  def test_call_block_with_the_wrong_argument_type_is_m020
    prog = mutate(base, "times", M::CallBlock) do |i, function|
      bool = function.blocks.flat_map(&:instructions).find { |x| x.is_a?(M::Binary) && x.op == :lt }
      i.with(arguments: [bool.dest].freeze)
    end
    assert_equal "LUMA-M020", code_of(prog)
  end

  def test_call_block_with_the_wrong_result_type_is_m020
    prog = mutate(base, "times", M::CallBlock) { |i, _| i.with(type: base.types.id_of(:Int)) }
    assert_equal "LUMA-M020", code_of(prog)
  end

  # M021: block本体は Call で呼べない(閉包としてしか動かない)。
  def test_calling_a_block_body_is_m021
    body = base.functions.find(&:block_body)
    prog = mutate(base, "main", M::Call) { |i, _| i.with(callee: body.symbol, name: body.name) }
    assert_equal "LUMA-M021", code_of(prog)
  end

  # M021: 共有するローカル(captures)は、本体のローカルに宣言されていること。
  def test_a_capture_that_is_not_a_local_of_the_body_is_m021
    prog = base
    functions = prog.functions.map { |f| f.block_body ? f.with(captures: [Luma::SymbolId.new(9999)]) : f }
    assert_equal "LUMA-M021", code_of(prog.with(functions: functions))
  end

  # M021: 本体は関数のdeferの本体と兼ねない。
  def test_a_body_that_is_also_a_defer_body_is_m021
    prog = base
    functions = prog.functions.map { |f| f.block_body ? f.with(defer_body: true) : f }
    assert_equal "LUMA-M021", code_of(prog.with(functions: functions))
  end

  # ArrayLen: 配列でない対象はM013、結果がIntでなければM008。
  def test_array_len_of_a_non_array_is_m013
    prog = mutate(base(M8Helpers::EACH_BLOCK), "main", M::ArrayLen) do |i, function|
      int = function.blocks.flat_map(&:instructions).find { |x| x.is_a?(M::Const) }
      i.with(array: int.dest)
    end
    assert_equal "LUMA-M013", code_of(prog)
  end

  def test_array_len_with_a_non_int_result_is_m008
    prog = mutate(base(M8Helpers::EACH_BLOCK), "main", M::ArrayLen) { |i, _| i.with(type: base.types.id_of(:Bool)) }
    assert_equal "LUMA-M008", code_of(prog)
  end
end

# SSA形式: 共有していないローカルのLoadLocal/StoreLocalは、従来どおりM009。共有するローカルだけは許す(ADR 0052)。
class MIRBlockSSAVerifierM8Test < Minitest::Test
  include M8Helpers

  M = Luma::MIR
  SRC = M8BlockPrograms::TIMES + M8BlockPrograms.main("total = 0", "times(4) do |i|", "  total = total + i", "end",
                                                      "total")

  def built = Luma::MIR::SSABuilder.new.build(mir(SRC))

  def test_ssa_keeps_memory_accesses_only_for_shared_locals
    main = built.functions.find { |f| f.name == "main" }
    total = main.locals.find { |l| l.name == "total" }
    assert total, "共有するローカル total はSSAでもローカルとして残る"
    memory = main.blocks.flat_map(&:instructions).grep(M::LoadLocal) + main.blocks.flat_map(&:instructions).grep(M::StoreLocal)
    assert(memory.all? { |i| i.local == total.symbol })
    refute_empty memory
  end

  # 共有していない仮引数への LoadLocal を、entryの末尾へ足した壊れたSSA。
  def broken_with_stray_load
    program = built
    times = program.functions.find { |f| f.name == "times" }
    stray = M::LoadLocal.new(dest: Luma::ValueId.new(900), type: program.types.id_of(:Int), local: times.params.first,
                             span: times.span)
    program.with(functions: program.functions.map { |f| f.name == "times" ? append_to_entry(f, stray) : f })
  end

  def append_to_entry(function, instruction)
    entry = function.blocks.find { |b| b.id == function.entry }
    patched = M::Block.new(id: entry.id, instructions: entry.instructions + [instruction], terminator: entry.terminator)
    function.with(blocks: function.blocks.map { |b| b.id == entry.id ? patched : b })
  end

  def test_ssa_rejects_memory_access_to_a_local_that_is_not_shared
    error = assert_raises(Luma::CompileError) { M::Verifier.new.verify(broken_with_stray_load) }
    assert_equal "LUMA-M009", error.diagnostic.code
  end
end

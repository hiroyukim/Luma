# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "tmpdir"
require "array_helpers"
require "lbc_helpers"
require "array_len_pop_programs"

# Issue #51(Array の len と pop)受け入れ条件。根拠: ADR 0058 決定1、ADR 0059(ARRAY_POP の追加)、
# ADR 0017(範囲外はtrap R003)、ADR 0015(.lbcの互換追加)、compiler_blueprint 3.4。
class ArrayLenPopTest < Minitest::Test
  include ArrayHelpers

  def type_of(text) = Luma::TypeChecker.new.check(parse(text)).type

  def code_of_source(body) = error_of(main_of(body)).code

  def self.slug(name) = name.tr(" ", "_").tr("-", "_")

  # --- 型検査(ADR 0058 決定1、受け入れ条件「型検査」) ---
  def test_len_is_int_and_pop_is_option_of_element
    assert_equal :Int, type_of("[1, 2].len()")
    assert_equal :"Option[Int]", type_of("[1, 2].pop()")
    assert_equal :"Option[String]", type_of("[\"a\"].pop()")
    assert_equal :"Option[Array[Int]]", type_of("[[1]].pop()")
  end

  def test_len_and_pop_reject_arguments_with_t009
    assert_equal "LUMA-T009", code_of_source("[1].len(1)\n0")
    assert_equal "LUMA-T009", code_of_source("[1].pop(1)\n0")
    assert_equal "LUMA-T009", code_of_source("xs = [1]\nxs.pop(xs.len())\n0")
  end

  def test_len_and_pop_reject_non_arrays_with_t001
    assert_equal "LUMA-T001", code_of_source("5.len()")
    assert_equal "LUMA-T001", code_of_source("\"s\".pop()\n0")
  end

  def test_unknown_method_is_still_t002
    assert_equal "LUMA-T002", code_of_source("[1].size()")
  end

  def test_len_and_pop_reject_a_block_with_t044
    assert_equal "LUMA-T044", code_of_source("[1].len() do\n  0\nend\n0")
  end

  def test_pop_result_is_not_the_element_type
    assert_equal "LUMA-T001", code_of_source("xs = [1]\nx: Int = xs.pop()\nx")
  end

  def test_diagnostic_span_of_arity_error_is_the_call
    text = main_of("[1].len(1)\n0")
    diag = error_of(text)
    assert_equal "[1].len(1)", text.byteslice(diag.primary_span.start_byte...diag.primary_span.end_byte)
  end

  # --- 値の一致(参照評価器・VM・--gc-stress のVM。受け入れ条件「差分テスト」) ---
  ArrayLenPopPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      all_three(text).each do |result|
        refute result.trapped?, name
        assert_equal expected, result.value, name
      end
    end
  end

  ArrayLenPopPrograms::TRAPS.each do |name, text|
    define_method("test_trap_agrees_#{slug(name)}") do
      ref, vm, stress = all_three(text)
      assert ref.trapped?, name
      assert_equal ref.trap, vm.trap
      assert_equal ref.trap, stress.trap
    end
  end

  def test_out_of_range_after_pop_is_r003_at_the_access
    text = ArrayLenPopPrograms::TRAPS["index after pop is out of range"]
    trap = all_three(text).first.trap
    assert_equal "LUMA-R003", trap.code
    assert_equal "xs[1]", text.byteslice(trap.primary_span.start_byte...trap.primary_span.end_byte)
  end

  def test_division_in_receiver_traps_before_pop
    ref, vm, stress = all_three(ArrayLenPopPrograms::TRAPS["trap inside the receiver before pop"])
    assert_equal(%w[LUMA-R001] * 3, [ref, vm, stress].map { |r| r.trap.code })
  end

  def test_seeded_random_programs_agree
    [1, 2, 3, 42, 2026].each do |seed|
      ref, vm, stress = all_three(ArrayLenPopPrograms.random_program(seed))
      refute ref.trapped?, "seed #{seed}"
      assert_equal ref.value, vm.value, "seed #{seed}"
      assert_equal ref.value, stress.value, "seed #{seed} under --gc-stress"
    end
  end

  # --- CLI(別プロセス)。--gc-stress でも同じ結果 ---
  def test_cli_run_and_gc_stress_agree
    Dir.mktmpdir do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, LbcHelpers::PROGRAMS[:array_pop])
      assert_equal ["32\n", "", 0], run_luma("run", path)
      assert_equal ["32\n", "", 0], run_luma("run", "--gc-stress", path)
    end
  end

  def test_ir_still_reports_h001_for_len_and_pop
    Dir.mktmpdir do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, LbcHelpers::PROGRAMS[:array_pop])
      out, err, code = run_luma("ir", path)
      assert_equal 2, code
      assert_equal "", out
      assert_includes err, "LUMA-H001"
    end
  end
end

# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 単引用符の `#{}` はLumaのソース(補間)であり、Rubyの補間ではない

require "m8_defer_helpers"
require "m8_block_programs"

# Issue #40 受け入れ条件3(キャプチャした環境がGCルートに含まれる。gc-stress回帰テスト)。
# 根拠: CLAUDE.md 第7節(GCのルートにHost一時値・待機中タスク・チャネル・完了タスクの結果)、ADR 0014・0052。
# 閉包はヒープの値ではなく、作ったフレームの共有ローカルを指す。そのフレームは呼出しの間ずっと生きているので、そのローカル
# (捕捉した文字列・配列)がルートである。ブロックが書いた値も、呼出しの後まで生きる。
class MIRBlockGCM8Test < Minitest::Test
  include M8DeferHelpers

  def assert_stress_agrees(text, label = text) = assert_defer_agrees(text, label, stress: true)

  M8BlockPrograms::VALUES.each do |name, (text, expected)|
    define_method("test_gc_stress_keeps_the_value_#{name.tr(' ', '_')}") do
      assert_equal expected, assert_stress_agrees(text, name).result.value
    end
  end

  # 捕捉した文字列 s は、ブロックの外の変数だけが指す。ブロックが何度も割り当てても、毎回読める。
  CAPTURED_STRING = M8BlockPrograms::TIMES + M8BlockPrograms.main(
    's = "kept"', "n = 0", "times(10) do |i|", '  g = "garbage#{i}#{s}"', "  n = n + bytesize(s)", "end",
    "n + bytesize(s)"
  )

  def test_a_captured_string_survives_allocation_in_the_block
    assert_equal 44, assert_stress_agrees(CAPTURED_STRING).result.value
  end

  # ブロックが外側のローカルへ代入した文字列は、ブロックが終わった後も(割当ての後も)生きている。
  ASSIGNED_IN_BLOCK = M8BlockPrograms::TIMES + M8BlockPrograms.main(
    's = "x"', "times(3) do |i|", '  s = "#{s}#{i}"', "end", 'z = "pad#{s}pad"', "bytesize(s) * 100 + bytesize(z)"
  )

  def test_a_string_assigned_in_the_block_outlives_the_call
    assert_equal 410, assert_stress_agrees(ASSIGNED_IN_BLOCK).result.value
  end

  # 受ける関数の中でも、引数(閉包)と、作った側の捕捉した配列は生きている。
  CAPTURED_ARRAY = M8BlockPrograms::MAP + M8BlockPrograms.main(
    'tag = ["a", "bc"]', "ys = map([1, 2, 3], 3) do |x|", '  pad = "garbage#{x}"', "  x + bytesize(tag[1])", "end",
    "ys[0] + ys[1] + ys[2]"
  )

  def test_a_captured_array_of_strings_survives_the_callee_allocating
    assert_equal 12, assert_stress_agrees(CAPTURED_ARRAY).result.value
  end

  EACH_STRINGS = M8BlockPrograms.main(
    'words = ["aa", "bbb", "c"]', "total = 0", "words.each do |w|", '  tmp = "#{w}#{w}"',
    "  total = total + bytesize(tmp)", "end", "total"
  )

  def test_each_over_an_array_of_strings_under_gc_stress
    assert_equal 12, assert_stress_agrees(EACH_STRINGS).result.value
  end

  # 実行が終わったら一時ルートは残らず、全てが回収できる(閉包・捕捉した環境がルートとして残り続けない)。
  def test_no_roots_remain_after_the_run_and_garbage_is_reclaimed
    [[:interp, ASSIGNED_IN_BLOCK], [:vm, ASSIGNED_IN_BLOCK]].each do |kind, text|
      heap = Luma::Heap.new(stress: true)
      result = kind == :interp ? Luma::MIR::Interpreter.new(heap: heap).run(mir(text)) : run_vm_gc(heap, text)
      assert_equal 410, result.value, kind.to_s
      assert_equal 0, heap.temp_root_count
      heap.collect
      assert_equal 0, heap.size, kind.to_s
    end
  end

  def run_vm_gc(heap, text) = Luma::VM.new(heap: heap).run(Luma::MIR::BytecodeGen.new.generate(mir(text)))

  def test_random_programs_under_gc_stress_fixed_seed
    rng = Random.new(20_261_242)
    Array.new(30) { assert_stress_agrees(M8BlockPrograms::Random.program(rng)) }
  end
end
# rubocop:enable Lint/InterpolationCheck

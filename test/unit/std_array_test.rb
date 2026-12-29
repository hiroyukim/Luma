# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"
require "std_array_programs"

# Issue #95: Std::Array(Luma製。insert・remove_at・slice・concat・index_of)。根拠: Issue #95 の受け入れ条件、ADR 0128(暫定判断)。
# 参照評価器・VM・--gc-stress のVMの標準出力が一致し、期待値と等しいことを検査する。
class StdArrayTest < Minitest::Test
  include StdlibPrograms

  P = StdArrayPrograms

  def self.slug(name) = name.gsub(/\W+/, "_")

  # 参照評価器・VM・--gc-stress のVM(毎割当てで回収)の3つで実行する。
  def run_three(text)
    ref, vm = run_both_with_host(text)
    program = Luma::Loader.new(file_system: StdlibFS.new({})).load(entry_source(text)).program
    out = StringIO.new
    stress = Luma::VM.new(heap: Luma::Heap.new(stress: true), **host_options({}, out))
                     .run(Luma::Compiler.new.compile(Luma::TypeChecker.new.check(program)))
    [ref, vm, RunOutcome.new(stress, out.string)]
  end

  def check(text, expected, label)
    run_three(text).each do |outcome|
      refute outcome.result.trapped?, "#{label}: #{outcome.result.trap&.message}"
      assert_equal expected, outcome.stdout, label
    end
  end

  P::CASES.each do |name, (body, expected)|
    define_method("test_#{slug(name)}") do
      expected = "#{P.large_expected}\n" if expected.nil?
      expected = "#{expected}\n" unless expected.end_with?("\n")
      check(P.program(body), expected, name)
    end
  end

  def test_adr_0128_exists_with_a_state_line
    adr = File.read(File.join(StdlibPrograms::ROOT_DIR, "docs/adr/0128-std-array.md"))
    assert_match(/状態: \*{0,2}(暫定|承認済み)/, adr)
    assert_includes adr, "ユーザーの確認が要る点"
  end

  def test_lesson_has_the_correspondence_table_and_an_intentional_failure
    lesson = File.read(File.join(StdlibPrograms::ROOT_DIR, "docs/lessons/std-array.md"))
    assert_includes lesson, "対応表"
    assert_includes lesson, "意図的な失敗"
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"
require "std_terminal_programs"

# Issue #96: Std::Terminal(Luma製。ANSI 出力列の生成とキー入力の解析)。根拠: Issue #96 の受け入れ条件、ADR 0107、
# ADR 0123(暫定判断)。参照評価器とVMの標準出力が一致し、期待値と等しいことを検査する。実端末は使わない。
class StdTerminalTest < Minitest::Test
  include StdlibPrograms

  P = StdTerminalPrograms

  def self.slug(name) = name.gsub(/\W+/, "_")

  def check(program, expected, label)
    ref, vm = run_both_with_host(program)
    [ref, vm].each do |outcome|
      refute outcome.result.trapped?, "#{label}: #{outcome.result.trap&.message}"
      assert_equal expected, outcome.stdout, label
    end
  end

  { "output" => P::OUTPUT, "key" => P::KEYS }.each do |group, table|
    table.each do |name, (body, expected)|
      define_method("test_#{group}_#{slug(name)}") do
        body = "puts(#{body})" unless body.start_with?("puts")
        expected = "#{expected}\n" unless expected.end_with?("\n")
        check(P.program(body), expected, name)
      end
    end
  end

  { "read" => P::READS, "write" => P::WRITES }.each do |group, table|
    table.each do |name, (program, expected)|
      define_method("test_#{group}_#{slug(name)}") { check(program, expected, name) }
    end
  end

  P::TIMEOUTS.each do |name, (pending, expected)|
    define_method("test_timeout_#{slug(name)}") { check(P.timeout_program(pending), expected, name) }
  end

  # ADR 0123 は暫定判断を記録する。状態行は暫定・承認済みのどちらでも通す。
  def test_adr_0123_exists_with_a_state_line
    adr = File.read(File.join(StdlibPrograms::ROOT_DIR, "docs/adr/0123-std-terminal-key-model.md"))
    assert_match(/状態: \*{0,2}(暫定|承認済み)/, adr)
    assert_includes adr, "自動承認の対象外"
  end

  def test_lesson_has_the_correspondence_table_and_an_intentional_failure
    lesson = File.read(File.join(StdlibPrograms::ROOT_DIR, "docs/lessons/std-terminal.md"))
    assert_includes lesson, "対応表"
    assert_includes lesson, "意図的な失敗"
  end
end

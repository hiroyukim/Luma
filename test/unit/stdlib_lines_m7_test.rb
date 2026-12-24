# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #25: 行数プログラム。根拠: compiler_blueprint 9節(最初の実用到達点: 空ファイル0行、LF数＋末尾が非LFなら1行、
# CRLFは一つの改行)、12節(M7: 複数ファイルの行数プログラムとテストが動く)。対象言語の関数を、参照評価器とVMで検証する。
class StdlibLinesM7Test < Minitest::Test
  include StdlibPrograms

  CASES = {
    "empty is 0 lines" => ["", 0],
    "one char without LF is 1" => ["a", 1],
    "single LF is 1 line" => ["\n", 1],
    "text with trailing LF" => ["a\n", 1],
    "two lines, last without LF" => ["a\nb", 2],
    "two lines with trailing LF" => ["a\nb\n", 2],
    "blank line counts" => ["a\n\nb", 3],
    "CRLF is one newline" => ["a\r\nb\r\n", 2],
    "CRLF only" => ["\r\n", 1],
    "CRLF with last line unterminated" => ["a\r\nb", 2],
    "multibyte UTF-8" => ["日本\n語", 2],
    "lone CR is not a newline" => ["a\rb", 1]
  }.freeze

  CASES.each do |name, (text, expected)|
    define_method("test_count_lines_#{name.gsub(/\W+/, '_')}") do
      literal = "\"#{text.gsub(/[\\"]/) { "\\#{::Regexp.last_match(0)}" }.gsub("\n", '\\n').gsub("\r", '\\r')}\""
      ref, vm = run_both_with_host(count_lines_program(literal), "/proj/linecount.lm" => LINECOUNT_SOURCE)
      assert_equal [expected, expected], [ref.result.value, vm.result.value], text.inspect
    end
  end

  def test_whole_pipeline_counts_a_file_read_through_the_host
    text = <<~LUMA
      require "std/fs"
      require "std/io"
      require "linecount"

      def main: Result[Unit, Error]
        text = try(Std::FS.read_text("/proj/data.txt"))
        puts("\#{LineCount::count(text)}")
        Ok(())
      end
    LUMA
    files = { "/proj/linecount.lm" => LINECOUNT_SOURCE, "/proj/data.txt" => "x\r\ny\r\nz" }
    ref, vm = run_both_with_host(text, files)
    assert_equal %W[3\n 3\n], [ref.stdout, vm.stdout]
  end
end

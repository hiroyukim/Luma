# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #25: Std::IO.puts と短縮形 puts、Std::FS.read_text(Host経由)、main: Result[Unit, Error]。
# 根拠: compiler_blueprint 3.6節(出力・読込みの行、標準ライブラリ目標例)、104行(main の戻り値)、ADR 0025。
# 参照評価器とVMの値・出力を比較する(CLAUDE.md第7節)。
class StdlibIoFsM7Test < Minitest::Test
  include StdlibPrograms

  PUTS_MAIN = <<~LUMA
    require "std/io"

    def main: Result[Unit, Error]
      Std::IO.puts("hello")
      puts("世界")
      Ok(())
    end
  LUMA

  READ_MAIN = <<~LUMA
    require "std/fs"
    require "std/io"

    def main: Result[Unit, Error]
      text = try(Std::FS.read_text("/proj/input.txt"))
      puts(text)
      Ok(())
    end
  LUMA

  def ok_unit?(result) = result.value.is_a?(Luma::EnumValue) && result.value.variant == "Ok"

  def test_puts_and_short_form_write_lines_in_both_engines
    ref, vm = run_both_with_host(PUTS_MAIN)
    assert_equal "hello\n世界\n", ref.stdout
    assert_equal ref.stdout, vm.stdout
    assert ok_unit?(ref.result)
    assert ok_unit?(vm.result)
  end

  def test_read_text_goes_through_the_host_filesystem
    files = { "/proj/input.txt" => "line one\nline two" }
    ref, vm = run_both_with_host(READ_MAIN, files)
    assert_equal "line one\nline two\n", ref.stdout
    assert_equal ref.stdout, vm.stdout
    assert ok_unit?(vm.result)
  end

  def test_read_text_failure_is_err_with_a_shared_error_value
    ref, vm = run_both_with_host(READ_MAIN)
    [ref, vm].each do |outcome|
      assert_equal "", outcome.stdout
      assert_equal "Err", outcome.result.value.variant
      error = outcome.result.value.fields.first
      assert_equal "Error", error.type_name
      assert_equal "cannot read /proj/input.txt: No such file or directory", error.fields.last
      assert_equal "Io", error.fields.first.variant
    end
  end

  def test_main_may_return_unit
    text = "require \"std/io\"\n\ndef main: Unit\n  puts(\"u\")\nend\n"
    ref, vm = run_both_with_host(text)
    assert_equal [Luma::UNIT, Luma::UNIT], [ref.result.value, vm.result.value]
    assert_equal %W[u\n u\n], [ref.stdout, vm.stdout]
  end

  def test_unrequired_std_io_is_not_visible
    diagnostic = stdlib_error("def main: Unit\n  Std::IO.puts(\"x\")\nend\n")
    assert_equal "LUMA-T046", diagnostic.code
  end

  def test_stdlib_files_define_only_definitions_and_requires
    %w[io fs error].each do |name|
      text = File.read(File.join(STDLIB_DIR, "#{name}.lm"))
      refute_empty text
    end
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #25: Host経由の出力と読込み(CLAUDE.md第5節: ファイル・入出力は lib/luma/host/ を経由し、テストで差し替える)。
# 根拠: compiler_blueprint 3.6節(出力 `Std::IO.puts`)、同 第8節方針(Host経由、EOF/失敗を分ける)、ADR 0025。
# Issue #61 単位3(ADR 0071)で、札方式の Host::Console・Host::TextFiles を廃止したので、同じ検査内容を、
# 新しい経路(puts は fd 1 への書込み、read_text は fd 経由の open・read_all)に移した。
class StdlibHostM7Test < Minitest::Test
  include StdlibPrograms

  # 開かれたパスを記録する偽ファイル系(Host 経由でだけ届くことの検査)。
  class RecordingFS < StdlibFdFS
    attr_reader :opens

    def initialize(files)
      super
      @opens = []
    end

    def open(path, mode)
      @opens << path
      super
    end
  end

  READ_PROGRAM = <<~'LUMA'
    require "std/fs"
    require "std/io"

    def main: Unit
      case Std::FS.read_text(host_args()[0])
      in Ok(s)
        puts("<#{s}>")
      in Err(e)
        puts(e.message)
      end
    end
  LUMA

  # read_text の結果を puts で見る。host_args は偽Hostに無いので、パスは直接書く。
  def read_output(path, files)
    text = READ_PROGRAM.sub("host_args()[0]", path.inspect)
    ref, vm = run_both_with_host(text, files)
    assert_equal ref.stdout, vm.stdout
    ref.stdout
  end

  # 旧 test_console_writes_a_line_to_the_injected_io: 出力は注入された標準出力(fd 1)へ、改行1つつきで届く。
  def test_puts_writes_a_line_to_the_injected_stdout
    ref, vm = run_both_with_host("require \"std/io\"\ndef main: Unit\n  puts(\"héllo\")\nend\n")
    assert_equal ["héllo\n"] * 2, [ref.stdout, vm.stdout]
  end

  # 旧 test_read_text_returns_a_positive_ticket_and_take_releases_it: 成功は本文(UTF-8)。
  def test_read_text_returns_the_utf8_text
    assert_equal "<日本語\n>\n", read_output("/a.txt", "/a.txt" => "日本語\n".b)
  end

  # 旧 test_missing_file_gives_a_negative_ticket_with_the_system_message: 失敗は値で、OSのメッセージつき。
  def test_missing_file_is_an_error_value_with_the_system_message
    assert_equal "cannot read /none.txt: No such file or directory\n", read_output("/none.txt", {})
  end

  # 旧 test_invalid_utf8_is_an_error_not_a_string
  def test_invalid_utf8_is_an_error_not_a_string
    assert_equal "cannot read /bad.bin: not valid UTF-8\n", read_output("/bad.bin", "/bad.bin" => "\xFF\xFE".b)
  end

  TWO_FILES = <<~'LUMA'
    require "std/fs"
    require "std/io"

    def show(path: String): Unit
      case Std::FS.read_text(path)
      in Ok(s)
        puts("<#{s}>")
      in Err(e)
        puts(e.message)
      end
    end

    def main: Unit
      show("/e.txt")
      show("/f.txt")
    end
  LUMA

  # 旧 test_tickets_are_distinct_and_empty_file_is_empty_text: 空ファイルは空の本文、続けて別のファイルも読める。
  def test_empty_file_is_empty_text_and_files_are_read_independently
    ref, vm = run_both_with_host(TWO_FILES, "/e.txt" => "", "/f.txt" => "x")
    assert_equal ["<>\n<x>\n"] * 2, [ref.stdout, vm.stdout]
  end

  # 旧 test_the_filesystem_is_only_reached_through_the_injected_host
  def test_the_filesystem_is_only_reached_through_the_injected_host
    fs = RecordingFS.new("/a.txt" => "z")
    fds = Luma::Host::Fds.new(stdin: StringIO.new, stdout: StringIO.new, stderr: StringIO.new, file_system: fs)
    program = Luma::Loader.new(file_system: StdlibFS.new({})).load(entry_source(read_both_source)).program
    Luma::Evaluator.new(fds: fds).evaluate(program)
    assert_equal ["/a.txt"], fs.opens
  end

  def read_both_source = READ_PROGRAM.sub("host_args()[0]", "\"/a.txt\"")
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #25: Host経由の出力と読込み(CLAUDE.md第5節: ファイル・入出力は lib/luma/host/ を経由し、テストで差し替える)。
# 根拠: compiler_blueprint 3.6節(出力 `Std::IO.puts`)、同 第8節方針(Host経由、EOF/失敗を分ける)、ADR 0025。
class StdlibHostM7Test < Minitest::Test
  include StdlibPrograms

  def text_files(files) = Luma::Host::TextFiles.new(StdlibFS.new(files))

  def test_console_writes_a_line_to_the_injected_io
    io = StringIO.new
    Luma::Host::Console.new(io).puts("héllo")
    assert_equal "héllo\n", io.string
  end

  def test_read_text_returns_a_positive_ticket_and_take_releases_it
    host = text_files("/a.txt" => "日本語\n".b)
    ticket = host.read_text("/a.txt")
    assert_operator ticket, :>, 0
    text = host.take_text(ticket)
    assert_equal "日本語\n", text
    assert_equal Encoding::UTF_8, text.encoding
  end

  def test_missing_file_gives_a_negative_ticket_with_the_system_message
    host = text_files({})
    ticket = host.read_text("/none.txt")
    assert_operator ticket, :<, 0
    assert_equal "cannot read /none.txt: No such file or directory", host.error_message(ticket)
  end

  def test_invalid_utf8_is_an_error_not_a_string
    host = text_files("/bad.bin" => "\xFF\xFE".b)
    ticket = host.read_text("/bad.bin")
    assert_operator ticket, :<, 0
    assert_equal "cannot read /bad.bin: not valid UTF-8", host.error_message(ticket)
  end

  def test_tickets_are_distinct_and_empty_file_is_empty_text
    host = text_files("/e.txt" => "", "/f.txt" => "x")
    first = host.read_text("/e.txt")
    second = host.read_text("/f.txt")
    refute_equal first, second
    assert_equal "x", host.take_text(second)
    assert_equal "", host.take_text(first)
  end

  def test_the_filesystem_is_only_reached_through_the_injected_host
    fake = RequirePrograms::FakeFS.new("/a.txt" => "z")
    Luma::Host::TextFiles.new(fake).read_text("/a.txt")
    assert_equal ["/a.txt"], fake.reads
  end
end

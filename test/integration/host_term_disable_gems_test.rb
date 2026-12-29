# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #102 受け入れ条件: `--disable-gems` で動く検査(`io/console` は Ruby 公式の標準拡張。外部 gem・FFI・C拡張を使わない)と、
# `docs/dependencies.md` への記録。根拠: CLAUDE.md 1節・3節、ADR 0107「Ruby 標準 API への対応」、ADR 0115。
class HostTermDisableGemsTest < Minitest::Test
  include LumaTestHelper

  SCRIPT = <<~'RUBY'
    require "luma"
    before = $LOADED_FEATURES.grep(/io\/console/)
    # 実の IO(非 TTY)で: Terminal は io/console を読み込み、raw!・winsize は NotATerminal、tty? は偽。
    t = Luma::Host::Terminal.new(io: File.open("/dev/null"))
    errors = [:raw!, :winsize].map do |m|
      t.public_send(m)
    rescue Luma::Host::Terminal::NotATerminal => e
      e.message
    end
    reader, writer = IO.pipe
    p2 = Luma::Host::Terminal.new(io: reader)
    puts [before.empty?, $LOADED_FEATURES.grep(/io\/console/).size.positive?, t.tty?, errors.inspect,
          p2.readable_within?(0), (writer.close; p2.readable_within?(0)), t.raw?].join(" ")
  RUBY

  def test_terminal_works_with_gems_disabled_and_loads_io_console_lazily
    lib = File.join(ROOT, "lib")
    out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", SCRIPT, chdir: ROOT)
    assert_equal "", err
    assert status.success?
    assert_equal 'true true false ["not a terminal", "not a terminal"] false true false', out.strip
  end

  def test_io_console_is_not_loaded_by_a_plain_run
    src = File.join(ROOT, "examples/arithmetic.lm")
    script = 'require "luma"; Luma::CLI.new(["run", ARGV[0]], stdout: StringIO.new, stderr: StringIO.new).run; ' \
             "puts $LOADED_FEATURES.grep(/io\\/console/).size"
    lib = File.join(ROOT, "lib")
    command = [RbConfig.ruby, "--disable-gems", "-I#{lib}", "-rstringio", "-e", script, src]
    out, _err, status = Open3.capture3(*command, chdir: ROOT)
    assert status.success?
    assert_equal "0", out.strip, "偽IOだけの実行(通常の run)では io/console を読まない"
  end

  def test_dependencies_md_records_io_console
    text = File.read(File.join(ROOT, "docs/dependencies.md"), encoding: Encoding::UTF_8)
    line = text.lines.find { |l| l.start_with?("| `io/console`") }
    refute_nil line, "言語本体の表に io/console の行がある"
    ["lib/luma/host/terminal.rb", "default gem", "4.1.0", "host_term_raw"].each { |w| assert_includes line, w }
    assert_includes text, "docs.ruby-lang.org/en/4.1/standard_library_md.html"
    assert_includes text, "未検証"
  end
end

# frozen_string_literal: true

require "test_helper"

# Host::Jit(Issue #90 段階2、ADR 0125): `luma run`/`exec` の実行前に、Ruby 標準の YJIT を有効にする窓口。
# YJIT は処理系の速度だけを変える。値・trace・trap・バイトコード形式は変わらない(VMDispatchTest が固定する)。
# 使えない構成(YJIT なしのビルド、未定義)では何もしない。窓口をテストで差し替えられるよう、runtime を引数で受ける。
class HostJitTest < Minitest::Test
  # 有効化できる偽の YJIT。
  class FakeYjit
    attr_reader :calls

    def initialize(enabled: false)
      @enabled = enabled
      @calls = 0
    end

    def enabled? = @enabled

    def enable
      @calls += 1
      @enabled = true
    end
  end

  def test_enables_when_available_and_off
    fake = FakeYjit.new
    assert_equal :enabled, Luma::Host::Jit.activate(fake)
    assert_equal 1, fake.calls
  end

  def test_does_not_enable_twice
    fake = FakeYjit.new(enabled: true)
    assert_equal :already, Luma::Host::Jit.activate(fake)
    assert_equal 0, fake.calls
  end

  def test_does_nothing_without_a_yjit_runtime
    assert_equal :unavailable, Luma::Host::Jit.activate(nil)
    assert_equal :unavailable, Luma::Host::Jit.activate(Object.new)
  end

  def test_default_runtime_is_ruby_yjit_when_defined
    expected = defined?(RubyVM::YJIT) ? RubyVM::YJIT : nil
    assert_equal expected, Luma::Host::Jit.default_runtime
  end

  # 実行が有効化を行う: luma run の子プロセス内で YJIT が有効になる(YJIT 付きのビルドのときだけ検査する)。
  def test_luma_run_enables_yjit_in_the_process
    skip "このRubyはYJITを持たない" unless defined?(RubyVM::YJIT)
    script = <<~RUBY
      $LOAD_PATH.unshift(#{File.join(LumaTestHelper::ROOT, 'lib').inspect})
      require "luma"
      require "stringio"
      out = StringIO.new
      Luma::CLI.new(["run", #{File.join(LumaTestHelper::ROOT, 'examples/arithmetic.lm').inspect}], stdout: out).run
      puts RubyVM::YJIT.enabled?
    RUBY
    out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-e", script)
    assert status.success?, err
    assert_equal "true", out.strip
  end
end

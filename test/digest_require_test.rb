# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "open3"
require "rbconfig"

# CI 障害(Digest::SHA256 の autoload 競合)の回帰検査。
# `require "digest"` だけでは Digest::SHA256 は const_missing で遅延読込みになり、並列の初回参照が競合する。
# diff_harness は読込み直後に Digest::SHA256 を autoload でなく定義済みにしておく。
class DigestRequireTest < Minitest::Test
  include LumaTestHelper

  def test_diff_harness_loads_sha256_eagerly
    script = <<~RUBY
      require "diff_harness"
      abort "undefined" unless Digest.const_defined?(:SHA256, false) && !Digest.autoload?(:SHA256)
      puts Digest::SHA256.new.update("a").hexdigest
    RUBY
    inc = ["-I#{File.join(ROOT, 'lib')}", "-I#{File.join(ROOT, 'test')}"]
    out, err, st = Open3.capture3(RbConfig.ruby, *inc, "-e", script)
    assert st.success?, err
    assert_equal "ca978112ca1bbdcafac231b39a23dc4da786eff8147c4e72b9807785afee48bb", out.strip
  end
end

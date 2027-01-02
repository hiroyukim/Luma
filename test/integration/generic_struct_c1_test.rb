# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "generic_struct_helpers"
require "tmpdir"
require "open3"

# Issue #92 受け入れ条件6: C1 への移植は別 Issue。C1 は、ジェネリックな構造体を「未対応」と表示して終了コード2にする
# (成功を装わない)。根拠: ADR 0130 決定6、compiler/README.md、Issue #66・#75(C1 の未対応の扱い)。
class GenericStructC1Test < Minitest::Test
  include GenericStructHelpers

  ROOT = File.expand_path("../..", __dir__)
  UNSUPPORTED = /\Aluma: (ast|build) は C1 では未対応です\(ジェネリックな構造体 struct Pair\[\.\.\.\]\)\n\z/

  def c1(*)
    lbc = SH3Helpers.shared_c1_lbc
    out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}",
                                      File.join(ROOT, "bin/luma"), "exec", lbc, "--", *, chdir: ROOT)
    [out, err, status.exitstatus]
  end

  def test_c1_ast_and_build_report_unsupported_with_exit_code_two
    Dir.mktmpdir do |dir|
      path = File.join(dir, "g.lm")
      File.write(path, with_pair("0"))
      [["ast", path], ["build", path, "-o", File.join(dir, "o.lbc")]].each do |args|
        out, err, code = c1(*args)
        assert_equal ["", 2], [out, code], args.first
        assert_match UNSUPPORTED, err, args.first
        refute File.exist?(File.join(dir, "o.lbc"))
      end
    end
  end
end

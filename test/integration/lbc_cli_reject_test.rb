# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"
require "tmpdir"

# 仕様: docs/spec/compiler_blueprint.md 5節末尾・10節(不正な.lbcは終了コード2、診断はstderr、stdoutは空)。
class LbcCLIRejectTest < Minitest::Test
  include LbcHelpers

  # 非互換バージョンと不正入力は終了コード2、診断codeはstderr。
  def test_exec_rejects_incompatible_version_and_garbage
    with_files do |dir|
      lbc = File.join(dir, "p.lbc")
      doc = JSON.parse(lbc_of("1 + 2")[2]).merge("format_version" => 2)
      File.write(lbc, JSON.generate(doc))
      out, err, code = run_luma("exec", lbc)
      assert_equal [2, ""], [code, out]
      assert_match(/error\[LUMA-B003\]/, err)

      File.write(lbc, "garbage")
      out, err, code = run_luma("exec", lbc)
      assert_equal [2, ""], [code, out]
      assert_match(/error\[LUMA-B001\]/, err)
      assert_equal 2, run_luma("disasm", lbc)[2]
    end
  end

  # 読込み後のVerifier拒否。
  def test_exec_rejects_unverifiable_bytecode
    with_files do |dir|
      lbc = File.join(dir, "p.lbc")
      doc = JSON.parse(lbc_of("1 + 2")[2])
      doc["instructions"][0]["operand"] = 50
      File.write(lbc, JSON.generate(doc))
      out, err, code = run_luma("exec", lbc)
      assert_equal [2, ""], [code, out]
      assert_match(/test\.lm:1:1: error\[LUMA-V002\]/, err)
      assert_match(/LUMA-V002/, err)
      assert_equal 2, run_luma("disasm", lbc)[2]
    end
  end

  def test_exec_without_embedded_source_reports_trap_without_location
    with_files do |dir|
      lbc = File.join(dir, "p.lbc")
      File.write(lbc, Luma::Bytecode::Serializer.dump(compile(PROGRAMS[:trap])))
      out, err, code = run_luma("exec", lbc)
      assert_equal [1, ""], [code, out]
      assert_match(/\Aerror\[LUMA-R001\]: division by zero/, err)
    end
  end
end

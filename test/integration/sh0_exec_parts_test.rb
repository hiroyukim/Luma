# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "fileutils"
require "json"

# Issue #60(SH0: 決定的な .lbc 出力と、exec がコンパイラ部品を読み込まない検査)。CLIは別Rubyプロセスで検査する。
# 根拠: docs/spec/self_hosting.md 2節(C1/C2の実行時にRuby製コンパイラ部品を呼ばない)、3節(決定的な出力)、
# 7節 SH0、8節(--disable-gems)、ADR 0068。
class SH0ExecPartsTest < Minitest::Test
  include LumaTestHelper

  LIB = File.join(LumaTestHelper::ROOT, "lib")

  BIN = File.join(LumaTestHelper::ROOT, "bin/luma")

  def luma(*, chdir: LumaTestHelper::ROOT)
    out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{LIB}", BIN, *, chdir: chdir)
    [out, err, status.exitstatus]
  end

  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    command, path, out = ARGV
    Luma::CLI.new([command, path], stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out, $LOADED_FEATURES.join("\n"))
  RUBY

  # command を別プロセスで動かし、そこで読み込まれた luma 配下のファイル(lib からの相対パス)を返す。
  def loaded_luma_files(command, path)
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      _out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{LIB}", "-e", FEATURE_SCRIPT,
                                         command, path, list)
      assert_predicate status, :success?, err
      File.read(list).split("\n").select { |f| f.start_with?("#{LIB}/") }.map { |f| f.delete_prefix("#{LIB}/") }
    end
  end

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  def teardown
    (@dirs || []).each { |d| FileUtils.remove_entry(d) if File.directory?(d) }
  end

  def lbc_of(example)
    dir = Dir.mktmpdir("luma-parts")
    (@dirs ||= []) << dir
    lbc = File.join(dir, "p.lbc")
    assert_equal ["", "", 0], luma("build", example, "-o", lbc)
    lbc
  end

  # 2節: exec の実行時に、Lexer・Parser・Resolver・型検査・Compiler(と、それらが使うLoader・AST・HIR・MIR)を読み込まない。
  def test_exec_does_not_load_compiler_parts
    %w[examples/arithmetic.lm examples/structs.lm examples/enums.lm examples/arrays.lm].each do |example|
      files = loaded_luma_files("exec", lbc_of(example))
      assert_empty files.grep(COMPILER_PARTS), "#{example}: compiler parts loaded"
    end
  end

  # 2節: exec が必要とする部品(VM、Verifier、.lbc、Host、ヒープ)は読み込まれる(検査が空振りでないことの対照)。
  def test_exec_loads_runtime_parts
    files = loaded_luma_files("exec", lbc_of("examples/arithmetic.lm"))
    %w[luma/vm.rb luma/bytecode/verifier.rb luma/bytecode/serializer.rb luma/host/fds.rb luma/heap.rb].each do |part|
      assert_includes files, part
    end
  end

  # 検査の有効性: build は同じ検査でコンパイラ部品を読み込んでいる(検査器が壊れていないことの対照)。
  def test_build_does_load_compiler_parts
    Dir.mktmpdir do |dir|
      out = File.join(dir, "o.lbc")
      src = File.join(LumaTestHelper::ROOT, "examples/arithmetic.lm")
      files = loaded_luma_files_for_build(src, out)
      %w[luma/lexer.rb luma/parser.rb luma/resolver.rb luma/type_checker.rb luma/compiler.rb].each do |part|
        assert_includes files, part
      end
    end
  end

  def loaded_luma_files_for_build(src, out)
    list = "#{out}.features"
    script = FEATURE_SCRIPT.sub("[command, path]", %([command, path, "-o", ARGV[3]]))
    _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{LIB}", "-e", script, "build", src, list, out)
    assert_predicate status, :success?, err
    File.read(list).split("\n").select { |f| f.start_with?("#{LIB}/") }.map { |f| f.delete_prefix("#{LIB}/") }
  end

  # 2節: trap時の位置付き診断も、コンパイラ部品なしで出せる(埋め込みソースを使う)。
  def test_exec_trap_with_location_does_not_load_compiler_parts
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "z.lm"), "def main: Int\n  1 / 0\nend\n")
      lbc = File.join(dir, "z.lbc")
      assert_equal ["", "", 0], luma("build", File.join(dir, "z.lm"), "-o", lbc)
      assert_empty loaded_luma_files("exec", lbc).grep(COMPILER_PARTS)
      _out, err, code = luma("exec", lbc)
      assert_equal 1, code
      assert_match(/z\.lm:2:3: error\[LUMA-R001\]/, err)
    end
  end
end

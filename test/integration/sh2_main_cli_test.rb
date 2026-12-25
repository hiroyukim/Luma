# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #62(SH2): compiler/main.lm(C1の入口)のCLIを別Rubyプロセス(--disable-gems)で検査する。C0を基準に比べる。
# 根拠: Issue #62 の受け入れ条件1・4・5・6、docs/spec/self_hosting.md 2節・7節(SH2)、6節(host_args)、ADR 0067。
# 既知の差: C1は終了コードを選べない(Host ABI に exit が無い。self_hosting.md 6節)ので、C0が2を返す場面で1(main の Err)を返す。
class SH2MainCLITest < Minitest::Test
  include LumaTestHelper

  LIB = File.join(LumaTestHelper::ROOT, "lib")
  MAIN = File.join(LumaTestHelper::ROOT, "compiler/main.lm")
  UNSUPPORTED = /未対応/

  def self.c1_lbc
    @c1_lbc ||= begin
      dir = Dir.mktmpdir
      path = File.join(dir, "c1.lbc")
      out, err, code = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{LIB}",
                                      File.join(LumaTestHelper::ROOT, "bin/luma"), "build", MAIN, "-o", path,
                                      chdir: LumaTestHelper::ROOT).then { |o, e, s| [o, e, s.exitstatus] }
      raise "build of compiler/main.lm failed: #{err}" unless [out, code] == ["", 0]

      path
    end
  end

  def c1(*) = run_luma("exec", self.class.c1_lbc, "--", *)

  def c0(*) = run_luma(*)

  def sample_source = File.join(LumaTestHelper::ROOT, "examples/arithmetic.lm")

  # 受け入れ条件1・5: tokens/ast は host_args から受け取り、ソースを読んだうえで「未対応」と明示して非0終了する。
  # 成功を装わず、stdout には何も出さない。
  def test_tokens_and_ast_report_unsupported_and_exit_nonzero
    [%w[tokens], %w[ast], ["tokens", "--json"], ["ast", "--json"]].each do |cmd|
      out, err, code = c1(*cmd.first(1), sample_source, *cmd.drop(1))
      assert_equal "", out, cmd.inspect
      assert_match(UNSUPPORTED, err, cmd.inspect)
      assert_match(/#{cmd.first}/, err)
      refute_equal 0, code, cmd.inspect
    end
  end

  # 受け入れ条件1: --json は位置によらず取り除かれる(C0は argv から delete する)。
  def test_json_flag_position_is_free
    out, err, code = c1("tokens", "--json", sample_source)
    assert_equal "", out
    assert_match(UNSUPPORTED, err)
    refute_equal 0, code
  end

  # 受け入れ条件1: 使い方の誤りは、C0と同じメッセージとUSAGEをstderrへ(終了コードは既知の差)。C1の最後に「error:」行が付く。
  def test_usage_errors_have_c0_message_on_stderr
    [[], ["bogus"], ["tokens"], ["tokens", "a.lm", "b.lm"], ["ast", "--json"]].each do |args|
      _o, c0_err, c0_code = c0(*args)
      out, err, code = c1(*args)
      assert_equal 2, c0_code
      assert_equal "", out, args.inspect
      assert err.start_with?(c0_err), "#{args.inspect}\nC0: #{c0_err}\nC1: #{err}"
      refute_equal 0, code, args.inspect
    end
  end

  # 受け入れ条件1: 読込み失敗は stderr へ `luma: cannot read PATH: ...`。メッセージ本体はHost(fd)由来でC0の
  # SystemCallError のメッセージとは文言が違う(既知の差)。
  def test_unreadable_source_is_reported_on_stderr
    out, err, code = c1("tokens", "/nonexistent/none.lm")
    assert_equal "", out
    assert_match(%r{\Aluma: cannot open /nonexistent/none\.lm: No such file or directory}, err)
    refute_equal 0, code
    _o, c0_err, = c0("tokens", "/nonexistent/none.lm")
    assert_includes c0_err, "cannot read /nonexistent/none.lm: No such file or directory"
  end

  # 受け入れ条件4: エラー・診断は stdout に混ざらない(全ケースで stdout は空)。
  def test_stdout_stays_empty_on_every_failure
    [[], ["bogus"], ["tokens", "/nonexistent.lm"], ["hir", sample_source]].each do |args|
      out, = c1(*args)
      assert_equal "", out, args.inspect
    end
  end

  # 受け入れ条件5: C1にまだ無いC0のサブコマンドも未対応と明示して非0(成功を装わない)。
  def test_other_c0_commands_are_unsupported
    %w[hir ir run build exec disasm].each do |cmd|
      out, err, code = c1(cmd, sample_source)
      assert_equal "", out, cmd
      assert_match(UNSUPPORTED, err, cmd)
      refute_equal 0, code, cmd
    end
  end

  # `luma run compiler/main.lm -- ...` でも `build` + `exec` と同じ結果(stderrの同一性)。
  def test_run_and_exec_agree
    assert_equal c1("tokens", sample_source), run_luma("run", MAIN, "--", "tokens", sample_source)
  end

  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    lbc, out, *args = ARGV
    Luma::CLI.new(["exec", lbc, "--", *args], stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out, $LOADED_FEATURES.join("\n"))
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  # 受け入れ条件6(SH0の検査の維持): C1の exec 中に、Ruby製のLexer・Parser等を読み込まない。
  def test_exec_of_c1_does_not_load_compiler_parts
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{LIB}", "-e", FEATURE_SCRIPT,
                                       self.class.c1_lbc, list, "tokens", sample_source)
      assert_predicate status, :success?, err
      files = File.read(list).split("\n").select { |f| f.start_with?("#{LIB}/") }.map { |f| f.delete_prefix("#{LIB}/") }
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
    end
  end
end

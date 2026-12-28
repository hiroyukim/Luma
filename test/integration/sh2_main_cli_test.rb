# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "fileutils"

# Issue #62(SH2): compiler/main.lm(C1の入口)のCLIを別Rubyプロセス(--disable-gems)で検査する。C0を基準に比べる。
# 根拠: Issue #62 の受け入れ条件1・4・5・6、docs/spec/self_hosting.md 2節・7節(SH2)、6節(host_args)、ADR 0067。
# 終了コードは host_exit(ADR 0073・0074、Issue #71)でC0と同じ2を返す。`error: exit status N` の行は出さない。
class SH2MainCLITest < Minitest::Test
  include LumaTestHelper

  LIB = File.join(LumaTestHelper::ROOT, "lib")
  MAIN = File.join(LumaTestHelper::ROOT, "compiler/main.lm")
  UNSUPPORTED = /未対応/

  def self.c1_lbc
    @c1_lbc ||= begin
      dir = Dir.mktmpdir("luma-main-cli")
      at_exit { FileUtils.remove_entry(dir) if File.directory?(dir) }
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

  # 受け入れ条件1・5: ast は host_args から受け取り、ソースを読んで Lexer・Parser(Issue #66)につなぐ。C0 と同じ出力。
  # Parser 後半(ADR 0084)で、前半では「未対応」と明示していた struct 等も同じ出力になった。tokens は
  # test/integration/sh2_lexer_cli_test.rb、ast の詳細は sh2_parser_*_test.rb。
  def test_ast_matches_c0_for_arithmetic_and_for_former_out_of_scope_source
    [[], ["--json"]].each do |extra|
      assert_equal c0("ast", sample_source, *extra), c1("ast", sample_source, *extra), extra.inspect
    end
    Dir.mktmpdir do |dir|
      path = File.join(dir, "back_half.lm")
      File.write(path, "struct P\n  x: Int\nend\n")
      [[], ["--json"]].each do |extra|
        assert_equal c0("ast", path, *extra), c1("ast", path, *extra), extra.inspect
      end
      out, err, code = c1("ast", path)
      assert_equal ["Program(StructDef(P, [FieldDecl(x, Int)]))\n", "", 0], [out, err, code]
    end
  end

  # 受け入れ条件1: --json は位置によらず取り除かれる(C0は argv から delete する)。
  def test_json_flag_position_is_free
    assert_equal c1("tokens", "--json", sample_source), c1("tokens", sample_source, "--json")
    assert_equal c1("ast", "--json", sample_source), c1("ast", sample_source, "--json")
    assert_equal c0("ast", "--json", sample_source), c1("ast", "--json", sample_source)
  end

  # Issue #71 / ADR 0073 決定1(self_hosting.md 7節): 使い方の誤りは、C0と同じメッセージとUSAGE(stderrは完全一致)と終了コード2。
  # `error: exit status N` の行は出さない。
  def test_usage_errors_have_c0_message_on_stderr
    [[], ["bogus"], ["tokens"], ["tokens", "a.lm", "b.lm"], ["ast", "--json"]].each do |args|
      _o, c0_err, c0_code = c0(*args)
      out, err, code = c1(*args)
      assert_equal 2, c0_code
      assert_equal "", out, args.inspect
      assert_equal c0_err, err, args.inspect
      refute_includes err, "exit status"
      assert_equal c0_code, code, args.inspect
    end
  end

  # Issue #70 / ADR 0073 決定2: 読込み失敗の文言はC0とC1で同じ `luma: cannot read PATH: 理由`。
  # C0 は Ruby 内部の ` @ rb_sysopen - ...` を出さない(CLAUDE.md 第8節)。C1 の終了コードは別Issue(host_exit)。
  def test_unreadable_source_is_reported_on_stderr
    out, err, code = c1("tokens", "/nonexistent/none.lm")
    assert_equal "", out
    assert_equal "luma: cannot read /nonexistent/none.lm: No such file or directory\n", err
    assert_equal 2, code
  end

  # 受け入れ条件4: エラー・診断は stdout に混ざらない(全ケースで stdout は空)。
  def test_stdout_stays_empty_on_every_failure
    [[], ["bogus"], ["tokens", "/nonexistent.lm"], ["hir", sample_source]].each do |args|
      out, = c1(*args)
      assert_equal "", out, args.inspect
    end
  end

  # 受け入れ条件5: C1にまだ無いC0のサブコマンドも未対応と明示して非0(成功を装わない)。
  # `build` は Issue #75(SH3 の最初の縦スライス、ADR 0088・0092)で C1 に実装した(sh3_core_diff_test が検査)ので、この一覧から外した。
  def test_other_c0_commands_are_unsupported
    %w[hir ir run exec disasm].each do |cmd|
      out, err, code = c1(cmd, sample_source)
      assert_equal "", out, cmd
      assert_match(UNSUPPORTED, err, cmd)
      assert_equal 2, code, cmd
      refute_includes err, "exit status", cmd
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
    code = Luma::CLI.new(["exec", lbc, "--", *args], stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out, $LOADED_FEATURES.join("\n"))
    exit code
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  # 受け入れ条件6(SH0の検査の維持): C1の exec 中に、Ruby製のLexer・Parser等を読み込まない。
  def test_exec_of_c1_does_not_load_compiler_parts
    assert_no_compiler_parts_loaded(0, "ast")
  end

  # Issue #71: 終了コードを host_exit で返す経路(tokens・ast、CLI不正)でも、Ruby製のコンパイラ部品を読み込まない。
  def test_exec_of_c1_usage_error_does_not_load_compiler_parts
    assert_no_compiler_parts_loaded(2, "bogus")
  end

  def assert_no_compiler_parts_loaded(expected_status, *args)
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{LIB}", "-e", FEATURE_SCRIPT,
                                       self.class.c1_lbc, list, *args, sample_source)
      assert_equal expected_status, status.exitstatus, "#{args}: #{err}"
      files = File.read(list).split("\n").select { |f| f.start_with?("#{LIB}/") }.map { |f| f.delete_prefix("#{LIB}/") }
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
    end
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "diff_sh3_verify_inputs"
require "stringio"

# Issue #81(SH3: Verifier の Luma 移植): C1 の `verify <file.lbc>` を、C0 の `verify` と比べる(ADR 0096)。
# 根拠: docs/spec/self_hosting.md 7節 SH3・8節(差分テスト)、ADR 0004・0011(Verifier の検査)、ADR 0088・0096。
# 比べるもの: stdout・stderr(code・位置・メッセージ)・終了コード。期待する code は DiffSh3VerifyInputs に手で固定している。
class SH3VerifyDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  V = DiffSh3VerifyInputs
  MODE = ["verify"].freeze
  UNSUPPORTED = /\Aluma: verify は C1 では未対応です\([^\n]*\)\n\z/

  class << self
    def lbc = @lbc ||= S.build_c1

    def c0 = @c0 ||= H::Runners.memoize(H::Runners.c0)

    def c1 = @c1 ||= H::Runners.memoize(H::Runners.c1(lbc))

    def dir
      @dir ||= Dir.mktmpdir("luma-sh3-verify").tap do |d|
        at_exit { FileUtils.remove_entry(d) if File.directory?(d) }
      end
    end

    def write(name, text)
      path = File.join(dir, "#{name}.lbc")
      File.binwrite(path, text)
      path
    end

    def input(name, text, scope: :in)
      H::Input.new(name: name, path: write(name, text), kind: :sh3_verify, scope: scope)
    end

    # C0 の `verify` と、C1 の `verify` を比べる(全テストで1回だけ走らせ、実行器が結果を覚える)。
    def report(group, inputs) = (@reports ||= {})[group] ||= H.compare(inputs, c0: c0, c1: c1, modes: [MODE])

    def corpus
      @corpus ||= V.corpus.reject { |c| c.code == "LUMA-B001" }.map do |c|
        [c, input(c.name, c.text, scope: c.scope)]
      end
    end

    attr_accessor :c0_built

    def in_scope = corpus.select { |c, _| c.scope == :in }

    def out_of_scope = corpus.select { |c, _| c.scope == :out }

    def verify_c1(input) = c1.call(MODE, input.path)
  end

  # 受け入れ条件1(手書きの不正 .lbc で C1 の結果が C0 と一致): code・位置・メッセージ・終了コード・stdout が一致する。
  # 期待する code は手で固定(C0 の出力をなぞるだけにしない)。合格は stdout の1行・終了コード0、不合格は stdout が空・終了コード2。
  def test_hand_written_lbc_results_match_c0_with_the_expected_codes
    report = self.class.report(:in_scope, self.class.in_scope.map(&:last))
    assert_equal self.class.in_scope.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    self.class.in_scope.each do |c, input|
      out, err, status = self.class.verify_c1(input)
      c.code ? assert_rejected(c, out, err, status) : assert_accepted(c, out, err, status)
    end
  end

  def assert_rejected(item, out, err, status)
    assert_equal ["", 2], [out, status], item.name
    assert_equal 1, err.lines.size, "#{item.name}: 診断は1行だけ"
    assert_includes err, "error[#{item.code}]", item.name
  end

  def assert_accepted(item, out, err, status)
    assert_match(/\Aok: verified \d+ instructions, \d+ functions\n\z/, out, item.name)
    assert_equal ["", 0], [err, status], item.name
  end

  def test_corpus_covers_every_verifier_code_in_scope
    codes = V.corpus.map(&:code).compact.uniq
    %w[LUMA-V001 LUMA-V002 LUMA-V003 LUMA-V004 LUMA-V005 LUMA-V007 LUMA-V008 LUMA-V009 LUMA-V010 LUMA-V011 LUMA-V012
       LUMA-B001 LUMA-B002 LUMA-B003 LUMA-B004].each { |code| assert_includes codes, code }
    assert_operator V.corpus.count { |c| c.code.nil? && c.scope == :in }, :>=, 10
  end

  # 位置: 埋め込みソースがあれば `path:行:列`(列は Unicode スカラー値単位、Span は UTF-8 のバイト位置)、無ければ位置なし。
  def test_diagnostics_carry_the_embedded_source_position_only_when_embedded
    by_name = self.class.in_scope.to_h { |c, input| [c.name, self.class.verify_c1(input)[1]] }
    assert_equal "p.lm:2:1: error[LUMA-V012]: right operand of ADD must be Int, got Bool\n",
                 by_name["src_v012_add_bool_with_position"]
    assert_equal "p.lm:2:6: error[LUMA-V012]: right operand of ADD must be Int, got Bool\n",
                 by_name["src_v012_multibyte_column"]
    assert_match(/\Ap\.lm:\d+:\d+: error\[LUMA-V007\]: branch target 99 is not an instruction of the same function\n\z/,
                 by_name["src_v007_with_position"])
    assert_equal "error[LUMA-V003]: stack underflow at ADD\n", by_name["src_no_span_for_instruction"]
    assert_equal "error[LUMA-V012]: right operand of ADD must be Int, got Bool\n", by_name["v012_add_bool"]
  end

  # 受け入れ条件1: JSON として読めない .lbc(B001)。メッセージ本文は Ruby の json の版に依存する(2.6.3 と 3.3.2 で違う)ので、
  # C1 は同じ接頭辞 `bytecode is not valid JSON` までを揃える。code・stdout・終了コード・接頭辞が C0 と一致する。
  def test_not_json_is_rejected_with_b001_and_the_same_exit_code # rubocop:disable Metrics/AbcSize -- 仕様の項目ごとに1テスト
    V.not_json.each do |name, text|
      input = self.class.input(name, text)
      c0 = self.class.c0.call(MODE, input.path)
      c1 = self.class.verify_c1(input)
      assert_equal [c0[0], c0[2]], [c1[0], c1[2]], name
      assert_equal ["", 2], [c1[0], c1[2]], name
      assert_match(/\Aerror\[LUMA-B001\]: bytecode is not valid JSON/, c1[1], name)
      assert_match(/\Aerror\[LUMA-B001\]: bytecode is not valid JSON/, c0[1], name)
    end
    invalid_utf8 = self.class.verify_c1(self.class.input("b001_invalid_utf8", V.not_json.fetch("b001_invalid_utf8")))
    assert_equal "error[LUMA-B001]: bytecode is not valid JSON: invalid UTF-8\n", invalid_utf8[1]
  end

  # 受け入れ条件5・「未対応と明示」: C1 が出せない/扱えない範囲(文字列・構造体・配列・範囲外の命令と型)は、成功を装わず、未対応と表示して非0。
  def test_out_of_scope_programs_are_reported_unsupported_not_accepted
    inputs = self.class.out_of_scope.map(&:last)
    assert_operator inputs.size, :>=, 6
    report = self.class.report(:out_of_scope, inputs)
    assert_equal inputs.size, report.count(:out_of_scope), report.to_s
    inputs.each do |input|
      out, err, status = self.class.verify_c1(input)
      assert_equal ["", 2], [out, status], input.name
      assert_match UNSUPPORTED, err, input.name
    end
  end

  # 受け入れ条件2: C0 が出す正しい .lbc。範囲内(Int/Bool/Unit)の全件(DiffSh3Inputs の範囲内39件と examples/・bench/ の範囲内8件)を
  # C1 の Verifier が受理する。範囲外の examples/ は C0 が受理するが、C1 は未対応と表示する(成功を装わない)。
  def test_every_in_scope_lbc_from_c0_is_accepted_by_c1
    inputs = c0_built_inputs
    in_scope = inputs.select { |i| i.scope == :in }
    assert_equal DiffSh3Inputs::VALID.size + DiffSh3Inputs::IN_SCOPE_FILES.size, in_scope.size, "C0 の build が失敗した入力がある"
    report = self.class.report(:c0_built, in_scope)
    assert_equal in_scope.size, report.count(:match), report.to_s
    in_scope.each do |input|
      out, err, status = self.class.verify_c1(input)
      assert_match(/\Aok: verified/, out, input.name)
      assert_equal ["", 0], [err, status], input.name
    end
  end

  def test_out_of_scope_examples_from_c0_are_reported_unsupported
    out_of_scope = c0_built_inputs.select { |i| i.scope == :out }
    assert_operator out_of_scope.size, :>=, 5
    report = self.class.report(:c0_built_out, out_of_scope)
    # C1 は未対応と表示する(範囲外)。範囲内の命令だけの .lbc(例: モジュールを平坦化した examples/modules.lm)なら、C0 と一致して受理する。
    assert_equal out_of_scope.size, report.count(:out_of_scope) + report.count(:match), report.to_s
    assert_operator report.count(:out_of_scope), :>=, 3, report.to_s
  end

  # C0 の `build`(進程内)で作った .lbc。範囲内の入力は :in、範囲外の examples/ は :out。
  def c0_built_inputs = self.class.c0_built ||= build_c0_inputs

  def build_c0_inputs # rubocop:disable Metrics/AbcSize -- 入力の組み立て
    sources = DiffSh3Inputs::VALID.map { |n, text| ["valid_#{n}", text, :in] }
    sources += DiffSh3Inputs::IN_SCOPE_FILES.map { |f| ["file_#{f.tr('/.', '__')}", File.read(File.join(S::ROOT, f)), :in] }
    # 範囲外の examples/ は、3件に1件を見本にする(C1 の起動が1回 約1秒かかるので、全件は走らせない)。
    rest = (Dir.glob("examples/**/*.lm", base: S::ROOT).sort - DiffSh3Inputs::IN_SCOPE_FILES).each_slice(3).map(&:first)
    sources += rest.map { |f| ["file_#{f.tr('/.', '__')}", File.read(File.join(S::ROOT, f)), :out] }
    built = sources.filter_map { |name, text, scope| (lbc = c0_build(name, text)) && [name, lbc, scope] }
    built.map { |name, lbc, scope| self.class.input(name, lbc, scope: scope) }
  end

  def c0_build(name, text)
    Dir.mktmpdir do |dir|
      src = File.join(dir, "#{name}.lm")
      out = File.join(dir, "#{name}.lbc")
      File.write(src, text)
      code = Luma::CLI.new(["build", src, "-o", out], stdout: StringIO.new, stderr: StringIO.new,
                                                      stdin: StringIO.new).run
      # C0 が単独では build できない examples/(require で他のファイルを読むもの)は対象にしない。
      code.zero? ? File.binread(out) : nil
    end
  end

  # 受け入れ条件3: 検証は実行の前。`verify` は実行しない(trap する・止まらないプログラムでも、検証だけして戻る)。
  # exec は C0 の Verifier を通す(読込みで必ず。ADR 0015)ので、不正なら何も実行しない。
  def test_verify_does_not_run_the_program
    loop = self.class.in_scope.find { |c, _| c.name == "ok_infinite_loop_is_not_invalid" }.last
    out, err, status = self.class.verify_c1(loop)
    assert_equal ["", 0], [err, status]
    assert_match(/\Aok: verified 3 instructions, 1 functions\n\z/, out)
    trap_lbc = S.build_with([*H::Runners.ruby_cmd], S.write_input("verify_trap", "def main: Int\n  1 / 0\nend\n"))[0]
    input = self.class.input("verify_trap", trap_lbc)
    out, err, status = self.class.verify_c1(input)
    assert_match(/\Aok: verified \d+ instructions, 1 functions\n\z/, out)
    assert_equal ["", 0], [err, status]
  end

  # 引数の処理(C0 の with_lbc): ちょうど1つの .lbc。読込めないとき・ディレクトリ・余分な引数が C0 と一致する。
  def test_arguments_match_c0
    ok = self.class.in_scope.first.last.path
    cases = [[], [ok, ok], ["/nonexistent/dir/missing.lbc"], [self.class.dir], [ok, "--json"]]
    results = H.parallel_map(cases.map { |args| [args] }) do |args|
      [args, run_luma("verify", *args), run_luma("exec", self.class.lbc, "--", "verify", *args)]
    end
    results.each { |args, c0, c1| assert_equal c0, c1, "verify #{args.inspect}" }
    assert_equal 2, run_luma("exec", self.class.lbc, "--", "verify").last
  end

  # C1 の build は、.lbc を書き出す前に同じ検証をする(ADR 0096 決定3)。コード生成にわざと誤りを入れたコピーでは、
  # `LUMA-V0xx` で拒否し、出力のファイルを作らない。
  def test_c1_build_verifies_before_writing_the_lbc
    Dir.mktmpdir("luma-sh3-vbuild") do |dir|
      halt = "      emit(st, \"HALT\", OperNone, Luma::AstAccess.program_span(program))\n"
      mutation = H::Mutation.new(name: "emit-halt-dropped", file: "codegen.lm",
                                 from: "#{halt}      BcProgram.new(", to: "      BcProgram.new(")
      mutation.apply(S::COMPILER, dir)
      lbc = S.build_c1(dir)
      src = S.write_input("verify_before_write", "1 + 2\n")
      lbc_out = S.build_with([*H::Runners.ruby_cmd, "exec", lbc, "--"], src)
      assert_equal "", lbc_out[0]
      assert_match(/error\[LUMA-V005\]: bytecode does not end with HALT/, lbc_out[1])
      assert_equal 2, lbc_out[2]
    end
  end

  # 命令の表: C1 の verify_ops.lm が持つ opcode の名前(範囲内と、範囲外だが C0 が知っているもの)が、C0 の Verifier::Structure::SHAPES と同じ。
  def test_opcode_names_in_c1_match_c0_shapes
    text = File.read(File.join(S::COMPILER, "verify_ops.lm"), encoding: Encoding::UTF_8)
    region = text[/# BEGIN OPCODES\n(.*?)# END OPCODES/m, 1]
    refute_nil region
    names = region.scan(/"([A-Z_]+)"/).flatten
    assert_equal names.uniq, names
    assert_equal Luma::Bytecode::Verifier::Structure::SHAPES.keys.map(&:to_s).sort, names.sort
  end

  # 受け入れ条件3: Ruby Marshal 等を使わない(CLAUDE.md 第6節)。
  def test_c1_verifier_sources_do_not_use_marshal_or_ruby_serialization
    Dir.glob(File.join(S::COMPILER, "verify*.lm")).push(File.join(S::COMPILER, "lbc_read.lm")).each do |path|
      refute_match(/Marshal|YAML|Psych|eval/, File.read(path), path)
    end
  end

  # C1 の verify の実行が Ruby 製の Lexer・Parser・Resolver・TypeChecker・Compiler・Loader・AST・HIR・MIR を読み込まない。
  # (C1 自身の .lbc を exec が読み込むときの Ruby 製 Verifier は実行基盤なので読み込まれる。ADR 0088 決定6。判定は C1 の verify が出す。)
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    out_list, *argv = ARGV
    stdout = StringIO.new
    code = Luma::CLI.new(argv, stdout: stdout, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out_list, $LOADED_FEATURES.join("\n"))
    File.write("#{out_list}.out", "#{code}\n#{stdout.string}")
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  def test_c1_verify_does_not_load_ruby_compiler_parts # rubocop:disable Metrics/AbcSize -- 別プロセスの検査
    input = self.class.in_scope.first.last
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      lib = File.join(S::ROOT, "lib")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT, list,
                                       "exec", self.class.lbc, "--", "verify", input.path)
      assert_predicate status, :success?, err
      files = File.read(list).split("\n").select { |f| f.start_with?("#{lib}/") }.map { |f| f.delete_prefix("#{lib}/") }
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      # 実際に C1 の verify が動いた(未知のコマンドの usage ではない)。
      assert_match(/\A0\nok: verified \d+ instructions, \d+ functions\n\z/, File.read("#{list}.out"))
    end
  end
end

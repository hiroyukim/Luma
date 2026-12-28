# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"
require "diff_sh3_verify_inputs"
require "diff_sh3_verify_full_inputs"
require "stringio"

# Issue #81(SH3: Verifier の Luma 移植)の完全な検証(ADR 0108): C1 の `verify` が、C0 の Verifier の命令66個すべて、空でない構造体表・
# 配列型表・Map型表・列挙型表・ブロック型表、文字列の定数、String/Bytes/Array/Map/Fn の型を、C0 と同じ code・位置・メッセージ・順序・終了コードで検証する。
# 根拠: self_hosting.md 7節 SH3・8節(差分テスト)、ADR 0004・0011・0013・0017・0018・0020・0021・0054・0057・0059・0061・0062・0073・0096・0108。
class SH3VerifyFullDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  H = DiffHarness
  S = SH3Helpers
  F = DiffSh3VerifyFullInputs
  V = DiffSh3VerifyInputs
  MODE = ["verify"].freeze
  OK_LINE = /\Aok: verified (\d+) instructions, (\d+) functions\n\z/

  class << self
    def lbc = @lbc ||= S.build_c1

    # C0 の `verify` を同じプロセスで動かす(`Luma::CLI` の本物の経路。出力・終了コードは別プロセスと同じ)。入力が500件を超えるので、起動の費用を省く
    # (別プロセスの C0 との一致は、見本で test_in_process_c0_matches_the_c0_process が確かめる)。
    def c0_in_process
      lambda do |mode, path|
        out = StringIO.new
        err = StringIO.new
        code = Luma::CLI.new([mode.first, path, *mode.drop(1)], stdout: out, stderr: err, stdin: StringIO.new).run
        [out.string, err.string, code]
      end
    end

    def c0 = @c0 ||= H::Runners.memoize(c0_in_process)

    def c1 = @c1 ||= H::Runners.memoize(H::Runners.c1(lbc))

    def dir
      @dir ||= Dir.mktmpdir("luma-sh3-vfull").tap do |d|
        at_exit { FileUtils.remove_entry(d) if File.directory?(d) }
      end
    end

    def input(name, text)
      path = File.join(dir, "#{name}.lbc")
      File.binwrite(path, text)
      H::Input.new(name: name, path: path, kind: :sh3_verify_full, scope: :in)
    end

    def corpus = @corpus ||= F.corpus.map { |c| [c, input(c.name, c.text)] }

    def report(group, inputs) = (@reports ||= {})[group] ||= H.compare(inputs, c0: c0, c1: c1, modes: [MODE])

    def verify_c1(input) = c1.call(MODE, input.path)

    attr_accessor :c0_built
  end

  # 受け入れ条件1: 手書きの不正 .lbc(C0 の Verifier のテストの入力に倣う)と、合格する .lbc の全件で、C1 の結果(stdout・stderr の code・位置・
  # メッセージ・終了コード)が C0 と一致する。期待する code は手で固定(C0 の出力をなぞるだけにしない)。
  def test_full_corpus_results_match_c0_with_the_expected_codes # rubocop:disable Metrics/AbcSize -- 照合と期待の code の検査
    inputs = self.class.corpus.map(&:last)
    report = self.class.report(:full, inputs)
    assert_equal inputs.size, report.results.size
    assert_equal inputs.size, report.count(:match), report.to_s
    self.class.corpus.each do |c, input|
      out, err, status = self.class.verify_c1(input)
      if c.code
        assert_equal ["", 2], [out, status], c.name
        assert_equal 1, err.lines.size, "#{c.name}: 診断は1行だけ"
        assert_includes err, "error[#{c.code}]", c.name
      else
        assert_match(OK_LINE, out, c.name)
        assert_equal ["", 0], [err, status], c.name
      end
    end
  end

  # C0 を同じプロセスで動かした結果が、別プロセスの `bin/luma verify` と同じ(見本: 10件に1件。診断・合格・読込みの失敗を含む)。
  def test_in_process_c0_matches_the_c0_process
    sample = self.class.corpus.each_slice(10).map(&:first).map(&:last)
    assert_operator sample.size, :>=, 45
    separate = H::Runners.c0
    report = H.compare(sample, c0: separate, c1: self.class.c0, modes: [MODE])
    assert_equal sample.size, report.count(:match), report.to_s
  end

  # 受け入れ条件1: 範囲外の表示(「未対応」)はもう無い。すべての入力が C0 と同じ診断か合格になる。
  def test_c1_verify_reports_no_unsupported_for_any_input
    results = H.parallel_map(self.class.corpus) { |c, input| [c.name, self.class.verify_c1(input)[1]] }
    results.each { |name, err| refute_match(/未対応/, err, name) }
  end

  # 受け入れ条件1: 入力の網羅。C0 の命令66個のすべて(第1段と合わせて)と、C0 の検証の code(V001〜V018。V006 は .lbc では起きない)を覆う。
  def test_corpus_covers_every_opcode_and_verifier_code
    ops = (F.corpus + V.corpus).flat_map do |c|
      prog, = Luma::Bytecode::Serializer.decode(c.text)
      prog.instructions.map(&:opcode)
    rescue Luma::CompileError
      []
    end.uniq
    assert_empty Luma::Bytecode::Verifier::Structure::SHAPES.keys - ops
    codes = (F.corpus + V.corpus).filter_map(&:code).uniq
    %w[LUMA-V001 LUMA-V002 LUMA-V003 LUMA-V004 LUMA-V005 LUMA-V007 LUMA-V008 LUMA-V009 LUMA-V010 LUMA-V011 LUMA-V012
       LUMA-V013 LUMA-V014 LUMA-V015 LUMA-V016 LUMA-V017 LUMA-V018 LUMA-B002 LUMA-B003 LUMA-B004].each do |code|
      assert_includes codes, code
    end
    # V006(spans の長さ)は、読込みが spans を命令から作るので .lbc では起きない(C0 の Decoder と同じ)。
    assert_operator F.corpus.size, :>=, 450
  end

  # 受け入れ条件1: 診断の位置は、新しい命令でも、埋め込みソースの `path:行:列`(列は Unicode スカラー値単位、Span は UTF-8 のバイト位置)。
  def test_string_operation_diagnostics_carry_the_embedded_source_position
    input = self.class.corpus.find { |c, _| c.name == "src_v012_string_plus_int_position" }.last
    assert_equal "p.lm:1:10: error[LUMA-V012]: left operand of ADD must be Int, got String\n",
                 self.class.verify_c1(input)[1]
    assert_equal self.class.c0.call(MODE, input.path), self.class.verify_c1(input)
  end

  # 受け入れ条件2: C0 が出す正しい .lbc を全件、C1 の Verifier が受理する(examples/ の C0 が単独で build できるものを全件含む)。
  # 合格の1行(命令数・関数数)まで C0 の読込みと同じ。
  def test_every_lbc_built_by_c0_is_accepted_by_c1
    inputs = c0_built_inputs
    assert_operator inputs.count { |i, _| i.name.start_with?("file_examples") }, :>=, 29, "examples/ の C0 が build できる件数"
    assert_operator inputs.size, :>=, 200
    # C0 の期待(合格の1行)を表にして、差分テストの道具(並列・常駐 C1)で全件を比べる。
    expected = inputs.to_h { |input, line| [input.path, [line, "", 0]] }
    report = H.compare(inputs.map(&:first), c0: lambda { |_mode, path|
      expected.fetch(path)
    }, c1: self.class.c1, modes: [MODE])
    assert_equal inputs.size, report.count(:match), report.to_s
  end

  def c0_built_inputs = self.class.c0_built ||= build_c0_inputs

  def build_c0_inputs
    texts = []
    [DiffSh3Inputs::VALID, DiffSh3CollectionInputs::VALID, DiffSh3StructEnumInputs::VALID, DiffSh3StructEnumInputs::VALID_TRAPS,
     DiffSh3DeferInputs::VALID, DiffSh3DeferInputs::VALID_TRAPS, DiffSh3GenericsInputs::VALID, DiffSh3HostInputs::VALID]
      .each_with_index { |table, k| table.each { |name, text| texts << ["valid#{k}_#{name}", text] } }
    built = texts.filter_map do |name, text|
      lbc = c0_build(name, text)
      lbc && [self.class.input(name, lbc), c0_accepts(lbc)]
    end
    # examples/ は実際のパスから build する(`require` が相対パスで他のファイルを読むため)。main の無いファイル・単独では build できないファイルは対象にしない。
    Dir.glob("examples/**/*.lm", base: S::ROOT).sort.each do |f|
      lbc = c0_build_file(File.join(S::ROOT, f))
      built << [self.class.input("file_#{f.tr('/.', '__')}", lbc), c0_accepts(lbc)] if lbc
    end
    built
  end

  def c0_build(name, text)
    Dir.mktmpdir do |dir|
      src = File.join(dir, "#{name}.lm")
      File.write(src, text)
      c0_build_file(src)
    end
  end

  def c0_build_file(src)
    Dir.mktmpdir do |dir|
      out = File.join(dir, "out.lbc")
      code = Luma::CLI.new(["build", src, "-o", out], stdout: StringIO.new, stderr: StringIO.new,
                                                      stdin: StringIO.new).run
      code.zero? ? File.binread(out) : nil
    end
  end

  # C0 の読込みと検証(Serializer.decode と Verifier)。受理されなければテストの前提が崩れるので失敗にする。合格の1行を返す。
  def c0_accepts(lbc)
    program, = Luma::Bytecode::Serializer.decode(lbc)
    Luma::Bytecode::Verifier.new.verify(program)
    "ok: verified #{program.instructions.length} instructions, #{program.functions.length} functions\n"
  end

  # 受け入れ条件3: 検証は実行の前。文字列・配列・defer・ブロックの命令を含み、実行すると trap する・無限に回る .lbc でも、`verify` は実行せず検証だけして戻る。
  def test_verify_does_not_run_programs_with_the_new_instructions
    input = self.class.input("vfull_infinite_loop", F.dump(F.program([[:JUMP, 2]], bare: true)))
    assert_match(OK_LINE, self.class.verify_c1(input)[0])
    trapping = "def main: Int\n  xs = [1]\n  xs[5]\nend\n"
    lbc = c0_build("vfull_trap", trapping)
    out, err, status = self.class.verify_c1(self.class.input("vfull_trap", lbc))
    assert_match(OK_LINE, out)
    assert_equal ["", 0], [err, status]
  end

  # 受け入れ条件(build の検証): C1 の `build` は、全部の命令・表で、書き出す前に検証する。コード生成にわざと誤りを入れたコピーは、
  # `LUMA-V0xx` で拒否し、出力のファイルを作らない(ADR 0100 決定5「範囲外は検証せずに書き出す」は、この単位で無くなった。ADR 0108)。
  BUILD_MUTATIONS = [
    { name: "concat-count-too-large", file: "codegen.lm", from: "emit(st, \"CONCAT\", OperInt(t.kids.len()), s)",
      to: "emit(st, \"CONCAT\", OperInt(t.kids.len() + 1), s)",
      source: "def main: Int\n  bytesize(\"a\#{1}b\")\nend\n", code: "LUMA-V003" },
    { name: "struct-index-off-by-one", file: "codegen.lm",
      from: "OperInt(Luma::Decls.struct_index(st.decls, name)), s)",
      to: "OperInt(Luma::Decls.struct_index(st.decls, name) + 1), s)",
      source: "struct P\n  x: Int\nend\ndef main: Int\n  P.new(x: 1).x\nend\n", code: "LUMA-V002" },
    { name: "array-push-emitted-as-set", file: "codegen.lm",
      from: "emit(st, \"ARRAY_PUSH\", OperNone, s)", to: "emit(st, \"ARRAY_SET\", OperNone, s)",
      source: "def main: Int\n  xs = [1]\n  xs.push(2)\n  xs.len()\nend\n", code: "LUMA-V012" }
  ].freeze

  BUILD_MUTATIONS.each do |m|
    define_method("test_c1_build_rejects_a_codegen_mutation_#{m[:name].tr('-', '_')}") do
      Dir.mktmpdir("luma-sh3-vfull-build") do |dir|
        H::Mutation.new(**m.slice(:name, :file, :from, :to)).apply(S::COMPILER, dir)
        src = S.write_input("vfull_build_#{m[:name]}", m[:source])
        out = S.build_with(H::C1Pool.shared(S.build_c1(dir)), src)
        assert_equal "", out[0]
        assert_includes out[1], "error[#{m[:code]}]", m[:name]
        assert_equal 2, out[2]
      end
    end
  end

  # C1 の build は検証で「未対応」にして書き出す経路を持たない(静的な検査)。範囲外の入力を検証せずに通す抜け道を残さない。
  def test_c1_has_no_unsupported_path_in_the_verifier_or_build
    %w[verify.lm vprog.lm lbc_read.lm build.lm cli.lm].each do |file|
      text = File.read(File.join(S::COMPILER, file), encoding: Encoding::UTF_8)
      refute_match(/VerifyUnsupported|unsupported_reason|unsupported_tables|unsupported\("verify"/, text, file)
    end
    refute_includes File.read(File.join(S::COMPILER, "verify_ops.lm"), encoding: Encoding::UTF_8), "out_of_range"
  end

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

  # 受け入れ条件3: C1 の `verify` が文字列・構造体・配列・defer・ブロックの .lbc を検証するときも、Ruby 製の Lexer・Parser・Resolver・TypeChecker・
  # Compiler・Loader・AST・HIR・MIR を読み込まない(C1 自身の .lbc を exec が読むときの Ruby 製 Verifier は実行基盤。ADR 0088 決定6)。
  def test_c1_verify_of_the_new_instructions_does_not_load_ruby_compiler_parts # rubocop:disable Metrics/AbcSize -- 別プロセスの検査
    input = self.class.corpus.find { |c, _| c.name == "ok_block_nested" }.last
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      lib = File.join(S::ROOT, "lib")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT, list,
                                       "exec", self.class.lbc, "--", "verify", input.path)
      assert_predicate status, :success?, err
      files = File.read(list).split("\n").select { |f| f.start_with?("#{lib}/") }.map { |f| f.delete_prefix("#{lib}/") }
      assert_empty files.grep(COMPILER_PARTS)
      assert_match(/\A0\nok: verified \d+ instructions, \d+ functions\n\z/, File.read("#{list}.out"))
    end
  end
end

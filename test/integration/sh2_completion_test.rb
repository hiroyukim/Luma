# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"
require "open3"
require "rbconfig"

# Issue #67(SH2 完了判定): Parser 後半までの全体として、SH2 の受け入れ条件を一つずつ検査する。
# 根拠: docs/spec/self_hosting.md 7節 SH2(`examples/` とテストの入力全件で、ast --json・診断・終了コードが一致)・8節、Issue #67、ADR 0084・0085・0086。
# 個々の構文の一致は sh2_parser_corpus_test(examples・境界入力・構文エラー入力)が、変異は sh2_parser_mutation_test が検査する。
# ここでは、(1) Luma 自身のソース(stdlib・bench・test の .lm。完全版は compiler/ も)を C0 と比べる、(2) 既知の差(型パラメータ境界)を
# 固定する、(3) status.md・教材が完了の範囲を正しく述べる、(4) --disable-gems と Ruby 製 Parser 非読込みを、後半の構文でも検査する。
class SH2CompletionTest < Minitest::Test
  include LumaTestHelper
  include SH2LexerHelpers

  ROOT = LumaTestHelper::ROOT

  parallelize_me! # 別プロセスの待ちが主なので、テスト同士も重ねる(子プロセスの同時数は DiffHarness::PROCESS_SLOTS が止める)

  def self.corpus = H::Memo.fetch([:sh2_completion_corpus]) { H::SelfSources.sh2_complete(root: ROOT) }

  def self.report
    H::Memo.fetch([:sh2_completion_report, self]) do
      H.compare(corpus, c0: H::Runners.shared_c0, c1: H::Runners.c1(lbc), modes: H::AST_MODES)
    end
  end

  # 受け入れ条件1(7節 SH2): Luma 自身のソース(stdlib・bench・test の .lm)が、ast・ast --json で C0 とバイト一致する。
  def test_lumas_own_small_sources_match_c0
    report = self.class.report
    assert_equal self.class.corpus.size * H::AST_MODES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    assert_predicate report, :ok?, report.to_s
  end

  # 受け入れ条件1: コーパスは、examples・test・stdlib・bench の .lm を1件も落とさない(新しい .lm を足した入れ忘れを検出する)。
  def test_corpus_lists_every_lm_file_outside_compiler
    names = self.class.corpus.map(&:name)
    %w[stdlib bench test].each do |dir|
      Dir.glob("#{dir}/**/*.lm", base: ROOT).each { |f| assert_includes names, f }
    end
    parser_names = H::Corpus.parser(root: ROOT).map(&:name)
    Dir.glob("examples/**/*.lm", base: ROOT).each { |f| assert_includes parser_names, f }
    assert_operator names.grep(%r{\Astdlib/}).size, :>=, 7
  end

  # 受け入れ条件1: 完全版は compiler/ の C1 自身のソース(自己の構文解析)も含む。通常テストの時間のため、別タスク(rake diff:full)だけ。
  def test_full_corpus_adds_the_compiler_sources
    full = H::Corpus.full(root: ROOT).map(&:name)
    Dir.glob("compiler/*.lm", base: ROOT).each { |f| assert_includes full, f }
    refute_includes self.class.corpus.map(&:name), "compiler/parser.lm"
  end

  # 受け入れ条件1: 構文エラー入力の診断(code・位置)と終了コードが一致し、成功の入力は 0、診断は stderr だけ。
  def test_syntax_error_exit_code_and_stream_agree
    text = "struct P\n  x: Int\nend\ndef f: Int\n  case 1\n  in\nend\n"
    out0, err0, code0 = h_run(c0_runner, text)
    out1, err1, code1 = h_run(c1_runner, text)
    assert_equal [out0, err0, code0], [out1, err1, code1]
    assert_equal 2, code1 # 診断(構文エラー)の終了コード
    assert_empty out1
    assert_match(/LUMA-P\d{3}/, err1)
  end

  # 受け入れ条件2(既知の差、ADR 0085・0086): 型パラメータ境界 [T: Iface] は C0 が受理し、C1 は P002 で拒否する。
  # 境界は #36・#37 の未決の構文で、C1 の Parser への移植は別作業。差が残ることをここで固定する(黙って一致扱いにしない)。
  # C1 に境界を移植したら、この検査は落ちるので、status.md と ADR 0086 を更新して一致の検査へ置き換える。
  def test_known_gap_bounded_type_params_c0_accepts_c1_rejects
    text = "def f[T: Shape](x: T): Int\n  1\nend\n"
    _o0, _e0, code0 = h_run(c0_runner, text)
    _o1, err1, code1 = h_run(c1_runner, text)
    assert_equal 0, code0
    assert_equal 2, code1
    assert_includes err1, "LUMA-P002"
    assert_includes File.read(File.join(ROOT, "docs/selfhost/status.md"), encoding: Encoding::UTF_8), "[T: Iface]"
  end

  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    lbc, out, *args = ARGV
    code = Luma::CLI.new(["exec", lbc, "--", *args], stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out, $LOADED_FEATURES.join("\n"))
    exit code
  RUBY

  PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                    ast_printer|hir|mir|interfaces|json_writer)(\.rb|/)}x

  # 受け入れ条件6: --disable-gems で、後半の構文(struct・enum・case・do・require 等を含む examples)を C1 で ast しても、
  # Ruby 製の Lexer・Parser・AST 等を1つも読み込まない。出力は C0 と一致する。
  def test_back_half_ast_under_disable_gems_loads_no_ruby_parser
    lib = File.join(ROOT, "lib")
    %w[examples/enums.lm examples/structs.lm examples/blocks.lm examples/modules.lm].each do |rel|
      path = File.join(ROOT, rel)
      Dir.mktmpdir do |dir|
        list = File.join(dir, "features.txt")
        out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT,
                                          self.class.lbc, list, "ast", path, "--json", chdir: ROOT)
        assert_equal 0, status.exitstatus, "#{rel}: #{err}"
        files = File.read(list).split("\n").grep(%r{\A#{lib}/}).map { |f| f.delete_prefix("#{lib}/") }
        assert_empty files.grep(PARTS), rel
        assert_includes files, "luma/vm.rb"
        assert_empty out # FEATURE_SCRIPT は stdout を捨てる(一致は corpus 側)。非0・読込み失敗だけを見る
      end
    end
  end

  private

  def h_run(runner, text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "in.lm")
      File.binwrite(path, text)
      out, err, code = runner.call(["ast"], path)
      [out, err.gsub(path, "in.lm"), code]
    end
  end
end

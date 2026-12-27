# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh2_lexer_helpers"
require "json"

# Issue #65(SH2): C1 の `tokens`・`tokens --json` が、examples 全件・字句エラー入力・生成入力・境界入力で C0 とバイト一致する。
# Parser(Issue #66)が入ったので、同じ入力の `ast`・`ast --json` も比べる(MODES の4形態。範囲外の構文は「範囲外」として数える)。
# 根拠: docs/spec/self_hosting.md 7節 SH2、Issue #65 の受け入れ条件・必要なテスト。診断の期待値は DiffLexerInputs::EXPECTED(手で決めた値)。
class SH2LexerCorpusTest < Minitest::Test
  include LumaTestHelper
  include SH2LexerHelpers

  parallelize_me! # 別プロセスの待ちが主なので、テスト同士も重ねる(子プロセスの同時数は DiffHarness::PROCESS_SLOTS が止める)

  # --- 受け入れ条件: C0 とバイト一致(examples 全件、字句エラー入力、生成入力、境界入力。stdout・stderr・終了コード) ---

  def test_lexer_corpus_matches_c0_byte_for_byte
    corpus = H::Corpus.lexer(root: ROOT)
    report = H.compare(corpus, c0: c0_runner, c1: c1_runner, modes: H::MODES)
    assert_equal corpus.size * H::MODES.size, report.results.size
    assert_predicate report, :ok?, report.to_s
    assert_equal 0, report.count(:unsupported)
    assert_equal 0, report.count(:mismatch)
  end

  # 検査の対象が空でない(0件の一致を成功にしない): examples 全件が入っている。
  def test_corpus_covers_all_examples_and_edges
    names = H::Corpus.lexer(root: ROOT).map(&:name)
    Dir.glob("examples/**/*.lm", base: ROOT).each { |e| assert_includes names, e }
    D::SOURCES.each_key { |k| assert_includes names, "lexer/#{k}.lm" }
  end

  # ADR 0075(空の配列・オブジェクトの書式は未決): tokens --json の出力に空の配列・オブジェクトは現れない。
  # 現れないので、Luma::Json.pretty の空コンテナの書式(ADR 0078で固定済み)に依存しない。この前提が崩れたら、このテストが落ちる。
  def test_tokens_json_never_contains_empty_collections
    inputs = H::Corpus.lexer(root: ROOT)
    inputs.each do |input|
      out, = c0_runner.call(["tokens", "--json"], input.path)
      next if out.empty?

      assert_nil find_empty(JSON.parse(out)), input.name
    end
  end

  def find_empty(value)
    case value
    when Array then value.empty? ? value : value.filter_map { |v| find_empty(v) }.first
    when Hash then value.empty? ? value : value.values.filter_map { |v| find_empty(v) }.first
    end
  end

  # --- 受け入れ条件: トークン型(列挙型)と Token(構造体)をLumaで定義、状態はフィールド書込みを使わない ---

  def test_token_type_enum_and_token_struct_are_defined_in_luma
    text = File.read(File.join(COMPILER, "token.lm"))
    assert_match(/^enum TokenType$/, text)
    assert_match(/^struct Token$/, text)
    assert_match(/^\s+span: Span$/, text)
    names = %w[TkEof TkNewline TkStringText TkInterpBegin TkColonColon TkTrueLiteral]
    names.each { |v| assert_match(/^\s+#{v}$/, text) }
  end

  # #33(構造体のフィールド書込み)は未決。Lexer は使わない(`x.f = v` の形が無い)。
  def test_lexer_sources_do_not_write_struct_fields
    %w[token.lm lexer.lm inspect.lm token_print.lm].each do |f|
      path = File.join(COMPILER, f)
      assert_path_exists path

      File.readlines(path).each_with_index do |line, i|
        refute_match(/\b[a-z_]\w*\.[a-z_]\w*\s*=[^=]/, line.sub(/#.*/, ""), "#{f}:#{i + 1}")
      end
    end
  end

  # --- Parser(Issue #66)が入った: 入力 `x = 1` の `ast` は、C0 と同じ構文エラー(LUMA-P003)。tokens は変わらない ---

  def test_ast_reports_the_same_syntax_error_as_c0
    out, err, code = c1_on("x = 1\n", "ast")
    assert_equal ["", 2], [out, code]
    assert_match(/\Ain\.lm:1:3: error\[LUMA-P003\]: unexpected assign "=" after expression\n\z/, err)
  end

  # --- 必要なテスト: Ruby製Lexerを読み込まない(C1の exec 中) ---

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

  def test_c1_tokens_does_not_load_the_ruby_lexer
    lib = File.join(ROOT, "lib")
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      src = File.join(dir, "in.lm")
      File.write(src, "x = 1\n")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT,
                                       self.class.lbc, list, "tokens", src)
      assert_equal 0, status.exitstatus, err
      files = File.read(list).split("\n").select { |f| f.start_with?("#{lib}/") }.map { |f| f.delete_prefix("#{lib}/") }
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
    end
  end

  # --- 必要なテスト: --disable-gems のCLI(上のすべての実行器が --disable-gems。ここでは gem が読まれていないことの対照) ---

  def test_cli_runs_without_gems
    out, err, code = c1_on("a\n")
    expected = "IDENTIFIER 1:1 [0,1) \"a\"\nNEWLINE   1:2 [1,2) \"\\n\"\nEOF       2:1 [2,2) \"\"\n"
    assert_equal [expected, "", 0], [out, err, code]
    assert_includes H::Runners.ruby_cmd, "--disable-gems"
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"
require "fileutils"

# Issue #64(SH2): C0/C1 差分テスト基盤そのもののテスト。偽のコマンド出力で、一致・不一致・C1未対応・読込み失敗を検査する。
# 根拠: Issue #64 の受け入れ条件、docs/spec/self_hosting.md 7節(SH2)・8節(差分テスト・変異テスト)、CLAUDE.md 4節。
class DiffHarnessTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  OK = ["tokens-out\n", "", 0].freeze

  def inputs(*names) = names.map { |n| H::Input.new(name: n, path: "/fake/#{n}", kind: :example) }

  # 引数と入力のパスから決まる偽の出力。C0とC1に同じ関数を渡せば一致する。
  def same = ->(args, path) { ["#{args.join(' ')}|#{path}\n", "", 0] }

  def unsupported_c1
    ->(args, _path) { ["", "luma: #{args.first} は C1 では未対応です(Lexer・Parser は SH2 の後続Issueで実装する)\n", 2] }
  end

  # --- 比較(受け入れ条件2) ---

  # 8節: tokens・tokens --json・ast・ast --json の4形態を、入力ごとに比べる。
  def test_compares_four_modes_per_input
    report = H.compare(inputs("a.lm", "b.lm"), c0: same, c1: same)
    assert_equal 8, report.results.size
    assert_equal [["tokens"], ["tokens", "--json"], ["ast"], ["ast", "--json"]], H::MODES
    assert_equal 8, report.count(:match)
    assert report.ok?
  end

  # 受け入れ条件2: stdout・stderr・終了コードのどれが違っても不一致。差は入力名・形態つきで報告する。
  def test_mismatch_in_each_channel_is_reported_with_input_name # rubocop:disable Metrics/AbcSize
    base = same
    {
      stdout: ->(a, p) { base.call(a, p).then { |o, e, c| ["#{o}x", e, c] } },
      stderr: ->(a, p) { base.call(a, p).then { |o, e, c| [o, "#{e}x", c] } },
      exit_code: ->(a, p) { base.call(a, p).then { |o, e, _| [o, e, 1] } }
    }.each do |field, c1|
      report = H.compare(inputs("only.lm"), c0: base, c1: c1, modes: [["tokens"]])
      assert_equal 1, report.count(:mismatch), field
      refute report.ok?, field
      result = report.results.first
      assert_equal [field], result.fields
      assert_includes report.to_s, "only.lm"
      assert_includes report.to_s, "tokens"
      assert_includes report.to_s, field.to_s
    end
  end

  def test_one_mismatch_among_matches_fails_whole_report
    c1 = ->(args, path) { path.end_with?("bad.lm") ? ["", "", 9] : same.call(args, path) }
    report = H.compare(inputs("good.lm", "bad.lm"), c0: same, c1: c1, modes: [["ast"]])
    assert_equal 1, report.count(:match)
    assert_equal 1, report.count(:mismatch)
    refute report.ok?
    bad = report.results.select { |r| r.status == :mismatch }
    assert_equal(["bad.lm"], bad.map { |r| r.input.name })
  end

  # --- C1未対応(受け入れ条件3) ---

  def test_unsupported_c1_is_counted_and_never_passes
    report = H.compare(inputs("a.lm"), c0: same, c1: unsupported_c1)
    assert_equal 4, report.count(:unsupported)
    assert_equal 0, report.count(:match)
    refute report.ok?
    assert_includes report.to_s, "未対応"
  end

  # 一部のサブコマンドだけ未対応でも、全体は合格にならない。
  def test_partially_supported_c1_does_not_pass
    c1 = ->(args, path) { args == ["ast", "--json"] ? unsupported_c1.call(args, path) : same.call(args, path) }
    report = H.compare(inputs("a.lm"), c0: same, c1: c1)
    assert_equal 3, report.count(:match)
    assert_equal 1, report.count(:unsupported)
    refute report.ok?
  end

  # C0自身の診断に「未対応」の語があっても、C1未対応とは数えない(C1だけが言ったときの印)。
  def test_unsupported_requires_c1_only
    both = ->(_a, _p) { ["", "error: 未対応の構文\n", 2] }
    report = H.compare(inputs("a.lm"), c0: both, c1: both, modes: [["tokens"]])
    assert_equal 1, report.count(:match)
  end

  # 0件比較を成功にしない(CLAUDE.md 4節)。
  def test_zero_comparisons_is_not_ok
    refute H.compare([], c0: same, c1: same).ok?
    refute H.compare(inputs("a.lm"), c0: same, c1: same, modes: []).ok?
  end

  # --- 範囲外(Issue #66、ADR 0083): Parser 前半の範囲外の入力は、C1 が未対応と明示して非0なら「範囲外」。合格を妨げない ---

  def scoped(name, scope) = H::Input.new(name: name, path: "/fake/#{name}", kind: :example, scope: scope)

  # a.lm だけを未対応にする C1。
  def refuses_a = ->(args, path) { path.end_with?("a.lm") ? unsupported_c1.call(args, path) : same.call(args, path) }

  def test_out_of_scope_input_with_explicit_refusal_is_counted_and_passes
    report = H.compare([scoped("a.lm", :out)], c0: same, c1: unsupported_c1, modes: [["ast"]])
    assert_equal [1, 0], [report.count(:out_of_scope), report.count(:unsupported)]
    # 一致が1件も無いと合格にしない(何も移植していないのに緑にしない)。
    refute report.ok?
    both = H.compare([scoped("a.lm", :out), scoped("b.lm", :in)], c0: same, c1: refuses_a, modes: [["ast"]])
    assert_equal [1, 1], [both.count(:out_of_scope), both.count(:match)]
    assert both.ok?, both.to_s
  end

  # 範囲内の入力に未対応が出れば、これまでどおり「未対応」で不合格。
  def test_in_scope_input_refusal_is_still_unsupported
    report = H.compare([scoped("a.lm", :in)], c0: same, c1: unsupported_c1, modes: [["ast"]])
    assert_equal 1, report.count(:unsupported)
    refute report.ok?
  end

  # 範囲外でも、「未対応」と言いながら成功を装う(stdout がある、終了コード0)なら不一致。
  def test_out_of_scope_refusal_that_pretends_success_is_a_mismatch
    fake_ok = ->(_a, _p) { ["Program()\n", "luma: 未対応です\n", 0] }
    report = H.compare([scoped("a.lm", :out)], c0: same, c1: fake_ok, modes: [["ast"]])
    assert_equal 1, report.count(:mismatch)
    refute report.ok?
  end

  # 範囲外の入力でも、C1 が C0 と完全に一致するなら「一致」(範囲外は許容であって、強制ではない)。
  def test_out_of_scope_input_that_matches_is_a_match
    report = H.compare([scoped("a.lm", :out)], c0: same, c1: same, modes: [["ast"]])
    assert_equal 1, report.count(:match)
  end

  # scope_of: 範囲外の構文は、Parser 後半(ADR 0084)で無くなった。かつて範囲外だった構文も、今は範囲内(:in)。
  def test_scope_of_treats_every_former_out_of_scope_construct_as_in_scope
    assert_equal :in, H::Corpus.scope_of("# struct enum\nx = \"case do ::\"\n")
    assert_equal :in, H::Corpus.scope_of("def f: Int\n  1\nend\n")
    %w[struct enum module require interface impl case defer do].each do |kw|
      assert_equal :in, H::Corpus.scope_of("#{kw} x\n"), kw
    end
    assert_equal :in, H::Corpus.scope_of("A::b(1)\n")
    assert_equal :in, H::Corpus.scope_of("p = P.new(x: 1)\n")
  end

  # 仕組みは残してある: 範囲外のパターンを足せば、字句の単位(文字列・コメントの中を除く)で :out と判定される。
  def test_scope_of_mechanism_still_ignores_strings_and_comments_when_a_pattern_is_registered
    stub = Regexp.new('\bfuture_syntax\b')
    H::Corpus.send(:remove_const, :OUT_OF_SCOPE)
    H::Corpus.const_set(:OUT_OF_SCOPE, stub)
    begin
      assert_equal :out, H::Corpus.scope_of("future_syntax x\n")
      assert_equal :in, H::Corpus.scope_of("# future_syntax\nx = \"future_syntax\"\n")
    ensure
      H::Corpus.send(:remove_const, :OUT_OF_SCOPE)
      H::Corpus.const_set(:OUT_OF_SCOPE, /(?!)/)
    end
  end

  def test_parser_corpus_has_no_unsupported_inputs_and_all_inputs_are_in_scope
    corpus = H::Corpus.parser(root: ROOT)
    assert(corpus.none? { |i| i.kind == :parser_unsupported })
    assert(corpus.all? { |i| i.scope == :in })
    scopes = corpus.select { |i| i.kind == :example }.to_h { |i| [i.name, i.scope] }
    assert_equal %i[in in], scopes.values_at("examples/arithmetic.lm", "examples/enums.lm")
  end

  def test_out_of_scope_is_not_listed_as_a_problem_in_the_report_text
    report = H.compare([scoped("a.lm", :out), scoped("b.lm", :in)], c0: same, c1: refuses_a, modes: [["ast"]])
    assert_includes report.to_s, "範囲外 1"
    refute_includes report.to_s, "[範囲外]"
  end

  # --- 読込み失敗 ---

  # 入力が読めない(C0もC1も `luma: cannot read`)なら、一致していても比較できていないので読込み失敗。
  def test_unreadable_input_is_load_failure_even_if_both_agree
    gone = ->(_a, p) { ["", "luma: cannot read #{p}: No such file or directory\n", 2] }
    report = H.compare(inputs("gone.lm"), c0: gone, c1: gone, modes: [["tokens"]])
    assert_equal 1, report.count(:load_failure)
    assert_equal 0, report.count(:match)
    refute report.ok?
  end

  # C1の .lbc を作れない・実行器が例外を出した場合も、成功にせず読込み失敗として数える。
  def test_runner_exception_is_load_failure
    boom = ->(_a, _p) { raise H::LoadFailure, "c1.lbc がありません" }
    report = H.compare(inputs("a.lm"), c0: same, c1: boom, modes: [["tokens"]])
    assert_equal 1, report.count(:load_failure)
    assert_includes report.to_s, "c1.lbc がありません"
    refute report.ok?
  end

  def test_runner_returning_malformed_result_is_load_failure
    report = H.compare(inputs("a.lm"), c0: same, c1: ->(_a, _p) {}, modes: [["tokens"]])
    assert_equal 1, report.count(:load_failure)
  end

  # --- コーパス(受け入れ条件1) ---

  def test_corpus_order_is_fixed_and_sorted
    a = H::Corpus.full(root: ROOT)
    b = H::Corpus.full(root: ROOT)
    assert_equal(a.map(&:name), b.map(&:name))
    examples = a.select { |i| i.kind == :example }.map(&:name)
    assert_equal examples.sort, examples
    assert_equal a.map(&:name).uniq, a.map(&:name)
  end

  def test_full_corpus_has_all_examples_test_sources_generated_and_errors
    full = H::Corpus.full(root: ROOT)
    expected = Dir.glob("examples/**/*.lm", base: ROOT).sort
    assert_equal expected, full.select { |i| i.kind == :example }.map(&:name)
    assert_equal ["test/fixtures/sh2/probe.lm"], full.select { |i| i.kind == :test_source }.map(&:name)
    assert_operator full.count { |i| i.kind == :generated }, :>=, 10
    assert_operator full.count { |i| i.kind == :error }, :>=, 4
    assert(full.all? { |i| File.file?(i.path) })
  end

  def test_short_corpus_is_a_proper_subset_covering_every_kind
    short = H::Corpus.short(root: ROOT)
    full = H::Corpus.full(root: ROOT)
    assert_operator short.size, :<, full.size
    assert_empty short.map(&:name) - full.map(&:name)
    assert_equal %i[error example generated test_source], short.map(&:kind).uniq.sort
  end

  # 固定seed: 同じseedなら同じ入力、違うseedなら違う入力。
  def test_generated_inputs_are_deterministic_per_seed
    assert_equal H::Corpus.generate(seed: 42, count: 5), H::Corpus.generate(seed: 42, count: 5)
    refute_equal H::Corpus.generate(seed: 42, count: 5), H::Corpus.generate(seed: 43, count: 5)
  end

  # 生成入力は、C0が字句・構文エラーなしで読める(比較に意味がある入力)。
  def test_generated_inputs_are_valid_for_c0
    H::Corpus.generate(seed: 42, count: 5).each do |text|
      Dir.mktmpdir do |dir|
        path = File.join(dir, "g.lm")
        File.write(path, text)
        _o, err, code = run_luma("ast", path)
        assert_equal 0, code, "#{text.inspect}: #{err}"
      end
    end
  end

  # 意図的な字句エラー(L)と構文エラー(P)が、C0で実際にその診断になる(診断codeを比べる入力として有効)。
  def test_error_inputs_produce_lexical_and_syntax_diagnostics_in_c0
    codes = H::Corpus.error_sources.map do |name, text|
      Dir.mktmpdir do |dir|
        path = File.join(dir, "#{name}.lm")
        File.write(path, text)
        _o, err, code = run_luma("ast", path)
        assert_equal 2, code, name
        err[/LUMA-[A-Z]\d+/]
      end
    end
    assert(codes.any? { |c| c.start_with?("LUMA-L") })
    assert(codes.any? { |c| c.start_with?("LUMA-P") })
  end

  # --- 変異テスト(受け入れ条件4) ---

  # 基準で全件一致、変異後に不一致が増えれば「検出」。
  def test_mutation_is_detected_when_mismatches_appear
    good = H.compare(inputs("a.lm"), c0: same, c1: same, modes: [["tokens"]])
    c1_bad = ->(args, path) { same.call(args, path).then { |o, e, c| [o.sub("tokens", "tokenz"), e, c] } }
    bad = H.compare(inputs("a.lm"), c0: same, c1: c1_bad, modes: [["tokens"]])
    assert H::Mutation.detected?(baseline: good, mutated: bad)
  end

  # 変異しても差が出ない(差分テストが見逃す)なら未検出。
  def test_mutation_not_detected_when_nothing_changes
    good = H.compare(inputs("a.lm"), c0: same, c1: same, modes: [["tokens"]])
    refute H::Mutation.detected?(baseline: good, mutated: good)
  end

  # 未対応や読込み失敗で失敗しただけでは、検出とみなさない(不一致が増えたときだけ)。
  def test_mutation_not_detected_by_unsupported_or_load_failure
    base = H.compare(inputs("a.lm"), c0: same, c1: unsupported_c1, modes: [["tokens"]])
    refute H::Mutation.detected?(baseline: base, mutated: base)
    broken = H.compare(inputs("a.lm"), c0: same, c1: ->(_a, _p) { raise H::LoadFailure, "x" }, modes: [["tokens"]])
    refute H::Mutation.detected?(baseline: base, mutated: broken)
  end

  # 基準がすでに合格でない(未対応など)なら、変異の検出は主張できない。
  def test_mutation_requires_ok_baseline
    bad = H.compare(inputs("a.lm"), c0: same, c1: ->(_a, _p) { ["x", "", 0] }, modes: [["tokens"]])
    refute H::Mutation.detected?(baseline: bad, mutated: bad)
  end

  def test_mutation_apply_replaces_text_in_a_copy_only
    Dir.mktmpdir do |src|
      File.write(File.join(src, "lexer.lm"), "a = 1\nb = a + 1\n")
      Dir.mktmpdir do |dest|
        m = H::Mutation.new(name: "plus-to-minus", file: "lexer.lm", from: "a + 1", to: "a - 1")
        m.apply(src, dest)
        assert_equal "a = 1\nb = a - 1\n", File.read(File.join(dest, "lexer.lm"))
        assert_equal "a = 1\nb = a + 1\n", File.read(File.join(src, "lexer.lm"))
      end
    end
  end

  # 変異の対象文字列が消えた(ソースが変わった)なら、黙って無変更にせず失敗する。
  def test_mutation_apply_fails_when_pattern_is_missing_or_file_absent
    Dir.mktmpdir do |src|
      File.write(File.join(src, "lexer.lm"), "a = 1\n")
      Dir.mktmpdir do |dest|
        assert_raises(H::Mutation::Stale) { H::Mutation.new(name: "n", file: "lexer.lm", from: "zzz", to: "y").apply(src, dest) }
        assert_raises(H::Mutation::Stale) { H::Mutation.new(name: "n", file: "none.lm", from: "a", to: "b").apply(src, dest) }
      end
    end
  end

  # --- プロセス実行器 ---

  # 実行器は別プロセスで C0 を呼ぶ(--disable-gems)。読めないパスは C0 が `cannot read` を返す。
  def test_c0_process_runner_runs_cli_in_separate_process
    runner = H::Runners.c0
    out, err, code = runner.call(["tokens"], File.join(ROOT, "examples/arithmetic.lm"))
    assert_equal 0, code, err
    assert_includes out, "INTEGER"
    _o, err2, code2 = runner.call(["tokens"], "/nonexistent/none.lm")
    assert_equal 2, code2
    assert_match(/cannot read/, err2)
  end

  def test_c1_runner_without_lbc_is_load_failure
    runner = H::Runners.c1("/nonexistent/c1.lbc")
    assert_raises(H::LoadFailure) { runner.call(["tokens"], "x.lm") }
  end
end

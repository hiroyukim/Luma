# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"

# Issue #84(開発基盤): 差分テストの所要時間を縮める仕組みそのものの検査。縮めても、結果(一致・不一致の集計、検出される変異)・
# 出力の順序・失敗時の入力名と形態の表示が変わらないこと。偽の実行器だけで、別プロセスは起こさない。
# 根拠: Issue #84 の受け入れ条件と「必要なテスト」、ADR 0090、ADR 0076(差分テスト基盤)、CLAUDE.md 4節(決定的・実行順に依存しない)。
class DiffParallelTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕組みごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness

  def inputs(*names) = names.map { |n| H::Input.new(name: n, path: "/fake/#{n}", kind: :example, scope: :in) }

  def same = ->(args, path) { ["#{args.join(' ')}|#{path}\n", "", 0] }

  # 案1: 並列度は環境変数で上書きできる。既定は機体のコア数(1以上)。不正な値は黙って無視せず拒否する。
  def test_default_jobs_follow_core_count_and_can_be_overridden
    assert_equal Etc.nprocessors, H.default_jobs({})
    assert_equal 3, H.default_jobs({ "LUMA_DIFF_JOBS" => "3" })
    assert_equal 1, H.default_jobs({ "LUMA_DIFF_JOBS" => "1" })
    assert_equal H.default_jobs({}), H::JOBS if ENV["LUMA_DIFF_JOBS"].nil?
  end

  def test_invalid_jobs_value_is_rejected
    ["0", "-2", "abc", "", "1.5"].each do |bad|
      error = assert_raises(ArgumentError, bad) { H.default_jobs({ "LUMA_DIFF_JOBS" => bad }) }
      assert_includes error.message, "LUMA_DIFF_JOBS"
    end
  end

  # 必要なテスト: 並列度を変えても、結果(順序・状態・集計・報告の文字列)が同じ。
  def test_results_do_not_depend_on_parallelism # rubocop:disable Metrics/AbcSize,Metrics/PerceivedComplexity
    names = (1..40).map { |i| "in#{i}.lm" }
    c1 = lambda do |args, path|
      sleep(0.001 * (path.hash % 3)) # 完了順をばらけさせる
      path.end_with?("in7.lm", "in30.lm") ? ["", "", 9] : same.call(args, path)
    end
    reports = [1, 2, 5, 16].map { |jobs| H.compare(inputs(*names), c0: same, c1: c1, jobs: jobs) }
    keys = reports.map { |r| r.results.map { |x| [x.input.name, x.mode, x.status, x.fields] } }
    assert_equal 1, keys.uniq.size
    assert_equal 1, reports.map(&:to_s).uniq.size
    assert_equal [(4 * 40) - 8, 8], [reports.first.count(:match), reports.first.count(:mismatch)]
    assert_equal(names.flat_map { |n| [n] * 4 }, reports.first.results.map { |x| x.input.name })
  end

  # 失敗時のエラー出力は、どの入力・どの形態かを示す(並列でも)。
  def test_mismatch_report_names_input_and_mode_under_parallelism
    c1 = ->(args, path) { path.end_with?("bad.lm") && args == ["ast", "--json"] ? ["", "", 1] : same.call(args, path) }
    report = H.compare(inputs("a.lm", "bad.lm", "z.lm"), c0: same, c1: c1, jobs: 8)
    assert_includes report.to_s, "[不一致] bad.lm ast --json 違い: stdout, exit_code"
  end

  # 並列度の取り方: 子プロセスの同時数は、スレッドや呼出し元の数に関わらず、上限(スロット数)を超えない。
  def test_slots_bound_concurrent_runs_across_callers
    slots = H::Slots.new(3)
    running = 0
    peak = 0
    lock = Mutex.new
    threads = Array.new(20) do
      Thread.new do
        slots.run do
          lock.synchronize { peak = [peak, running += 1].max }
          sleep 0.005
          lock.synchronize { running -= 1 }
        end
      end
    end
    threads.each(&:join)
    assert_equal 3, peak
    assert_equal 0, running
  end

  def test_slots_release_on_exception_and_reject_non_positive_size
    slots = H::Slots.new(1)
    assert_raises(RuntimeError) { slots.run { raise "boom" } }
    assert_equal(:ok, slots.run { :ok })
    assert_raises(ArgumentError) { H::Slots.new(0) }
  end

  # 案4: 変異の検出は「不一致が1件でも出た」で決まるので、出た時点で残りの比較を打ち切れる(検出の定義は変えない)。
  def test_stop_on_mismatch_skips_remaining_work_but_still_detects # rubocop:disable Metrics/AbcSize
    calls = Queue.new
    c1 = lambda do |args, path|
      calls << path
      path.end_with?("in3.lm") ? ["", "", 9] : same.call(args, path)
    end
    names = (1..30).map { |i| "in#{i}.lm" }
    baseline = H.compare(inputs(*names), c0: same, c1: same, modes: H::AST_MODES)
    mutated = H.compare(inputs(*names), c0: same, c1: c1, modes: H::AST_MODES, jobs: 1, stop_on_mismatch: true)
    assert H::Mutation.detected?(baseline: baseline, mutated: mutated)
    assert_operator mutated.count(:mismatch), :>=, 1
    assert_operator calls.size, :<, names.size * 2, "打ち切っていない"
    assert_equal 0, mutated.count(:load_failure)
  end

  # 打ち切りは、不一致が出なければ何も省かない(未検出の変異は全件を比べて、全体を報告する)。
  def test_stop_on_mismatch_runs_everything_when_nothing_differs
    report = H.compare(inputs("a.lm", "b.lm", "c.lm"), c0: same, c1: same, stop_on_mismatch: true, jobs: 3)
    assert_equal 12, report.results.size
    assert_equal 12, report.count(:match)
  end

  # 既定は打ち切らない(既存の呼出しの結果は変わらない)。
  def test_default_compare_never_stops_early
    c1 = ->(_args, _path) { ["", "", 9] }
    report = H.compare(inputs("a.lm", "b.lm"), c0: same, c1: c1, jobs: 1)
    assert_equal 8, report.results.size
    assert_equal 8, report.count(:mismatch)
  end

  # 別プロセスで、スロットの中にいる数(now)と、その最大(peak)を、ロックしたファイルへ数える。
  COUNTER_SCRIPT = <<~'RUBY'
    require "diff_harness"
    def bump(path, delta)
      File.open(path, File::RDWR) do |f|
        f.flock(File::LOCK_EX)
        now, peak = f.read.split.map(&:to_i)
        now += delta
        f.rewind
        f.write("#{now} #{[peak, now].max}   ")
      end
    end
    slots = DiffHarness::FileSlots.new(ARGV[0], 2)
    4.times do
      slots.run do
        bump(ARGV[1], 1)
        sleep 0.03
        bump(ARGV[1], -1)
      end
    end
  RUBY

  # 子プロセス(run.rb が分けたテストの子)をまたいでも、同時数は上限を超えない: ロックファイルのスロット(flock)。
  def test_file_slots_bound_concurrent_runs_across_processes
    Dir.mktmpdir do |dir|
      counter = File.join(dir, "counter")
      File.write(counter, "0 0")
      include_dir = "-I#{File.join(LumaTestHelper::ROOT, 'test')}"
      command = [RbConfig.ruby, "--disable-gems", include_dir, "-e", COUNTER_SCRIPT, File.join(dir, "slots"), counter]
      pids = Array.new(5) { Process.spawn(*command, out: File::NULL, err: File::NULL) }
      pids.each { |pid| Process.wait(pid) }
      assert_equal [0, 2], File.read(counter).split.map(&:to_i), "別プロセスをまたいでも同時に2つまで(いま0、最大2)"
    end
  end

  def test_file_slots_reject_non_positive_size_and_release_on_exception
    Dir.mktmpdir do |dir|
      assert_raises(ArgumentError) { H::FileSlots.new(dir, 0) }
      slots = H::FileSlots.new(dir, 1)
      assert_raises(RuntimeError) { slots.run { raise "boom" } }
      assert_equal(:ok, slots.run { :ok })
    end
  end

  # 案4: 変異の検出は、手がかりの入力だけを先に比べ、検出できればそこで終える(検出の定義は変えない)。
  def detect_fixture(bad:)
    calls = Queue.new
    c1 = lambda do |args, path|
      calls << path
      bad.any? { |b| path.end_with?(b) } ? ["", "", 9] : same.call(args, path)
    end
    names = (1..30).map { |i| "in#{i}.lm" }
    corpus = inputs(*names)
    baseline = H.compare(corpus, c0: same, c1: same, modes: H::AST_MODES)
    [corpus, baseline, c1, calls]
  end

  def test_detect_stops_at_hinted_inputs_when_they_expose_the_mutation
    corpus, baseline, c1, calls = detect_fixture(bad: ["in25.lm"])
    d = H::Mutation.detect(corpus, ["in25.lm"], baseline: baseline, c0: same, c1: c1, modes: H::AST_MODES, jobs: 4)
    assert d.detected
    assert_equal :hinted, d.stage
    assert_operator calls.size, :<=, 2, "手がかりの入力の2形態だけ比べる(30入力・60組の全部は比べない)"
  end

  # 手がかりが古くても(その入力では検出できなくても)、全入力へ広げて検出する。強さは落ちない。
  def test_detect_falls_back_to_the_full_corpus_when_hints_are_stale_or_missing
    corpus, baseline, c1, = detect_fixture(bad: ["in25.lm"])
    [["in3.lm"], [], ["gone.lm"]].each do |hints|
      d = H::Mutation.detect(corpus, hints, baseline: baseline, c0: same, c1: c1, modes: H::AST_MODES, jobs: 3)
      assert d.detected, hints.inspect
      assert_equal :full, d.stage, hints.inspect
      assert_operator d.report.count(:mismatch), :>=, 1
    end
  end

  # どの入力でも検出できない変異は、未検出のまま(全入力を比べて、見逃しを成功にしない)。
  def test_detect_reports_undetected_when_nothing_differs
    corpus, baseline, c1, calls = detect_fixture(bad: [])
    d = H::Mutation.detect(corpus, ["in2.lm"], baseline: baseline, c0: same, c1: c1, modes: H::AST_MODES, jobs: 4)
    refute d.detected
    assert_equal :full, d.stage
    assert_equal 2 + 60, calls.size
    assert_equal 60, d.report.results.size
  end

  # 基準が全件一致でなければ、手がかりで不一致が出ても検出とみなさない(土台が壊れた変異テストを成功にしない)。
  def test_detect_requires_a_clean_baseline
    corpus, _baseline, c1, = detect_fixture(bad: ["in25.lm"])
    broken = H.compare(corpus, c0: same, c1: ->(_a, _p) { ["", "", 1] }, modes: H::AST_MODES)
    d = H::Mutation.detect(corpus, ["in25.lm"], baseline: broken, c0: same, c1: c1, modes: H::AST_MODES, jobs: 2)
    refute d.detected
  end

  # 手がかりの表は、登録済みの変異の名前だけを持つ(名前の綴り違い・廃止された変異が残らない)。
  def test_hint_table_names_only_registered_mutations
    registered = H::Mutation::CATALOG.map(&:name)
    assert_empty DiffMutationHints::TABLE.keys - registered
    DiffMutationHints::TABLE.each_value { |names| assert_operator names.size, :<=, 2 }
  end

  # 案2: Parser のコーパスは、Lexer のコーパスと同じ入力(同じ名前と内容)の tokens 系を比べない(Lexer 側が全4形態で比べる)。
  # Parser にしか無い入力(境界入力など)は tokens 系も比べ続ける。
  def test_parser_corpus_drops_only_token_modes_already_covered_by_lexer_corpus # rubocop:disable Metrics/AbcSize
    root = LumaTestHelper::ROOT
    lexer = H::Corpus.lexer(root: root)
    parser = H::Corpus.parser(root: root)
    shared = H::Corpus.shared_with_lexer(parser, lexer)
    refute_empty shared
    shared.each { |i| assert_equal H::AST_MODES, H::Corpus.parser_modes(i, shared), i.name }
    (parser - shared).each { |i| assert_equal H::MODES, H::Corpus.parser_modes(i, shared), i.name }
    assert(parser.any? { |i| i.name.start_with?("parser/") && !shared.include?(i) })
    # 共有と判定した入力は、Lexer のコーパスに、同じ名前・同じ内容で本当にある。
    by_name = lexer.to_h { |i| [i.name, File.binread(i.path)] }
    shared.each { |i| assert_equal by_name.fetch(i.name), File.binread(i.path), i.name }
  end

  # 案2の根拠: 共有する入力の4形態は、Lexer コーパスの MODES に含まれる(外した検査が他で担保される)。
  def test_lexer_corpus_compares_all_four_modes
    assert_equal H::MODES, [["tokens"], ["tokens", "--json"], ["ast"], ["ast", "--json"]]
    assert_equal H::MODES.first(2) + H::AST_MODES, H::MODES
  end

  # 案3(同じ内容のC1のビルドを1回に): 同じソースの C1 は、1回だけ作って使い回す。違うソースなら作り直す。
  def test_c1_build_is_shared_for_identical_sources # rubocop:disable Metrics/AbcSize,Metrics/MethodLength
    Dir.mktmpdir do |dir|
      src = File.join(dir, "src")
      FileUtils.mkdir_p(src)
      File.write(File.join(src, "main.lm"), "def main: Int\n  0\nend\n")
      builds = []
      builder = lambda do |from, out|
        builds << from
        File.write(out, File.read(File.join(from, "main.lm")))
        out
      end
      cache = H::BuildCache.new(builder)
      a = cache.build(src, File.join(dir, "a.lbc"))
      b = cache.build(src, File.join(dir, "b.lbc"))
      assert_equal 1, builds.size
      assert_equal File.read(a), File.read(b)
      refute_equal a, b
      File.write(File.join(src, "main.lm"), "def main: Int\n  1\nend\n")
      c = cache.build(src, File.join(dir, "c.lbc"))
      assert_equal 2, builds.size
      refute_equal File.read(a), File.read(c)
    end
  end

  # 同時に同じソースを作らせても、ビルドは1回(並列テストから呼ばれる)。
  def test_c1_build_cache_builds_once_under_concurrency
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "main.lm"), "x\n")
      count = Queue.new
      builder = lambda do |_from, out|
        count << 1
        sleep 0.02
        File.write(out, "lbc")
        out
      end
      cache = H::BuildCache.new(builder)
      Array.new(8) { |i| Thread.new { cache.build(dir, File.join(dir, "o#{i}.lbc")) } }.each(&:join)
      assert_equal 1, count.size
    end
  end

  # ビルド失敗は覚えず、毎回報告する(失敗を成功に変えない。失敗の後で直ったら、作り直す)。
  def test_c1_build_cache_does_not_hide_failures
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "main.lm"), "x\n")
      tries = 0
      builder = lambda do |_from, out|
        raise H::LoadFailure, "失敗" if (tries += 1) == 1

        File.write(out, "lbc")
        out
      end
      cache = H::BuildCache.new(builder)
      assert_raises(H::LoadFailure) { cache.build(dir, File.join(dir, "o.lbc")) }
      assert_equal "lbc", File.read(cache.build(dir, File.join(dir, "o.lbc")))
      assert_equal 2, tries
    end
  end

  # 遅延初期化は、同時に呼ばれても1回だけ計算する(並列に走るテストクラスの共有状態)。
  def test_memo_computes_once_under_concurrency
    count = Queue.new
    key = [:diff_parallel_test, object_id]
    compute = lambda do
      count << 1
      sleep 0.02
      :v
    end
    values = Array.new(8) { Thread.new { H::Memo.fetch(key, &compute) } }.map(&:value)
    assert_equal [:v] * 8, values
    assert_equal 1, count.size
  end
end

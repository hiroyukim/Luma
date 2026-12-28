# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"
require "open3"

# Issue #87(テスト時間の追加の短縮): 差分テストが C1 を動かす回数は数千回あり、1回ごとの `luma exec` は .lbc(約7MB)の読込みと検証に
# 約0.6秒かかる。C1 を常駐させて(DiffHarness::C1Pool)、読込みと検証を1回にする。その近道が、結果(stdout・stderr・終了コード)を
# 変えないこと、失敗時は本物の `luma exec` と同じになること、常駐プロセスを残さないことを検査する。
# 根拠: Issue #87 の受け入れ条件(検出力を落とさない・一時ディレクトリを残さない)、docs/test-time.md、CLAUDE.md 4節。
class C1PoolTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  ARGS = [
    ["tokens", "examples/arithmetic.lm"],
    ["tokens", "--json", "examples/arithmetic.lm"],
    ["ast", "examples/functions.lm"],
    ["ast", "--json", "examples/functions.lm"],
    ["ast", "examples/does_not_exist.lm"], # 読めない入力: stderr と終了コード2
    ["frobnicate"], # 不正なコマンド: usage と終了コード2
    []
  ].freeze

  class << self
    def lbc
      H::Memo.fetch([:c1_pool_test_lbc]) { H::C1Build.build(File.join(LumaTestHelper::ROOT, "compiler"), H::Scratch.lbc_path) }
    end
  end

  def subprocess(lbc, args)
    out, err, status = Open3.capture3(*H::Runners.ruby_cmd, "exec", lbc, "--", *args, chdir: ROOT)
    [out, err, status.exitstatus]
  end

  # Issue #87: 常駐の C1 の結果は、本物の `luma exec <lbc> -- args` と、stdout・stderr・終了コードが同じ(通常・診断・不正な呼出し)。
  def test_pool_results_equal_real_exec_results
    pool = H::C1Pool.new(self.class.lbc, size: 2)
    ARGS.each { |args| assert_equal subprocess(self.class.lbc, args), pool.capture(args), args.inspect }
  ensure
    pool&.close
  end

  # 常駐でも、前の実行の状態が次へ漏れない: 同じ入力は何度でも同じ結果で、間に失敗が挟まっても変わらない。
  def test_repeated_and_interleaved_requests_do_not_leak_state
    pool = H::C1Pool.new(self.class.lbc, size: 1)
    ok = ["ast", "--json", "examples/functions.lm"]
    bad = ["ast", "examples/does_not_exist.lm"]
    first = pool.capture(ok)
    assert_equal [0, ""], [first[2], first[1]]
    3.times do
      assert_equal 2, pool.capture(bad)[2]
      assert_equal first, pool.capture(ok)
    end
  ensure
    pool&.close
  end

  # .lbc が読めない・壊れているときは、常駐を諦めて本物の exec と同じ結果(診断と終了コード)を返す。例外にしない。
  def test_missing_or_invalid_lbc_falls_back_to_real_exec_result
    Dir.mktmpdir("luma-pool-test") do |dir|
      broken = File.join(dir, "broken.lbc")
      File.write(broken, "not a bytecode file")
      [File.join(dir, "missing.lbc"), broken].each do |lbc|
        pool = H::C1Pool.new(lbc, size: 1)
        args = ["tokens", "examples/arithmetic.lm"]
        result = pool.capture(args)
        assert_equal subprocess(lbc, args), result, lbc
        assert_equal 2, result[2]
        pool.close
      end
    end
  end

  # 検証に落ちる .lbc(Verifier の診断 LUMA-V...)は、常駐に入らず、本物の exec と同じ診断・終了コードで拒否される(検証を省く近道が、
  # 検証していない program に効かない)。根拠: ADR 0096(verify)・ADR 0004・0011(Verifier の検査)。
  def test_verifier_rejected_lbc_is_rejected_exactly_as_real_exec_does
    require "diff_sh3_verify_inputs"
    cases = DiffSh3VerifyInputs.corpus.select { |c| c.code.to_s.start_with?("LUMA-V") }.first(4)
    refute_empty cases
    Dir.mktmpdir("luma-pool-verify") do |dir|
      cases.each { |c| assert_rejected_like_real_exec(dir, c) }
    end
  end

  def assert_rejected_like_real_exec(dir, input)
    lbc = File.join(dir, "#{input.name}.lbc")
    File.binwrite(lbc, input.text)
    pool = H::C1Pool.new(lbc, size: 1)
    args = ["tokens", "examples/arithmetic.lm"]
    result = pool.capture(args)
    assert_equal subprocess(lbc, args), result, input.name
    assert_match(/#{Regexp.escape(input.code)}/, result[1], input.name)
    assert_equal 2, result[2], input.name
  ensure
    pool&.close
  end

  # 同時に頼んでも、結果は1件ずつ頼んだときと同じ(順序・内容)。常駐の数は size を超えない。
  def test_concurrent_requests_match_sequential_results
    pool = H::C1Pool.new(self.class.lbc, size: 3)
    expected = ARGS.map { |args| pool.capture(args) }
    results = (ARGS * 3).map { |args| Thread.new { pool.capture(args) } }.map(&:value)
    results.each_with_index { |r, i| assert_equal expected[i % ARGS.size], r, ARGS[i % ARGS.size].inspect }
    assert_operator pool.worker_count, :<=, 3
  ensure
    pool&.close
  end

  # 後始末: close のあと、常駐プロセスが残らない(孤児を作らない)。
  def test_close_terminates_every_worker
    pool = H::C1Pool.new(self.class.lbc, size: 2)
    pool.capture(ARGS.first)
    pids = pool.worker_pids
    refute_empty pids
    pool.close
    assert_empty pool.worker_pids
    pids.each { |pid| assert_raises(Errno::ESRCH, "worker #{pid} still alive") { Process.kill(0, pid) } }
  end

  # Issue #87 受け入れ条件(一時ディレクトリを残さない): ブロックも名前(prefix)も付けない Dir.mktmpdir は、誰が作ったか分からず、
  # 後始末もされない(7MB の c1.lbc を入れたものが全テストで数百件残っていた)。作るときは DiffHarness::Scratch(終了時に消す)か、
  # ブロック形式にする。名前を付けたものは、作った側の at_exit・teardown で消している。
  def test_no_test_file_creates_anonymous_temp_dirs_without_cleanup
    offenders = Dir.glob("test/**/*.rb", base: ROOT).sort.flat_map do |rel|
      next [] if rel == "test/unit/c1_pool_test.rb"

      File.readlines(File.join(ROOT, rel), encoding: "UTF-8").each_with_index.filter_map do |line, i|
        code = line.sub(/#.*/, "")
        next unless code.match?(/Dir\.mktmpdir(?!\s*\(\s*(["']|prefix)|\s*(?:do\b|\{)|\(&\))/)

        "#{rel}:#{i + 1}: #{line.strip}"
      end
    end
    assert_empty offenders, "名前もブロックも無い Dir.mktmpdir(後始末が無い):\n#{offenders.join("\n")}"
  end

  # Issue #87 受け入れ条件: 実行の前後で、C1 を作るテストが一時ディレクトリを残さない(TMPDIR を空の場所へ向けて実測)。
  def test_c1_building_test_leaves_nothing_in_tmpdir
    Dir.mktmpdir("luma-pool-sandbox") do |sandbox|
      env = { "TMPDIR" => sandbox, "LUMA_TEST_JOBS" => "1",
              "LUMA_TEST_FILES" => File.join(ROOT, "test/integration/sh2_parser_expectations_test.rb") }
      cmd = [RbConfig.ruby, "-Ilib:test", "test/run.rb", "-n", "/test_deep_nesting_parses/"]
      _o, err, status = Open3.capture3(env, *cmd, chdir: ROOT)
      assert_predicate status, :success?, err
      assert_empty Dir.children(sandbox)
    end
  end
end

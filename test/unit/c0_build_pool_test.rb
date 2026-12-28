# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "tmpdir"
require "open3"

# Issue #105(変異ごとの C0 ビルドの短縮): 変異ごとに C1(compiler/、約14000行)を C0 の `luma build` で作り直す(約1.75秒。内訳は
# docs/test-time.md)。C0 を常駐させ(DiffHarness::C0BuildPool)、変えなかったファイルの構文解析結果を使い回す。その近道が、
# .lbc のバイト列・stderr・終了コードを、本物の `luma build` から変えないことを検査する。
# 根拠: Issue #105 の受け入れ条件(検出力を落とさない・lib の挙動を変えない・一時ディレクトリを残さない)、ADR 0116、
# docs/spec/self_hosting.md 3節(決定的な生成形式。ADR 0068)、CLAUDE.md 4節。
class C0BuildPoolTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  COMPILER = File.join(LumaTestHelper::ROOT, "compiler")

  def real_build(main, out)
    o, e, status = Open3.capture3(*H::Runners.ruby_cmd, "build", main, "-o", out, chdir: ROOT)
    [o, e, status.exitstatus]
  end

  # 変異(Mutation#apply)を入れたコピーを dir に作って、その main.lm を返す。
  def mutant_dir(dir, index = 0)
    attrs = DiffLexerMutations::LIST[index]
    H::Mutation.new(**attrs).apply(COMPILER, dir)
    dir
  end

  # 受け入れ条件(検出力を落とさない): 常駐の C0 が作る .lbc は、本物の `luma build` と同じバイト列(stdout・stderr・終了コードも同じ)。
  def test_pool_build_is_byte_identical_to_real_build_for_the_baseline
    Dir.mktmpdir("luma-c0pool-test") do |dir|
      pool = H::C0BuildPool.new(size: 1)
      main = File.join(COMPILER, "main.lm")
      expected = real_build(main, File.join(dir, "real.lbc"))
      assert_equal expected, pool.build(main, File.join(dir, "pool.lbc"))
      assert_equal File.binread(File.join(dir, "real.lbc")), File.binread(File.join(dir, "pool.lbc"))
    ensure
      pool&.close
    end
  end

  def bytes(dir, name) = File.binread(File.join(dir, name))

  # 実際の `luma build` と常駐の結果を比べる(結果の3つ組と .lbc のバイト列)。
  def assert_same_as_real_build(pool, main, dir, tag)
    assert_equal real_build(main, File.join(dir, "r#{tag}.lbc")), pool.build(main, File.join(dir, "p#{tag}.lbc")), tag
    assert_equal bytes(dir, "r#{tag}.lbc"), bytes(dir, "p#{tag}.lbc"), "変異 #{tag}"
  end

  # 構文解析結果の使い回しが、変異(1ファイルだけ違う)の結果を変えない。変異のあとで元に戻しても元と同じ(状態が漏れない)。
  def test_pool_build_of_mutants_is_byte_identical_and_reverts_cleanly
    Dir.mktmpdir("luma-c0pool-mutant") do |dir|
      pool = H::C0BuildPool.new(size: 1)
      base = File.join(COMPILER, "main.lm")
      pool.build(base, File.join(dir, "warm.lbc")) # 使い回しの表を温める
      [0, 4].each do |index|
        main = File.join(mutant_dir(Dir.mktmpdir("m", dir), index), "main.lm")
        assert_same_as_real_build(pool, main, dir, index.to_s)
        refute_equal bytes(dir, "warm.lbc"), bytes(dir, "p#{index}.lbc"), "変異で .lbc が変わる"
      end
      pool.build(base, File.join(dir, "again.lbc"))
      assert_equal bytes(dir, "warm.lbc"), bytes(dir, "again.lbc")
    ensure
      pool&.close
    end
  end

  # コンパイルに失敗する入力(構文エラー・型エラー)は、診断(stderr)・終了コード2・.lbc を作らないことが、本物の `luma build` と同じ。
  def test_pool_build_failure_is_reported_exactly_as_real_build_does
    Dir.mktmpdir("luma-c0pool-fail") do |dir|
      pool = H::C0BuildPool.new(size: 1)
      bad = { "syntax" => "def main: Int\n  x = (1 + \n  x\nend\n", "type" => "def main: Int\n  true\nend\n" }
      bad.each do |name, text|
        main = File.join(dir, "#{name}.lm")
        File.write(main, text)
        expected = real_build(main, File.join(dir, "r.lbc"))
        assert_equal 2, expected[2]
        assert_equal expected, pool.build(main, File.join(dir, "p.lbc")), name
        refute_path_exists File.join(dir, "p.lbc")
      end
    ensure
      pool&.close
    end
  end

  def write_source(dir, name, text) = File.join(dir, name).tap { |f| File.write(f, text) }

  # 常駐は使い回される(要求ごとに起動しない。これが短縮の本体)。
  def test_workers_are_reused
    Dir.mktmpdir("luma-c0pool-reuse") do |dir|
      src = write_source(dir, "a.lm", "def main: Int\n  1 + 2\nend\n")
      pool = H::C0BuildPool.new(size: 1)
      pool.build(src, File.join(dir, "1.lbc"))
      pids = pool.worker_pids
      assert_equal 1, pids.size
      pool.build(src, File.join(dir, "2.lbc"))
      assert_equal pids, pool.worker_pids
      assert_equal bytes(dir, "1.lbc"), bytes(dir, "2.lbc")
    ensure
      pool&.close
    end
  end

  # 常駐を使わない設定(size 0)は、本物の `luma build` と同じ結果で、常駐を起こさない。
  def test_size_zero_uses_real_build
    Dir.mktmpdir("luma-c0pool-zero") do |dir|
      src = write_source(dir, "a.lm", "def main: Int\n  1 + 2\nend\n")
      none = H::C0BuildPool.new(size: 0)
      assert_equal real_build(src, File.join(dir, "r.lbc")), none.build(src, File.join(dir, "0.lbc"))
      assert_empty none.worker_pids
      assert_equal bytes(dir, "r.lbc"), bytes(dir, "0.lbc")
    end
  end

  # 並列の要求(同時に複数)でも、結果は直列と同じ。
  def test_concurrent_builds_match_real_build
    Dir.mktmpdir("luma-c0pool-conc") do |dir|
      srcs = (1..4).map { |i| File.join(dir, "s#{i}.lm").tap { |f| File.write(f, "def main: Int\n  #{i} * 7\nend\n") } }
      pool = H::C0BuildPool.new(size: 3)
      results = srcs.map { |s| Thread.new { pool.build(s, s.sub(".lm", ".pool.lbc")) } }.map(&:value)
      srcs.each_with_index do |s, i|
        assert_equal real_build(s, s.sub(".lm", ".real.lbc")), results[i]
        assert_equal File.binread(s.sub(".lm", ".real.lbc")), File.binread(s.sub(".lm", ".pool.lbc"))
      end
    ensure
      pool&.close
    end
  end

  # 受け入れ条件(プロセスを残さない): close は全ての常駐を終わらせる。
  def test_close_terminates_every_worker
    Dir.mktmpdir("luma-c0pool-close") do |dir|
      src = File.join(dir, "a.lm")
      File.write(src, "def main: Int\n  0\nend\n")
      pool = H::C0BuildPool.new(size: 2)
      pool.build(src, File.join(dir, "a.lbc"))
      pids = pool.worker_pids
      refute_empty pids
      pool.close
      pids.each { |pid| assert_raises(Errno::ESRCH) { Process.kill(0, pid) } }
    end
  end

  # lib/ の挙動を変えない: 近道はテスト側(test/c0_build_worker.rb)だけにあり、lib/ に Loader 等の差し替えが無い。
  def test_lib_has_no_test_only_cache_hooks
    hits = Dir.glob(File.join(LumaTestHelper::ROOT, "lib/**/*.rb")).select { |f| File.read(f).match?(/C0BuildPool|CachedParse|c0_build_worker/) }
    assert_empty hits
  end
end

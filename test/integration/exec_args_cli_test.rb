# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #59(SH0: luma exec への引数の受け渡し)。CLIは別Rubyプロセスで検査する。
# 根拠: docs/spec/self_hosting.md 6節(host_args)、ADR 0065 決定2、ADR 0067、docs/diagnostics.md(LUMA-C001)。
class ExecArgsCLITest < Minitest::Test
  include LumaTestHelper

  # 引数を1行ずつ標準出力へ書き、個数を返す(値は最後に表示される)。
  PROGRAM = <<~LUMA
    def main: Int
      args = host_args()
      i = 0
      while i < args.len()
        host_write(1, to_bytes("\#{args[i]}\\n"))
        i = i + 1
      end
      args.len()
    end
  LUMA

  def with_program
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      lbc = File.join(dir, "p.lbc")
      File.write(src, PROGRAM)
      assert_equal ["", "", 0], run_luma("build", src, "-o", lbc)
      yield src, lbc
    end
  end

  def utf8(text) = text.dup.force_encoding(Encoding::UTF_8)

  # 6節: `luma exec prog.lbc -- a b` で host_args() が ["a", "b"]。プログラム名は含めない。
  def test_exec_passes_args_after_double_dash
    with_program do |_src, lbc|
      out, err, code = run_luma("exec", lbc, "--", "a", "b")
      assert_equal ["a\nb\n2\n", "", 0], [utf8(out), err, code]
    end
  end

  # 6節: `--` が無ければ空の配列(プログラム名も入らない)。
  def test_exec_without_double_dash_has_no_args
    with_program do |_src, lbc|
      assert_equal ["0\n", "", 0], run_luma("exec", lbc)
    end
  end

  def test_exec_empty_after_double_dash
    with_program do |_src, lbc|
      assert_equal ["0\n", "", 0], run_luma("exec", lbc, "--")
    end
  end

  # 受け入れ条件: `--` の後の `--`・`-` で始まる値は、CLIのオプションとして解釈しない。
  def test_dash_values_after_double_dash_are_passed_verbatim
    with_program do |_src, lbc|
      out, err, code = run_luma("exec", lbc, "--", "--trace", "-x", "--", "--gc-stress", "-", "--gc-stats")
      assert_equal ["--trace\n-x\n--\n--gc-stress\n-\n--gc-stats\n6\n", "", 0], [utf8(out), err, code]
    end
  end

  # 既存のオプション(--trace・--gc-stress・--gc-stats)は `--` の前なら従来どおり効く。
  def test_options_before_double_dash_still_work
    with_program do |_src, lbc|
      out, err, code = run_luma("exec", lbc, "--gc-stress", "--gc-stats", "--", "a")
      assert_equal ["a\n1\n", 0], [utf8(out), code]
      assert_match(/^gc: /, err)
      _out, err, = run_luma("exec", lbc, "--trace", "--", "a")
      refute_empty err
    end
  end

  def test_unicode_and_empty_args
    with_program do |_src, lbc|
      out, err, code = run_luma("exec", lbc, "--", "世界", "", "é")
      assert_equal ["世界\n\né\n3\n", "", 0], [utf8(out), err, code]
    end
  end

  # 受け入れ条件: UTF-8として不正なバイト列は、診断(LUMA-C001)をstderrへ、終了コード2。プログラムは実行しない。
  def test_invalid_utf8_arg_is_rejected
    with_program do |_src, lbc|
      out, err, code = run_luma("exec", lbc, "--", "ok", "\xFF\xFE".b)
      assert_equal ["", 2], [out, code]
      assert_match(/error\[LUMA-C001\]/, err)
      assert_match(/argument 2/, err)
    end
  end

  # 暫定判断(ADR 0067): run でも不正なUTF-8は同じ診断で拒否する。
  def test_invalid_utf8_after_run_is_rejected_too
    with_program do |src, _lbc|
      out, err, code = run_luma("run", src, "--", "\xC3".b)
      assert_equal ["", 2], [out, code]
      assert_match(/LUMA-C001/, err)
    end
  end

  # 暫定判断(ADR 0067): `luma run` にも同じ規則を適用する。
  def test_run_applies_the_same_rule
    with_program do |src, _lbc|
      out, err, code = run_luma("run", src, "--", "a", "-b", "--via")
      assert_equal ["a\n-b\n--via\n3\n", "", 0], [utf8(out), err, code]
      assert_equal ["0\n", "", 0], run_luma("run", src)
      out, err, code = run_luma("run", src, "--gc-stress", "--", "x")
      assert_equal ["x\n1\n", "", 0], [utf8(out), err, code]
    end
  end

  # 引数が無い従来の使い方(パスが1つでない)は使い方の誤りのまま。
  def test_missing_path_is_still_usage_error
    with_program do |_src, lbc|
      _out, err, code = run_luma("exec", "--", "a")
      assert_equal 2, code
      assert_match(/usage/, err)
      _out, err, code = run_luma("exec", lbc, "extra")
      assert_equal 2, code
      assert_match(/usage/, err)
    end
  end
end

# 固定seed: run・exec・exec --gc-stress が、Rubyのオラクルと同じ出力になる(差分テスト)。
class ExecArgsRandomCLITest < Minitest::Test
  include LumaTestHelper

  [1, 2, 3, 7, 42, 2026].each do |seed|
    define_method("test_seeded_random_args_agree_#{seed}") do
      rng = Random.new(seed)
      pool = ["a", "-", "--", "--trace", "-x", "", "世界", "é", "--gc-stress", "x y", "'q'", "a\tb"]
      args = Array.new(rng.rand(0..8)) { pool[rng.rand(pool.size)] }
      expected = [args.map { |a| "#{a}\n" }.join + "#{args.size}\n", "", 0]
      with_program do |src, lbc|
        [["run", src], ["exec", lbc], ["exec", lbc, "--gc-stress"]].each do |cmd|
          out, err, code = run_luma(*cmd, "--", *args)
          assert_equal expected, [utf8(out), err, code], "seed #{seed} #{cmd.first}"
        end
      end
    end
  end

  def with_program
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      lbc = File.join(dir, "p.lbc")
      File.write(src, ExecArgsCLITest::PROGRAM)
      assert_equal ["", "", 0], run_luma("build", src, "-o", lbc)
      yield src, lbc
    end
  end

  def utf8(text) = text.dup.force_encoding(Encoding::UTF_8)
end

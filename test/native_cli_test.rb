# frozen_string_literal: true

require "test_helper"
require_relative "native_helpers"

# `luma native` / `luma native-asm`(Issue #108、ADR 0121 N1-0 の受け入れ条件、ADR 0122)。
class NativeCliTest < Minitest::Test
  include LumaTestHelper

  MAIN_42 = NativeHelpers::MAIN_42
  FIB = NativeHelpers::FIB

  def in_tmp(&) = Dir.mktmpdir("luma-native", &)

  # 条件1(ADR 0121 N1-0 1): 6 * 7 から ELF ができ、./out が stdout に 42 と改行、終了コード0。
  def test_six_times_seven_prints_forty_two
    in_tmp do |dir|
      elf, _o, err, status, = NativeHelpers.build(dir, MAIN_42)
      assert_equal [0, ""], [status, err]
      assert_equal "\x7fELF".b, File.binread(elf, 4)
      assert_equal 0o755, File.stat(elf).mode & 0o777
      NativeHelpers.when_runnable("6 * 7") { assert_equal ["42\n", "", 0], NativeHelpers.run_elf(elf) }
    end
  end

  # 条件2: 同じ入力を2回出力して、バイト一致(決定的)。
  def test_output_is_deterministic
    in_tmp do |dir|
      a, = NativeHelpers.build(dir, FIB, name: "a.lm")
      b, = NativeHelpers.build(dir, FIB, name: "a.lm")
      assert_equal File.binread(a), File.binread(b)
    end
  end

  # 条件3: ruby --disable-gems で生成できる(別プロセス)。
  def test_builds_without_gems
    in_tmp do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, MAIN_42)
      out = File.join(dir, "p.elf")
      _o, err, status = run_luma("native", src, "-o", out)
      assert_equal [0, ""], [status, err]
      assert_equal "\x7fELF".b, File.binread(out, 4)
    end
  end

  # 値: 関数呼出し・while・if・Int 演算(負数の除算・剰余を含む)が VM と一致する。
  def test_fib_loop_matches_vm
    in_tmp do |dir|
      elf, _o, _e, status, src = NativeHelpers.build(dir, FIB)
      assert_equal 0, status
      expected = NativeHelpers.luma_cli(["run", src])
      NativeHelpers.when_runnable("fib") { assert_equal expected, NativeHelpers.run_elf(elf) }
    end
  end

  def test_division_and_remainder_truncate_toward_zero_like_vm
    in_tmp do |dir|
      [[-7, 2], [7, -2], [-7, -2], [7, 2], [0, 5]].each do |a, b|
        text = "def main: Int\n  a = #{a}\n  b = #{b}\n  (a / b) * 100 + a % b\nend\n"
        elf, _o, _e, status, src = NativeHelpers.build(dir, text)
        assert_equal 0, status
        expected = NativeHelpers.luma_cli(["run", src])
        NativeHelpers.when_runnable("div #{a} #{b}") { assert_equal expected, NativeHelpers.run_elf(elf) }
      end
    end
  end

  # main の戻り値が Unit なら何も出さず終了コード0(ADR 0121 trap と終了コード)。Bool は型検査が main に許さない。
  def test_unit_main_prints_nothing
    in_tmp do |dir|
      elf, _o, _e, status, = NativeHelpers.build(dir, "def main: Unit\n  x = 1 < 2\n  ()\nend\n")
      assert_equal 0, status
      NativeHelpers.when_runnable("unit main") { assert_equal ["", "", 0], NativeHelpers.run_elf(elf) }
    end
  end

  # 条件4: 範囲外の入力は「native: 未対応: <理由>」を stderr に出し、終了コード2。出力ファイルは作らない。
  def test_unsupported_inputs_exit_2_without_output
    in_tmp do |dir|
      ["def main: Int\n  s = \"a\"\n  0\nend\n", "def main: Int\n  a = [1, 2]\n  a[0]\nend\n",
       "def f: Result[Int, String]\n  Ok(1)\nend\n\ndef main: Int\n  0\nend\n"].each do |text|
        elf, out, err, status, = NativeHelpers.build(dir, text)
        assert_equal 2, status, text
        assert_equal "", out
        assert_match(/\Anative: 未対応: .+\n\z/, err)
        refute_path_exists elf
      end
    end
  end

  def test_usage_errors
    out, err, status = NativeHelpers.luma_cli(["native", "x.lm"])
    assert_equal [2, ""], [status, out]
    assert_includes err, "native needs -o"
    _o, err2, status2 = NativeHelpers.luma_cli(["native", "/nonexistent/x.lm", "-o", "/tmp/never"])
    assert_equal 2, status2
    assert_includes err2, "cannot read"
  end
end

# 実行時の trap とあふれ(ADR 0121 N1-0 の受け入れ条件5・6)。生成は常に検査し、実行は x86-64 Linux だけで行う。
class NativeCliTrapTest < Minitest::Test
  def in_tmp(&) = Dir.mktmpdir("luma-native", &)

  # 条件5: ゼロ除算・再帰上限は、VM と同じ stderr・終了コード1。
  def test_traps_match_vm
    in_tmp do |dir|
      zero = "def main: Int\n  x = 7\n  x / (x - 7)\nend\n"
      rem = "def main: Int\n  x = 7\n  10 % (x - 7)\nend\n"
      deep = "def f(n: Int): Int\n  f(n + 1)\nend\n\ndef main: Int\n  f(0)\nend\n"
      { zero: [zero, "LUMA-R001"], rem: [rem, "LUMA-R001"], deep: [deep, "LUMA-R002"] }.each do |name, (text, code)|
        elf, _o, _e, status, src = NativeHelpers.build(dir, text, name: "#{name}.lm")
        assert_equal 0, status
        expected = NativeHelpers.luma_cli(["run", src])
        assert_equal 1, expected[2]
        assert_includes expected[1], code
        NativeHelpers.when_runnable(name.to_s) { assert_equal expected, NativeHelpers.run_elf(elf) }
      end
    end
  end

  # 条件6: 63 ビット超のあふれは「未対応」で終了コード2(黙って誤値を出さない)。
  def test_overflow_is_unsupported_exit_code_two
    in_tmp do |dir|
      max = 4_611_686_018_427_387_903 # 2^62 - 1。63 ビット符号付きの最大
      runtime = [["a = #{max}\n  a + 1", "add"], ["a = #{max}\n  a * 2", "mul"], ["a = 0 - #{max}\n  a - 2", "sub"],
                 ["a = 0 - #{max}\n  (a - 1) / (0 - 1)", "div"]]
      runtime.each do |body, name|
        elf, _o, _e, status, = NativeHelpers.build(dir, "def main: Int\n  #{body}\nend\n", name: "#{name}.lm")
        assert_equal 0, status, name
        NativeHelpers.when_runnable("overflow #{name}") do
          out, err, code = NativeHelpers.run_elf(elf)
          assert_equal ["", 2], [out, code], name
          assert_equal "native: 未対応: Int overflow(63 ビットを超える値)\n", err
        end
      end
      # 境界: max そのものは通る。
      elf, = NativeHelpers.build(dir, "def main: Int\n  #{max}\nend\n", name: "max.lm")
      NativeHelpers.when_runnable("max") { assert_equal ["#{max}\n", "", 0], NativeHelpers.run_elf(elf) }
    end
  end

  def test_literal_beyond_63_bits_is_unsupported_at_generation
    in_tmp do |dir|
      _elf, out, err, status, = NativeHelpers.build(dir, "def main: Int\n  4611686018427387904\nend\n")
      assert_equal [2, ""], [status, out]
      assert_match(/\Anative: 未対応: .*63 ビット/, err)
    end
  end
end

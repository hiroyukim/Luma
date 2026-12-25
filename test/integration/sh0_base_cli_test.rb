# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "sh0_base_helpers"
require "tmpdir"
require "fileutils"
require "json"

# Issue #60(SH0: 決定的な .lbc 出力と、exec がコンパイラ部品を読み込まない検査)。CLIは別Rubyプロセスで検査する。
# 根拠: docs/spec/self_hosting.md 2節(C1/C2の実行時にRuby製コンパイラ部品を呼ばない)、3節(決定的な出力)、
# 7節 SH0、8節(--disable-gems)、ADR 0068。
class SH0BaseCLITest < Minitest::Test
  include LumaTestHelper
  include SH0BaseHelpers

  # 3節1・4: 同じ入力・同じCLI引数で2回buildすると、バイト一致。
  def test_build_twice_is_byte_identical
    Dir.mktmpdir do |dir|
      a = build_bytes(dir, "examples/arithmetic.lm", out: "a.lbc")
      b = build_bytes(dir, "examples/arithmetic.lm", out: "b.lbc")
      assert_equal a, b
    end
  end

  # 3節4: 末尾は改行1つ、改行コードはLF。
  def test_ends_with_single_lf_and_no_cr
    Dir.mktmpdir do |dir|
      bytes = build_bytes(dir, "examples/arithmetic.lm")
      assert bytes.end_with?("}\n"), "must end with a closing brace and one LF"
      refute bytes.end_with?("\n\n")
      refute_includes bytes, "\r"
    end
  end

  # 3節2・5: 異なる絶対パス・異なる作業ディレクトリ・相対/絶対の指定でも同じバイト列。絶対パスは入らない。
  def test_single_file_same_bytes_for_any_location_and_path_form
    Dir.mktmpdir do |one|
      Dir.mktmpdir do |two|
        src = "def main: Int\n  1 / 0\nend\n"
        File.write(File.join(one, "p.lm"), src)
        FileUtils.mkdir_p(File.join(two, "deep/er"))
        File.write(File.join(two, "deep/er/p.lm"), src)
        abs_one = build_bytes(one, File.join(one, "p.lm"))
        rel_one = build_bytes(one, "p.lm", chdir: one)
        abs_two = build_bytes(two, File.join(two, "deep/er/p.lm"))
        rel_two = build_bytes(two, "p.lm", chdir: File.join(two, "deep/er"))
        assert_equal [abs_one] * 3, [rel_one, abs_two, rel_two]
        [one, two].each { |dir| refute_includes abs_one, dir }
      end
    end
  end

  # 3節2: ソースの識別はプロジェクトroot(入口のあるディレクトリ)からの相対パス。
  def test_embedded_source_path_is_project_relative
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "p.lm"), "def main: Int\n  1\nend\n")
      doc = JSON.parse(build_bytes(dir, File.join(dir, "p.lm")))
      assert_equal "p.lm", doc.dig("source", "path")
    end
  end

  # 3節1: キーの順序を固定する(現在のJSON出力の順序が仕様)。
  def test_top_level_key_order_is_fixed
    Dir.mktmpdir do |dir|
      keys = JSON.parse(build_bytes(dir, "examples/arithmetic.lm")).keys
      expected = %w[format format_version top_locals constants structs array_types enums block_types functions
                    instructions source]
      assert_equal expected, keys
    end
  end

  # 3節: すべての examples で2回の出力が一致し、絶対パスを含まない。
  def test_all_examples_deterministic
    Dir.mktmpdir do |dir|
      Dir[File.join(LumaTestHelper::ROOT, "examples/*.lm")].each do |example|
        rel = "examples/#{File.basename(example)}"
        a = build_bytes(dir, rel, out: "a.lbc")
        assert_equal a, build_bytes(dir, rel, out: "b.lbc"), rel
        refute_includes a, LumaTestHelper::ROOT, rel
      end
    end
  end
end

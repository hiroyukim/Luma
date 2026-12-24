# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "require_programs"

# Issue #20 の受け入れ条件「require循環を診断付きで拒否」とパスの拒否(脱出・絶対パス)・見つからない場合。
# 根拠: compiler_blueprint 3.6節(読込み: コンパイル時の静的読込み)、9節(requireパス)、12節(M7: 循環は拒否)、3.3節、ADR 0024。
class RequireRejectionM7Test < Minitest::Test
  include RequirePrograms

  # --- パスの拒否(ADR 0024 第2節。パス脱出・絶対パス・動的読込みは拒否) ---

  def test_escaping_absolute_and_malformed_paths_are_rejected_without_reading
    ["../x", "/etc/passwd", "a/../b", "./a", "a//b", "", "std", "std/", "A/b", "a.lm", "a b", "a\\b", "a/", "a-b",
     "~/a", "a/.b", "1a"].each do |path|
      loader, fs = new_loader(standard_files)
      text = "require #{path.inspect}\n#{main_of('1')}"
      diag = assert_raises(Luma::CompileError) { loader.load(entry_source(text)) }.diagnostic
      assert_equal "LUMA-T048", diag.code, path.inspect
      assert_equal path.inspect, span_text(text, diag), path.inspect
      assert_empty fs.reads, path.inspect
    end
  end

  def test_valid_path_shapes_are_accepted
    files = { "/proj/a_b/c1.lm" => MATH, "/std/a/b.lm" => "module Q\n  def f: Int\n    1\n  end\nend\n" }
    text = "require \"a_b/c1\"\nrequire \"std/a/b\"\n#{main_of('Math::square(2)')}"
    assert_equal 4, both_loaded(load_files(files, text).program).first.value
  end

  # --- 見つからない(T049) ---

  def test_missing_file_is_reported_at_the_path_literal
    text = "require \"util/missing\"\n#{main_of('1')}"
    diag = load_error(standard_files, text)
    assert_equal "LUMA-T049", diag.code
    assert_equal "\"util/missing\"", span_text(text, diag)
    assert_equal 0, diag.primary_span.source_id
  end

  def test_missing_file_inside_a_library_points_at_that_library
    files = standard_files("/proj/a.lm" => "require \"nope\"\n")
    diag = load_error(files, "require \"a\"\n#{main_of('1')}")
    assert_equal "LUMA-T049", diag.code
    assert_equal 1, diag.primary_span.source_id
  end

  # --- 循環(T050、12節) ---

  def test_direct_cycle_is_rejected
    files = { "/proj/a.lm" => "require \"b\"\n", "/proj/b.lm" => "require \"a\"\n" }
    diag = load_error(files, "require \"a\"\n#{main_of('1')}")
    assert_equal "LUMA-T050", diag.code
    assert_includes diag.message, "a -> b -> a"
    assert_equal 2, diag.primary_span.source_id # 循環を閉じる `require "a"` は b.lm にある
  end

  def test_self_require_is_rejected
    files = { "/proj/a.lm" => "require \"a\"\n" }
    diag = load_error(files, "require \"a\"\n#{main_of('1')}")
    assert_equal "LUMA-T050", diag.code
    assert_includes diag.message, "a -> a"
  end

  def test_three_file_cycle_is_rejected
    files = { "/proj/a.lm" => "require \"b\"\n", "/proj/b.lm" => "require \"c\"\n", "/proj/c.lm" => "require \"a\"\n" }
    diag = load_error(files, "require \"a\"\n#{main_of('1')}")
    assert_equal "LUMA-T050", diag.code
    assert_includes diag.message, "a -> b -> c -> a"
  end

  def test_requiring_the_entry_file_is_a_cycle
    files = { "/proj/a.lm" => "require \"main\"\n", ENTRY_PATH => "unused" }
    diag = load_error(files, "require \"a\"\n#{main_of('1')}")
    assert_equal "LUMA-T050", diag.code
  end

  def test_a_diamond_is_not_a_cycle
    files = { "/proj/a.lm" => "require \"d\"\n", "/proj/b.lm" => "require \"d\"\n",
              "/proj/d.lm" => "module D\n  def f: Int\n    7\n  end\nend\n" }
    program = load_files(files, "require \"a\"\nrequire \"b\"\n#{main_of('D::f()')}").program
    assert_equal 7, both_loaded(program).first.value
  end
end

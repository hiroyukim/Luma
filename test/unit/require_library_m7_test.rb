# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "require_programs"

# Issue #20 の受け入れ条件「ライブラリファイルのトップレベル任意処理を実行しない」と複数ファイルの診断位置。
# 根拠: compiler_blueprint 3.6節(読込み: コンパイル時の静的読込み)、9節(requireパス)、12節(M7: 循環は拒否)、3.3節、ADR 0024。
class RequireLibraryM7Test < Minitest::Test
  include RequirePrograms

  # --- ライブラリのトップレベル(3.3節、T051) ---

  def test_library_top_level_expression_is_rejected_and_not_run
    # 実行されるなら 0 除算のtrapになる。読込みの段階で診断になり、評価はされない。
    files = standard_files("/proj/bad.lm" => "1 / 0")
    diag = load_error(files, "require \"bad\"\n#{main_of('1')}")
    assert_equal "LUMA-T051", diag.code
    assert_equal 1, diag.primary_span.source_id
    assert_equal "1 / 0", "1 / 0".byteslice(diag.primary_span.start_byte, diag.primary_span.length)
  end

  def test_library_top_level_statements_are_rejected
    ["x = 1", "x: Int = 1", "puts(1)", "if true\n  1\nelse\n  2\nend", "while false\n  1\nend"].each do |body|
      diag = load_error(standard_files("/proj/bad.lm" => body), "require \"bad\"\n#{main_of('1')}")
      assert(diag.code == "LUMA-T051" || diag.code.start_with?("LUMA-P"), "#{body}: #{diag.code}")
    end
  end

  def test_library_definitions_are_not_executed
    # 定義の本体にtrapがあっても、呼ばなければ何も起きない。読込みは定義の登録だけ。
    lib = "module Boom\n  def f: Int\n    1 / 0\n  end\nend\n"
    program = load_files(standard_files("/proj/boom.lm" => lib), "require \"boom\"\n#{main_of('5')}").program
    assert_equal 5, both_loaded(program).first.value
  end

  def test_library_may_define_structs_enums_and_requires
    lib = "struct P\n  x: Int\nend\nenum Color\n  Red\n  Blue\nend\n"
    text = "require \"shapes\"\n#{main_of('P.new(x: 4).x')}"
    assert_equal 4, both_loaded(load_files({ "/proj/shapes.lm" => lib }, text).program).first.value
  end

  def test_empty_library_defines_nothing
    program = load_files({ "/proj/empty.lm" => "require \"util/math\"\n", "/proj/util/math.lm" => MATH },
                         "require \"empty\"\n#{main_of('Math::square(2)')}").program
    assert_equal 4, both_loaded(program).first.value
  end

  # --- 複数ファイルの診断(位置は元のファイル) ---

  def test_parse_error_in_a_library_names_that_file
    files = standard_files("/proj/bad.lm" => "def f(: Int\n")
    diag = load_error(files, "require \"bad\"\n#{main_of('1')}")
    assert diag.code.start_with?("LUMA-P")
    assert_equal 1, diag.primary_span.source_id
  end

  def test_duplicate_definitions_across_files_are_rejected
    files = standard_files("/proj/a.lm" => "def dup: Int\n  1\nend\n")
    text = "require \"a\"\ndef dup: Int\n  2\nend\n#{main_of('1')}"
    error = assert_raises(Luma::CompileError) { Luma::TypeChecker.new.check(load_files(files, text).program) }
    assert_equal "LUMA-T005", error.diagnostic.code
  end

  def test_unknown_function_in_a_library_is_reported_in_that_library
    files = standard_files("/proj/a.lm" => "module A\n  def f: Int\n    Math::cube(1)\n  end\nend\n#{MATH}")
    text = "require \"a\"\n#{main_of('A::f()')}"
    error = assert_raises(Luma::CompileError) { Luma::TypeChecker.new.check(load_files(files, text).program) }
    assert_equal "LUMA-T047", error.diagnostic.code
    assert_equal 1, error.diagnostic.primary_span.source_id
  end

  # --- 読み込まれていないrequire(T052) ---

  def test_require_not_passed_through_the_loader_is_rejected_by_the_resolver
    error = assert_raises(Luma::CompileError) { Luma::TypeChecker.new.check(parse(ENTRY)) }
    assert_equal "LUMA-T052", error.diagnostic.code
    assert_equal "require \"std/io\"", span_text(ENTRY, error.diagnostic)
  end

  def test_evaluator_also_rejects_unloaded_require
    error = assert_raises(Luma::CompileError) { Luma::Evaluator.new.evaluate(parse(ENTRY)) }
    assert_equal "LUMA-T052", error.diagnostic.code
  end
end

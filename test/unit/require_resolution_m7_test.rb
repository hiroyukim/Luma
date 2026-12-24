# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "require_programs"

# Issue #20 の受け入れ条件「標準ライブラリrootとプロジェクトrootのみから解決」「Rubyのrequireを使わない」「複数ファイル」。
# 根拠: compiler_blueprint 3.6節(読込み: コンパイル時の静的読込み)、9節(requireパス)、12節(M7: 循環は拒否)、3.3節、ADR 0024。
class RequireResolutionM7Test < Minitest::Test
  include RequirePrograms

  def test_std_path_resolves_under_the_std_root_and_others_under_the_project_root
    loader, fs = new_loader(standard_files)
    loader.load(entry_source)
    assert_equal ["/std/io.lm", "/proj/util/math.lm"], fs.reads
  end

  def test_std_path_never_falls_back_to_the_project_root
    files = { "/proj/std/io.lm" => IO_LIB, "/proj/util/math.lm" => MATH }
    diag = load_error(files)
    assert_equal "LUMA-T049", diag.code
    assert_equal "\"std/io\"", span_text(ENTRY, diag)
  end

  def test_project_path_never_falls_back_to_the_std_root
    files = { "/std/io.lm" => IO_LIB, "/std/util/math.lm" => MATH }
    assert_equal "LUMA-T049", load_error(files).code
  end

  def test_loaded_modules_are_resolved_by_the_resolver
    program = load_files(standard_files).program
    names = program.items.grep(Luma::AST::ModuleDef).map(&:name)
    assert_equal %w[IO Math], names
    assert_equal ENTRY_VALUE, both_loaded(program).first.value
  end

  def test_loaded_items_come_first_in_require_order_and_requires_are_removed
    program = load_files(standard_files).program
    assert_equal [Luma::AST::ModuleDef, Luma::AST::ModuleDef, Luma::AST::Def], program.items.map(&:class)
  end

  def test_sources_are_listed_by_span_source_id
    result = load_files(standard_files)
    assert_equal [ENTRY_PATH, "/std/io.lm", "/proj/util/math.lm"], result.sources.map(&:path)
    assert_equal [0, 1, 2], result.sources.map(&:id)
  end

  def test_a_file_required_twice_is_loaded_once
    files = standard_files("/proj/a.lm" => "require \"util/math\"\n", "/proj/b.lm" => "require \"util/math\"\n")
    text = "require \"a\"\nrequire \"b\"\nrequire \"util/math\"\n#{main_of('Math::square(3)')}"
    loader, fs = new_loader(files)
    result = loader.load(entry_source(text))
    assert_equal 1, fs.reads.count("/proj/util/math.lm")
    assert_equal 9, both_loaded(result.program).first.value
  end

  def test_nested_directories_and_dependencies_of_dependencies
    files = { "/proj/lib/a.lm" => "require \"lib/b\"\nmodule A\n  def f: Int\n    B::g() + 1\n  end\nend\n",
              "/proj/lib/b.lm" => "module B\n  def g: Int\n    10\n  end\nend\n" }
    result = load_files(files, "require \"lib/a\"\n#{main_of('A::f()')}")
    assert_equal 11, both_loaded(result.program).first.value
  end

  def test_a_program_without_require_is_unchanged
    text = main_of("1 + 2")
    program = load_files({}, text).program
    assert_equal 3, both_loaded(program).first.value
  end

  def test_expression_program_without_require_is_unchanged
    assert_equal 3, both_loaded(load_files({}, "1 + 2").program).first.value
  end

  def test_only_the_injected_file_system_is_used_for_reading
    loader, fs = new_loader(standard_files)
    loader.load(entry_source)
    assert_equal 2, fs.reads.length # Rubyのrequire/loadや実ファイルは触らない
  end

  def test_a_ruby_library_name_is_not_a_luma_module
    diag = load_error({}, "require \"json\"\n#{main_of('1')}")
    assert_equal "LUMA-T049", diag.code
  end
end

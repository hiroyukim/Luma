# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "fileutils"
require "m8_module_programs"

# Issue #43 受け入れ条件2・3・4(複数ファイルの `luma run --via ...` がAST経路と一致、位置と診断、H001)。
# 根拠: compiler_blueprint 第9節・第12節、ADR 0024・0047。別プロセスで stdout・stderr・終了コードを確かめる。
class IRModuleCLIM8Test < Minitest::Test
  include LumaTestHelper

  VIAS = %w[mir mir-interp ssa ssa-interp opt opt-interp].freeze

  def with_project(files)
    Dir.mktmpdir("luma-m8mod") do |dir|
      files.each do |name, text|
        path = File.join(dir, name)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, text)
      end
      yield dir
    end
  end

  def project
    { "main.lm" => M8ModulePrograms::GEO_MAIN, "lib/geo.lm" => M8ModulePrograms::GEO,
      "util/math.lm" => RequirePrograms::MATH }
  end

  def test_every_via_matches_the_ast_route_on_a_multi_file_program
    with_project(project) do |dir|
      main = File.join(dir, "main.lm")
      expected = run_luma("run", main)
      assert_equal ["#{M8ModulePrograms::GEO_VALUE}\n", "", 0], expected
      VIAS.each { |via| assert_equal expected, run_luma("run", main, "--via", via), via }
    end
  end

  def test_trap_in_a_library_matches_across_routes
    with_project(project.merge("main.lm" => M8ModulePrograms::TRAP_MAIN)) do |dir|
      main = File.join(dir, "main.lm")
      expected = run_luma("run", main)
      assert_equal 1, expected.last
      assert_match(/LUMA-R001/, expected[1])
      VIAS.each { |via| assert_equal expected, run_luma("run", main, "--via", via), via }
    end
  end

  def test_shipped_requires_example_matches_on_every_via
    expected = run_luma("run", "examples/requires/main.lm")
    assert_equal ["32\n", "", 0], expected
    VIAS.each { |via| assert_equal expected, run_luma("run", "examples/requires/main.lm", "--via", via), via }
  end

  def test_hir_and_ir_show_qualified_names_and_the_library_file_in_spans
    out, err, code = run_luma("hir", "examples/requires/main.lm")
    assert_equal [0, ""], [code, err]
    assert_match(/^function Shapes::area#s\d+/, out)
    assert_match(/#\d+\[\d+,\d+\)/, out)
    out, err, code = run_luma("ir", "examples/requires/main.lm", "--opt")
    assert_equal [0, ""], [code, err]
    assert_match(/^function Util::twice#s\d+/, out)
  end

  def test_cycle_is_rejected_on_the_mir_route
    with_project("main.lm" => "require \"a\"\ndef main: Int\n  1\nend\n", "a.lm" => "require \"b\"\n",
                 "b.lm" => "require \"a\"\n") do |dir|
      out, err, code = run_luma("run", File.join(dir, "main.lm"), "--via", "mir")
      assert_equal [2, ""], [code, out]
      assert_match(%r{/b\.lm:1:1: error\[LUMA-T050\]}, err)
    end
  end

  def test_h001_in_a_library_names_the_library_file
    lib = "def bad: Int\n  a = [1]\n  a.each do |v|\n    n = host_close(1)\n  end\n  1\nend\n"
    with_project("main.lm" => "require \"lib\"\ndef main: Int\n  1\nend\n", "lib.lm" => lib) do |dir|
      out, err, code = run_luma("run", File.join(dir, "main.lm"), "--via", "mir")
      assert_equal [2, ""], [code, out]
      assert_match(%r{/lib\.lm:\d+:\d+: error\[LUMA-H001\]}, err)
    end
  end

  def test_std_io_and_fs_are_h001_on_the_mir_route_but_run_on_ast
    _, err, code = run_luma("run", "examples/lines/main.lm", "--via", "mir")
    assert_equal 2, code
    # puts(stdlib/io.lm)が先に見つかる。puts は fd 1 への書込み(ADR 0071)で、最初に未対応と分かるのは Bytes 型(`bytes = to_bytes(...)`)。
    # read_text も fd 経由(stdlib/file.lm、ADR 0070)で、fs.lm の札の組込みはもう無い。
    assert_match(%r{stdlib/io\.lm:\d+:\d+: error\[LUMA-H001\].*Bytes}, err)
    main = "require \"std/io\"\ndef main: Unit\n  puts(\"hi\")\nend\n"
    with_project("main.lm" => main) do |dir|
      out, _, code = run_luma("run", File.join(dir, "main.lm"))
      assert_equal [0, "hi\n"], [code, out]
      _, err, code = run_luma("run", File.join(dir, "main.lm"), "--via", "mir")
      assert_equal 2, code
      assert_match(%r{stdlib/io\.lm:\d+:\d+: error\[LUMA-H001\].*Bytes}, err)
    end
  end
end

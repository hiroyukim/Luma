# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "require_programs"

# 参照評価器とVMの一致(CLAUDE.md第7節)。読み込んだ複数ファイルのプログラムで値とtrapを比べる。
class RequireDifferentialM7Test < Minitest::Test
  include RequirePrograms

  def test_values_agree_for_multi_file_programs
    ref, vm = both_loaded(load_files(standard_files).program)
    assert_equal ENTRY_VALUE, ref.value
    assert_equal ref.value, vm.value
  end

  def test_traps_agree_for_multi_file_programs
    lib = "module Z\n  def f(x: Int): Int\n    10 / x\n  end\nend\n"
    ref, vm = both_loaded(load_files({ "/proj/z.lm" => lib }, "require \"z\"\n#{main_of('Z::f(0)')}").program)
    assert ref.trapped?
    assert vm.trapped?
    assert_equal ref.trap.code, vm.trap.code
    assert_equal 1, vm.trap.primary_span.source_id # trapの位置は z.lm を指す
  end

  def test_structs_and_enums_from_libraries_agree
    lib = "struct P\n  x: Int\n  y: Int\nend\nmodule Geo\n  def sum(p: P): Int\n    p.x + p.y\n  end\nend\n"
    text = "require \"geo\"\n#{main_of('Geo::sum(P.new(x: 3, y: 4))')}"
    ref, vm = both_loaded(load_files({ "/proj/geo.lm" => lib }, text).program)
    assert_equal [7, 7], [ref.value, vm.value]
  end
end

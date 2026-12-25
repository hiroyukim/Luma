# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "m8_module_programs"

# Issue #43: module/require のMIR化(ライブラリ層)。根拠: compiler_blueprint 第9節・第12節 M8、ADR 0023・0024・0047。
class M8ModuleTest < Minitest::Test
  include M8ModulePrograms

  # 受け入れ条件1: ロード済みmoduleが、名前解決後の平坦な関数表(`Geo::sum` など)としてHIRへ下がる。
  def test_hir_function_table_is_flat_with_qualified_names
    names = hir_of(loaded).functions.map(&:name)
    assert_equal %w[Geo::sum Geo::ratio Geo::total Math::square main], names
    assert_equal "main", hir_of(loaded).functions.find { |f| f.symbol == hir_of(loaded).main }.name
  end

  def test_module_main_is_not_the_entry
    files = standard_files("/proj/lib/m.lm" => "module M\n  def main: Int\n    99\n  end\nend\n")
    result = load_files(files, "require \"lib/m\"\ndef main: Int\n  M::main() + 1\nend\n")
    hir = hir_of(result)
    assert_equal %w[M::main main], hir.functions.map(&:name)
    assert_equal "main", hir.functions.find { |f| f.symbol == hir.main }.name
    assert_equal 100, run_interp_of(mir_of(result)).value
  end

  # 受け入れ条件3(ライブラリ層): 参照評価器・非最適化VM・最適化VMで値が一致する。
  def test_all_routes_agree_on_value
    routes = all_routes(loaded)
    assert(routes.values.all? { |r| r.value == GEO_VALUE && !r.trapped? }, routes.transform_values(&:value).inspect)
  end

  def test_all_routes_agree_on_trap
    routes = all_routes(loaded(TRAP_MAIN))
    assert(routes.values.all?(&:trapped?))
    assert_equal ["LUMA-R001"], routes.values.map { |r| r.trap.code }.uniq
  end

  # 受け入れ条件2: Spanがファイルごとに保たれる。ライブラリの関数のspanは、入口と別のsource_idを持つ。
  def test_function_spans_keep_the_source_id_of_each_file
    result = loaded
    by_name = hir_of(result).functions.to_h { |f| [f.name, f.span.source_id] }
    assert_equal 0, by_name["main"]
    assert_equal result.sources.index { |s| s.path.end_with?("lib/geo.lm") }, by_name["Geo::sum"]
    assert_equal result.sources.index { |s| s.path.end_with?("util/math.lm") }, by_name["Math::square"]
    refute_equal by_name["main"], by_name["Math::square"]
  end

  def test_hir_printer_shows_the_file_only_for_non_entry_spans
    text = Luma::HIR::Printer.new.print(hir_of(loaded))
    assert_match(/^function Math::square#s\d+/, text)
    assert_match(/binary mul : Int\(t0\) #\d+\[\d+,\d+\)/, text)
    assert_match(/call Geo::sum#s\d+ : Int\(t0\) \[\d+,\d+\)/, text) # 入口のspanは従来のまま
  end

  # 受け入れ条件1: 循環requireは従来どおり拒否(T050)。MIR化の前に止まる。
  def test_require_cycle_is_still_rejected
    err = load_error({ "/proj/a.lm" => "require \"b\"\n", "/proj/b.lm" => "require \"a\"\n" }, "require \"a\"\n")
    assert_equal "LUMA-T050", err.code
  end

  # 受け入れ条件4: Hostを使う標準ライブラリ(host_*)は範囲外。H001で、Spanはライブラリのファイル(source_id != 0)を指す。
  def test_host_builtin_in_a_library_is_h001_in_the_library_file
    lib = "module Std::IO\n  def puts(value: String): Unit\n    host_write_line(value)\n  end\nend\n"
    result = load_files({ "/proj/lib/io.lm" => lib }, "require \"lib/io\"\ndef main: Unit\n  Std::IO.puts(\"x\")\nend\n")
    e = assert_raises(Luma::CompileError) { mir_of(result) }
    assert_equal "LUMA-H001", e.diagnostic.code
    assert_equal 1, e.diagnostic.primary_span.source_id
    assert_match(/host_write_line/, e.diagnostic.message)
  end

  # #41(ADR 0044)のマージ後: モジュール内のジェネリックな関数も単相化した実体が平坦な関数表に載る。
  def test_generic_function_in_a_module_is_lowered_after_merge_of_generics
    lib = "module G\n  def id[T](x: T): T\n    x\n  end\nend\n"
    result = load_files({ "/proj/g.lm" => lib }, "require \"g\"\ndef main: Int\n  G::id[Int](1)\nend\n")
    assert_equal 1, Luma::VM.new.run(Luma::MIR::BytecodeGen.new.generate(mir_of(result))).value
  end
end

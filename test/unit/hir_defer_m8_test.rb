# frozen_string_literal: true

require "m8_defer_helpers"
require "m8_defer_programs"

# Issue #39 受け入れ条件1(deferのHIR: 登録時に写すローカル(captures)と、本体の中だけのローカルの区別、Span、表示)。
# 根拠: ADR 0020(本体は登録時のローカルの写しを見る。登録より前に代入済みの名前だけ読める)、ADR 0048、compiler_blueprint 10節。
class HIRDeferM8Test < Minitest::Test
  include M8DeferHelpers

  SRC = M8DeferPrograms.src(
    "def work(acc: Array[Int], n: Int): Int", "  x = n + 1", "  defer do", "    y = x * 2",
    "    acc.set(0, acc[0] + y)", "  end", "  defer do", "    acc.set(0, acc[0] + 1)", "  end", "  x = 100", "  x",
    "end"
  ) + M8DeferPrograms.main("acc = [0]", "work(acc, 4)")

  def names(program, symbols)
    locals = program.functions.first.locals
    symbols.map { |symbol| locals.find { |local| local.symbol == symbol }.name }
  end

  def test_captures_are_the_pre_declared_names_the_body_reads_and_locals_are_body_only
    first, second = hir_defers(SRC)
    program = hir(SRC)
    assert_equal %w[acc x], names(program, first.captures).sort # y は本体の中で作る名前
    assert_equal %w[y], first.locals.map(&:name)
    assert_equal %w[acc], names(program, second.captures)
    assert_equal program.types.id_of(:Unit), first.type
  end

  def test_span_covers_defer_through_end
    first = hir_defers(SRC).first
    finish = SRC.index("end", SRC.index("acc.set(0, acc[0] + y)")) + 3
    assert_equal [SRC.index("defer do"), finish], bytes_of(first.span)
  end

  # 登録時に未代入かもしれない名前は、本体が先に代入するなら写さない(登録時に読むと未代入の読出しになる)。
  def test_name_assigned_in_the_body_before_it_is_read_is_not_captured
    text = M8DeferPrograms::VALUES.fetch("body assigns an outer unassigned name before reading it").first
    node = hir_defers(text).first
    assert_equal ["acc"], names(hir(text), node.captures)
    assert_equal ["z"], node.locals.map(&:name)
  end

  def test_hir_printer_shows_defer_with_captures
    out = Luma::HIR::Printer.new.print(hir(SRC))
    assert_match(/^\s+defer\(captures: acc#s\d+, x#s\d+\) : Unit\(t2\)/, out)
  end

  def test_open_and_close_resource_are_builtin_calls_in_the_hir
    text = defer_prog("", "h = open_resource(\"x\")\nclose_resource(h)\n0")
    names = []
    Luma::HIR::Walk.each(hir(text).functions.first.body) do |node|
      names << node.name if node.is_a?(Luma::HIR::BuiltinCall)
    end
    assert_equal %w[open_resource close_resource], names
  end
end

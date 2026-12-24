# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"
require_relative "mir_enum_gc_m8_test"

# Issue #34 受け入れ条件5(GCのルート漏れの回帰: 戻り値・呼出し引数・腕の束縛・payloadに後から入れた値・共有)。
# 根拠: compiler_blueprint 7節、CLAUDE.md 第7節(GCのルートには待機中の値・戻り値を含む)、ADR 0014、ADR 0039 第5節。
class MIREnumGCRootsM8Test < Minitest::Test
  include M8Helpers

  NESTED = MIREnumGCM8Test::NESTED

  # 呼び先のフレームを捨てた後は、返された列挙値の参照だけが残る。payloadの文字列・配列は列挙値のfieldsからだけ辿れる
  # (戻り値と、payloadの走査の両方が正しくないと、後続の割当てで回収されて壊れる)。
  RETURNED = "enum Box\n  Full(Array[Int], String)\n  Void\nend\ndef make: Box\n  Full([1, 2], \"a\#{1}\")\nend\n" \
             "def main: Int\n  case make()\n  in Full(xs, s)\n    t = \"\#{s}\#{s}\"\n    " \
             "bytesize(t) * 10 + xs[1] + bytesize(s)\n  " \
             "else\n    0\n  end\nend\n"

  def test_returned_enum_and_its_payload_stay_rooted_after_the_callee_frame_is_gone
    expected = run_reference(RETURNED).value
    assert_equal 44, expected
    assert_equal expected, run_mir_interp_gc(RETURNED).first.value
    assert_equal expected, run_mir_vm_gc(RETURNED).first.value
  end

  def test_enum_argument_built_in_the_call_stays_rooted
    text = "enum Msg\n  Text(String)\n  Quit\nend\ndef f(m: Msg): Int\n  case m\n  in Text(s)\n    " \
           "t = \"\#{s}!\"\n    bytesize(t)\n  else\n    0\n  end\nend\ndef main: Int\n  f(Text(\"ab\#{1}\"))\nend\n"
    expected = run_reference(text).value
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 腕で束縛した payload(文字列)を、腕の中の後続の割当てが回収しない。
  def test_binding_is_rooted_while_the_arm_allocates
    text = "enum Msg\n  Text(String)\n  Quit\nend\ndef main: Int\n  case Text(\"ab\#{1}\")\n  in Text(s)\n    " \
           "a = \"\#{s}x\"\n    b = \"\#{s}y\"\n    bytesize(a) * 10 + bytesize(b) + bytesize(s) * 100\n  else\n    " \
           "0\n  end\nend\n"
    expected = run_reference(text).value
    assert_equal 344, expected
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 配列payloadに後から入れた文字列が、列挙値を経由して生きている。
  def test_array_payload_pushed_after_construction_is_traced_through_the_enum
    text = "enum H\n  Has(Array[String])\n  No\nend\ndef main: Int\n  h = Has([\"o\"])\n  i = 0\n  while i < 4\n    " \
           "case h\n    in Has(xs)\n      xs.push(\"n\#{i}\")\n    else\n      ()\n    end\n    i = i + 1\n  end\n  " \
           "case h\n  in Has(xs)\n    bytesize(xs[0]) + bytesize(xs[4]) * 10\n  else\n    0\n  end\nend\n"
    expected = run_reference(text).value
    assert_equal 21, expected
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  # 同じ内側の列挙値を2つの外側が共有しても、1回だけ生きていて壊れない。
  def test_shared_inner_enum_is_reachable_through_both_outer_values
    text = "enum T\n  Leaf(Int)\n  Pair(T, T)\nend\ndef v(t: T): Int\n  case t\n  in Leaf(n)\n    n\n  " \
           "in Pair(a, b)\n    " \
           "v(a) * 10 + v(b)\n  end\nend\ndef main: Int\n  p = Leaf(4)\n  w = Pair(p, p)\n  x = [w]\n  " \
           "v(x[0]) + v(p)\nend\n"
    expected = run_reference(text).value
    assert_equal 48, expected
    assert_equal expected, run_mir_interp_gc(text).first.value
    assert_equal expected, run_mir_vm_gc(text).first.value
  end

  def test_garbage_is_reclaimed_after_the_run
    _result, heap = run_mir_interp_gc(M8EnumPrograms::VALUES.fetch("enum reassigned in a loop").first, stress: false)
    heap.collect
    assert_equal 0, heap.size
  end

  def test_interpreter_leaves_no_temp_roots
    _result, heap = run_mir_interp_gc(NESTED)
    assert_equal 0, heap.temp_root_count
  end

  def test_enum_in_the_heap_materializes_to_an_enum_value
    heap = Luma::Heap.new
    inner = heap.allocate_enum("Option[Int]", "Some", [1])
    value = heap.materialize(heap.allocate_enum("Option[Option[Int]]", "Some", [inner]))
    assert_equal Luma::EnumValue.new("Option", "Some", [Luma::EnumValue.new("Option", "Some", [1])]), value
  end
end

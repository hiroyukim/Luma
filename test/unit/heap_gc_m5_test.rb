# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "heap_helpers"

# Issue #15: 統計、参照の検出、Host一時ルート漏れ、stress/しきい値。根拠: compiler_blueprint 7節、ADR 0014。
class HeapGCM5Test < Minitest::Test
  include HeapHelpers

  # 7節: 統計(回収前後のオブジェクト数、走査数、回収数、論理バイト数、停止時間)。
  def test_statistics_of_one_cycle
    kept = @heap.allocate_string("héllo") # 論理バイト数は UTF-8 のバイト数(6)
    @heap.allocate_string("xx")
    @heap.allocate_struct("P", [1, 2, 3]) # 論理バイト数は 8 * フィールド数(24)
    @roots.stack << kept
    cycle = @heap.collect
    assert_equal [3, 1, 1, 2], [cycle.before, cycle.after, cycle.scanned, cycle.reclaimed]
    assert_equal [6 + 2 + 24, 6, 1_000_000], [cycle.bytes_before, cycle.bytes_after, cycle.pause_ns]
    assert_totals(cycle)
  end

  def assert_totals(cycle)
    stats = @heap.stats
    assert_equal [3, 1, 2], [stats.allocations, stats.collections, stats.reclaimed]
    assert_equal [cycle], stats.cycles
    assert_equal 1_000_000, stats.pause_ns
    assert_includes stats.to_s, "reclaimed=2"
  end

  # 7節: 回収済みIDや未割当てIDの参照は検出できる(再利用しないので曖昧にならない)。
  def test_dangling_reference_is_detected
    ref = @heap.allocate_string("a")
    @heap.collect
    assert_raises(Luma::Heap::DanglingRef) { @heap.fetch(ref) }
    assert_raises(Luma::Heap::DanglingRef) { @heap.fetch(Luma::ObjRef.new(999)) }
  end

  # 7節: Host呼出しが割当て中にGCを起こす場合、Rubyのローカル変数にしかないObjRefは
  # 一時ルートに登録する。登録漏れは(stressで)回収され、参照時にDanglingRefで検出される。
  def test_host_temp_root_leak_is_detected_under_stress
    heap = Luma::Heap.new(stress: true)
    leaked = heap.allocate_string("first")
    heap.allocate_string("second") # 毎割当て回収: firstは未登録なので回収される
    assert_raises(Luma::Heap::DanglingRef) { heap.string(leaked) }

    safe = heap.allocate_string("first")
    heap.with_temp_roots(safe) { heap.allocate_string("second") }
    assert_equal "first", heap.string(safe)
  end

  # 一時ルートはブロックを抜けたら(例外でも)外れる。外れ忘れ=漏れを数えて検出できる。
  def test_temp_roots_are_released_even_on_error
    ref = @heap.allocate_string("a")
    assert_raises(RuntimeError) { @heap.with_temp_roots(ref) { raise "boom" } }
    assert_equal 0, @heap.temp_root_count
    @heap.with_temp_roots(ref) { assert_equal 1, @heap.temp_root_count }
  end

  # stress modeは毎割当て回収する。直前に割当てた新オブジェクトは回収されない。
  def test_stress_collects_on_every_allocation
    heap = Luma::Heap.new(stress: true)
    3.times { heap.allocate_string("x") }
    assert_equal 3, heap.stats.collections
    assert_equal 1, heap.size
  end

  # しきい値モード: しきい値に達したら自動回収し、生存数の2倍へしきい値を伸ばす。
  def test_threshold_triggers_automatic_collection
    heap = Luma::Heap.new(threshold: 4)
    10.times { heap.allocate_string("x") }
    assert_operator heap.stats.collections, :>=, 1
    assert_operator heap.size, :<, 10
  end

  def test_materialize_resolves_nested_refs
    name = @heap.allocate_string("Ada")
    user = @heap.allocate_struct("User", [name, 30])
    value = @heap.materialize(user)
    assert_equal Luma::StructValue.new("User", ["Ada", 30]), value
    assert_equal 5, @heap.materialize(5)
  end
end

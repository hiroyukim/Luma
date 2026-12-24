# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "heap_helpers"

# Issue #15 受け入れ条件: 自作ヒープ・ObjRef・マーク&スイープGC(Heap APIレベル)。
# 根拠: compiler_blueprint 7節、CLAUDE.md 7節、ADR 0014。
class HeapM5Test < Minitest::Test
  include HeapHelpers

  # 7節: 即値とObjRef(id)を明示的に区別する。
  def test_objref_is_distinct_from_immediates
    ref = @heap.allocate_string("a")
    assert_instance_of Luma::ObjRef, ref
    refute_equal ref.id, ref
    refute_kind_of Integer, ref
    refute_equal Luma::ObjRef.new(1), 1
    assert ref.frozen?
  end

  # 7節: IDは初期版では再利用しない(回収後も増え続ける)。
  def test_ids_are_never_reused
    first = @heap.allocate_string("a")
    @heap.collect
    refute @heap.live?(first)
    second = @heap.allocate_string("b")
    assert_operator second.id, :>, first.id
  end

  # 7節: 割当ては単一のHeap APIを通す(種類ごとの割当ては全て allocate 経由)。
  def test_single_allocation_entry_point
    seen = []
    heap = Class.new(Luma::Heap) do
      define_method(:allocate) do |*args, **kw|
        seen << args.first
        super(*args, **kw)
      end
    end.new
    heap.allocate_string("s")
    heap.allocate_bytes("b".b)
    heap.allocate_struct("User", [1])
    heap.allocate_array([1])
    assert_equal %i[string bytes struct array], seen
    assert_raises(ArgumentError) { heap.allocate(:bogus) }
  end

  # 7節: マークは明示的worklist。Ruby再帰なら溢れる深さの連鎖でも走査できる。
  def test_mark_uses_explicit_worklist_not_recursion
    @heap = Luma::Heap.new(threshold: 1_000_000) # 構築中に自動回収させない
    @heap.add_root_source(@roots)
    head = @heap.allocate_struct("Node", [0])
    100_000.times { head = @heap.allocate_struct("Node", [head]) }
    @roots.stack << head
    cycle = @heap.collect
    assert_equal 100_001, cycle.scanned
    assert_equal 0, cycle.reclaimed
    assert_equal 100_001, @heap.size
  end

  # 7節: ルートは値スタック・ローカル・グローバル・Host一時ルート。外れると回収される。
  def test_each_root_kind_keeps_objects_alive
    roots = { stack: @roots.stack, locals: @roots.locals, globals: @roots.globals }
    refs = roots.transform_values { |group| @heap.allocate_string("x").tap { |r| group << r } }
    host = @heap.allocate_string("h")
    @heap.with_temp_roots(host) do
      @heap.collect
      assert((refs.values + [host]).all? { |r| @heap.live?(r) })
    end
  end

  def test_released_roots_are_collected
    host = @heap.allocate_string("h")
    @roots.stack << @heap.allocate_string("s")
    @heap.with_temp_roots(host) { @heap.collect }
    @heap.collect
    refute @heap.live?(host)
    @roots.stack.clear
    @heap.collect
    assert_equal 0, @heap.size
  end

  # 7節: 生存オブジェクトを保持する(ルートから到達できる子も)。
  def test_reachable_children_survive
    inner = @heap.allocate_string("inner")
    outer = @heap.allocate_struct("Box", [inner, 7])
    garbage = @heap.allocate_string("garbage")
    @roots.stack << outer
    @heap.collect
    assert @heap.live?(inner)
    assert @heap.live?(outer)
    refute @heap.live?(garbage)
  end

  # 7節・受け入れ条件: 循環ゴミを回収する。構造体は不変なので循環はHeap APIで作る。
  def test_unreachable_cycle_is_collected_and_reachable_cycle_is_kept
    a = @heap.allocate_struct("N", [0])
    b = @heap.allocate_struct("N", [a])
    @heap.write_field(a, 0, b)
    c = @heap.allocate_struct("N", [0])
    d = @heap.allocate_struct("N", [c])
    @heap.write_field(c, 0, d)
    @roots.stack << c
    cycle = @heap.collect
    assert_equal 2, cycle.reclaimed
    refute @heap.live?(a)
    refute @heap.live?(b)
    assert @heap.live?(c)
    assert @heap.live?(d)
  end
end

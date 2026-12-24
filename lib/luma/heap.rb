# frozen_string_literal: true

require_relative "obj_ref"
require_relative "heap/stats"
require_relative "heap/arrays"
require_relative "heap/enums"
require_relative "host/clock"

module Luma
  # 自作ヒープ(ADR 0014)。非移動・停止型のマーク&スイープGC(設計書7節)。
  # id → HeapObject の表で、IDは再利用しない。割当ては必ず #allocate を通る。
  # Rubyオブジェクトの実際の解放はRubyのGCが行い、ここで決めるのは対象言語上の寿命。
  class Heap
    include Arrays
    include Enums

    # kind は :string / :bytes / :struct / :array / :enum。payload は文字列の内容・構造体名・enum の [型名, 変種名]。fields はObjRefか即値の列。
    HeapObject = Struct.new(:id, :kind, :payload, :fields, :marked)

    KINDS = %i[string bytes struct array enum].freeze
    WORD = 8 # 構造体の論理バイト数: フィールド1個あたり(ADR 0014。Rubyの実メモリ量ではない)
    DEFAULT_THRESHOLD = 1024

    # 回収済み・未割当てのIDを参照した(Host一時ルートの登録漏れなど)。実装の欠陥で、利用者のtrapではない。
    class DanglingRef < StandardError; end

    attr_reader :stats

    def initialize(stress: false, threshold: DEFAULT_THRESHOLD, clock: Host::Clock.new)
      @objects = {}
      @next_id = 1
      @stress = stress
      @base_threshold = threshold
      @threshold = threshold
      @clock = clock
      @root_sources = []
      @temp_roots = []
      @stats = Stats.new
    end

    def add_root_source(source) = @root_sources << source

    # 割当ての唯一の入口。回収は割当て前(安全点)に行うので、新しいオブジェクトは回収されない。
    # 呼出し側は、まだ参照元に載っていない既存のObjRefを一時ルートに登録してから呼ぶ。
    def allocate(kind, payload: nil, fields: [])
      raise ArgumentError, "unknown heap kind: #{kind.inspect}" unless KINDS.include?(kind)

      collect if @stress || @objects.size >= @threshold
      ref = ObjRef.new(@next_id)
      @next_id += 1
      # 配列だけは要素を書き換えるので凍結しない(ADR 0017)。他の種別は不変。
      @objects[ref.id] = HeapObject.new(ref.id, kind, payload, kind == :array ? fields.dup : fields.dup.freeze, false)
      @stats.allocations += 1
      ref
    end

    def allocate_string(text) = allocate(:string, payload: text.dup.freeze)

    def allocate_bytes(bytes) = allocate(:bytes, payload: bytes.dup.freeze)

    def allocate_struct(type_name, fields) = allocate(:struct, payload: type_name.dup.freeze, fields: fields)

    def fetch(ref)
      @objects.fetch(ref.id) { raise DanglingRef, "dangling reference #{ref} (collected or never allocated)" }
    end

    def string(ref) = fetch(ref).payload

    def fields(ref) = fetch(ref).fields

    def live?(ref) = @objects.key?(ref.id)

    def size = @objects.size

    # Hostの処理がRubyのローカル変数にだけ持つObjRefを、ブロックの間だけルートにする(設計書7節)。
    def with_temp_roots(*values)
      @temp_roots.concat(values)
      yield
    ensure
      values.each { @temp_roots.pop }
    end

    def temp_root_count = @temp_roots.length

    # 実行結果などをRubyの値へ戻す。ObjRefはString/Bytes/StructValueになる。
    def materialize(value)
      return value unless value.is_a?(ObjRef)

      object = fetch(value)
      return object.fields.map { |f| materialize(f) } if object.kind == :array
      return materialize_enum(object) if object.kind == :enum
      return object.payload if object.kind != :struct

      StructValue.new(object.payload, object.fields.map { |f| materialize(f) })
    end

    def collect
      started = @clock.monotonic_ns
      before = @objects.size
      bytes_before = logical_bytes
      scanned = mark
      reclaimed = sweep
      @threshold = [@base_threshold, @objects.size * 2].max
      @stats.record(Stats::Cycle.new(before: before, after: @objects.size, scanned: scanned, reclaimed: reclaimed,
                                     bytes_before: bytes_before, bytes_after: logical_bytes,
                                     pause_ns: @clock.monotonic_ns - started))
    end

    private

    # 明示的worklistで、ルートから到達できるオブジェクトに印を付ける。走査したオブジェクト数を返す。
    def mark
      worklist = []
      each_root { |value| push_ref(worklist, value) }
      scanned = 0
      until worklist.empty?
        object = worklist.pop
        scanned += 1
        object.fields.each { |value| push_ref(worklist, value) }
      end
      scanned
    end

    def push_ref(worklist, value)
      return unless value.is_a?(ObjRef)

      object = fetch(value)
      return if object.marked

      object.marked = true
      worklist << object
    end

    def each_root(&block)
      @root_sources.each { |source| source.each_gc_root(&block) }
      @temp_roots.each(&block)
    end

    def sweep
      dead = @objects.reject { |_, object| object.marked }
      dead.each_key { |id| @objects.delete(id) }
      @objects.each_value { |object| object.marked = false }
      dead.size
    end

    def logical_bytes
      @objects.each_value.sum do |object|
        %i[struct array enum].include?(object.kind) ? WORD * object.fields.length : object.payload.bytesize
      end
    end
  end
end

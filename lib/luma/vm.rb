# frozen_string_literal: true

require_relative "int_math"
require_relative "execution_result"
require_relative "bytecode/verifier"
require_relative "vm/array_ops"
require_relative "vm/map_ops"
require_relative "vm/bytes_ops"
require_relative "vm/value_ops"
require_relative "vm/gc_roots"
require_relative "vm/defers"
require_relative "vm/calls"
require_relative "vm/blocks"
require_relative "vm/host_ops"
require_relative "vm/tracing"

module Luma
  # スタックVM。実行前に必ずVerifierで検証し、不正なバイトコードはCompileError(LUMA-V0xx)で拒否する(trapとは区別する)。
  # 値スタックは全フレームで共有し、フレームはローカルと戻り先を持つ。最下段のフレームは入口コード用で、
  # 関数フレームの数が再帰の深さ(上限 MAX_CALL_DEPTH、超過はtrap LUMA-R002)。
  # traceはIOを渡したときだけ出力し、結果には影響しない。
  class VM
    include ValueOps
    include GCRoots
    include Defers
    include Calls
    include Blocks
    include HostOps
    include Tracing

    # baseは呼出し時(引数を取り出した後)の値スタックの深さ。RETURN_UNWINDが、これより上の値を捨てるのに使う。
    # defersは登録済みのdefer(Deferred)の列で、末尾が最後に登録したもの。parkedは、deferの本体の実行中に
    # 退避している本来のローカル(GCのルートとして数える)。どちらも、使うまでnil(呼出しごとの割当てを避ける)。
    Frame = Struct.new(:function, :locals, :return_pc, :base, :defers, :parked)

    # 登録されたdeferの本体の入口と、登録時点のローカルの写し(参照は共有、ObjRefはそのまま)。
    Deferred = Struct.new(:entry, :locals)

    # 固定表の演算子名だけを使う(利用者入力から演算子名を作らない)。
    ARITHMETIC = {
      ADD: :+, SUB: :-, MUL: :*, EQ: :==, NE: :!=, LT: :<, LE: :<=, GT: :>, GE: :>=
    }.freeze

    COMPOUND = (%i[NEW_STRUCT GET_FIELD NEW_ARRAY INDEX_GET ARRAY_PUSH ARRAY_SET ARRAY_LEN ARRAY_POP
                   NEW_VARIANT IS_VARIANT GET_VARIANT_FIELD] + MapOps::OPCODES).freeze

    CONTROL = %i[JUMP JUMP_IF_FALSE CALL RETURN RETURN_UNWIND DEFER MAKE_BLOCK CALL_BLOCK BLOCK_END].freeze

    # heap を渡すとGCの設定(stressなど)を変えられる。実行ごとに新しいヒープを使うなら省略する。
    # resourcesはHost経由の資源の窓口(ADR 0020)。テストは偽I/Oを注入する。
    # console・text_filesは標準出力とテキスト読込みの窓口(ADR 0025)。
    # record_historyを真にしたときだけ、各命令後の値スタックの写しをstack_historyに残す(ADR 0053)。
    # 写しは命令数と配列の大きさに比例して時間とメモリを使うので、既定では残さない。--traceは履歴を使わない。
    # 資源の窓口はそれぞれ差し替え対象なので、キーワードで受ける(個別に1行だけ上限を外す)。
    def initialize(trace: nil, heap: nil, resources: Host::Resources.new, console: Host::Console.new, # rubocop:disable Metrics/ParameterLists
                   text_files: Host::TextFiles.new(Host::FileSystem.new), record_history: false)
      @trace = trace
      @record_history = record_history
      @resources = resources
      @console = console
      @text_files = text_files
      @heap = (heap || Heap.new).tap { |h| h.add_root_source(self) }
    end

    def run(program)
      Bytecode::Verifier.new.verify(program)
      @stack = []
      @frames = [new_frame(nil, Array.new(program.top_locals), nil, 0)]
      @history = []
      execute(program)
    rescue Trap => e
      # trapは、実行中の全フレームのdeferを内側から実行しながら巻き戻す。defer中の追加失敗は元のtrapに付加される。
      failure = unwind(program, e, 1)
      @trace&.puts("trap #{failure.diagnostic.code}: #{failure.diagnostic.message}")
      ExecutionResult.new(trap: failure.diagnostic, stack_history: @history)
    end

    private

    def execute(program)
      pc = 0
      loop do
        return finish if program.instructions[pc].opcode == :HALT

        pc = step(program, pc)
      end
    end

    # 1命令を実行して次の命令番号を返す。履歴とtraceもここで残す。
    def step(program, index)
      ins = program.instructions[index]
      executing = @frames.last
      next_pc = CONTROL.include?(ins.opcode) ? control(program, ins, index) : data(program, ins, index)
      record_history_entry
      trace_line(program, index, ins, executing)
      next_pc
    end

    def finish
      raise ArgumentError, "HALT expects exactly one value, got #{@stack.length}" unless @stack.length == 1

      ExecutionResult.new(value: @heap.materialize(@stack.first), stack_history: @history)
    end

    # 値を計算する命令を実行し、次の命令番号(直後)を返す。
    def data(program, ins, index)
      case ins.opcode
      when :CONST then push(load_constant(program.constants.fetch(ins.operand)))
      when :NEG then push(-@stack.pop)
      when :ADD, :SUB, :MUL, :EQ, :NE, :LT, :LE, :GT, :GE then binary(ARITHMETIC.fetch(ins.opcode))
      when :DIV, :REM then divide(ins.opcode, program.spans[index])
      when :CONCAT then concat(ins.operand)
      when *COMPOUND then compound_op(program, ins, index)
      when *Builtins::VM_OPCODES
        builtin(ins.opcode, program, index)
      else local_or_pop(ins)
      end
      index + 1
    end

    def local_or_pop(ins)
      case ins.opcode
      when :LOAD_LOCAL then push(@frames.last.locals.fetch(ins.operand))
      when :STORE_LOCAL then @frames.last.locals[ins.operand] = @stack.pop
      when :POP then @stack.pop
      else raise ArgumentError, "unknown opcode: #{ins.opcode}"
      end
    end

    # 制御を移す命令を実行し、次の命令番号を返す。
    def control(program, ins, index)
      case ins.opcode
      when :JUMP then ins.operand
      when :JUMP_IF_FALSE then @stack.pop ? index + 1 : ins.operand
      when :CALL then call(program, ins, index)
      when :RETURN_UNWIND then unwind_return(program)
      when :DEFER then register_defer(ins, index)
      when :MAKE_BLOCK, :CALL_BLOCK, :BLOCK_END then block_control(program, ins, index)
      else return_from_call(program) # RETURN
      end
    end

    def push(value) = @stack.push(value)

    def binary(operation)
      right = @stack.pop
      left = @stack.pop
      push(left.public_send(operation, right))
    end

    def divide(opcode, span)
      right = @stack.pop
      left = @stack.pop
      raise Trap.division_by_zero(span, opcode == :DIV ? "/" : "%") if right.zero?

      push(opcode == :DIV ? IntMath.div(left, right) : IntMath.rem(left, right))
    end
  end
end

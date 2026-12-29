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
require_relative "vm/arithmetic"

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
    include Arithmetic

    # baseは呼出し時(引数を取り出した後)の値スタックの深さ。RETURN_UNWINDが、これより上の値を捨てるのに使う。
    # defersは登録済みのdefer(Deferred)の列で、末尾が最後に登録したもの。parkedは、deferの本体の実行中に
    # 退避している本来のローカル(GCのルートとして数える)。どちらも、使うまでnil(呼出しごとの割当てを避ける)。
    Frame = Struct.new(:function, :locals, :return_pc, :base, :defers, :parked)

    # 登録されたdeferの本体の入口と、登録時点のローカルの写し(参照は共有、ObjRefはそのまま)。
    Deferred = Struct.new(:entry, :locals)

    CONTROL = %i[JUMP JUMP_IF_FALSE CALL RETURN RETURN_UNWIND DEFER MAKE_BLOCK CALL_BLOCK BLOCK_END].freeze

    # heap を渡すとGCの設定(stressなど)を変えられる。実行ごとに新しいヒープを使うなら省略する。
    # resourcesはHost経由の資源の窓口(ADR 0020)。テストは偽I/Oを注入する。
    # fdsはfd操作・引数・標準入出力の窓口(ADR 0066。標準出力は fd 1 で、puts もここへ書く。ADR 0071)。
    # record_historyを真にしたときだけ、各命令後の値スタックの写しをstack_historyに残す(ADR 0053)。
    # 写しは命令数と配列の大きさに比例して時間とメモリを使うので、既定では残さない。--traceは履歴を使わない。
    # 資源の窓口はそれぞれ差し替え対象なので、キーワードで受ける(個別に1行だけ上限を外す)。
    def initialize(trace: nil, heap: nil, resources: Host::Resources.new,
                   fds: Host::Fds.new, record_history: false)
      @trace = trace
      @record_history = record_history
      @resources = resources
      @fds = fds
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
    rescue ProgramExit => e # deferは走らせない(ADR 0073)
      ExecutionResult.new(exit_code: e.code, stack_history: @history)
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
      record_history_entry if @record_history # 既定では、呼出し自体を避ける(命令ごとのメソッド呼出しを省く)
      trace_line(program, index, ins, executing) if @trace
      next_pc
    end

    def finish
      raise ArgumentError, "HALT expects exactly one value, got #{@stack.length}" unless @stack.length == 1

      ExecutionResult.new(value: @heap.materialize(@stack.first), stack_history: @history)
    end

    # 値を計算する命令を実行し、次の命令番号(直後)を返す。
    # 頻度の高い命令(ローカルの読み書き・定数・算術)を、リテラルのwhenだけで先に分ける。
    # Rubyはリテラルだけのcaseをハッシュ表で飛ぶ。`when *配列` を含むcaseは、前から順に比べるため、
    # 頻度の低い命令(複合・組込み)だけを後ろの `rare_data` に置く。
    def data(program, ins, index)
      case ins.opcode
      when :LOAD_LOCAL then push(@frames.last.locals.fetch(ins.operand))
      when :STORE_LOCAL then @frames.last.locals[ins.operand] = @stack.pop
      when :CONST then push(load_constant(program.constants.fetch(ins.operand)))
      when :POP then @stack.pop
      when :ADD, :SUB, :MUL, :EQ, :NE, :LT, :LE, :GT, :GE then binary(ins.opcode)
      else rare_data(program, ins, index)
      end
      index + 1
    end

    def rare_data(program, ins, index)
      case ins.opcode
      when :DIV, :REM then divide(ins.opcode, program.spans[index])
      when :NEG then push(-@stack.pop)
      when :CONCAT then concat(ins.operand)
      when :NEW_STRUCT, :GET_FIELD then struct_op(program, ins)
      when :NEW_VARIANT, :IS_VARIANT, :GET_VARIANT_FIELD then enum_op(program, ins, program.spans[index])
      when :NEW_ARRAY, :INDEX_GET, :ARRAY_PUSH, :ARRAY_SET, :ARRAY_LEN, :ARRAY_POP
        array_op(program, ins, program.spans[index])
      else rarest_data(program, ins, index)
      end
    end

    # 配列・構造体・列挙型以外(Map・組込み)。表(配列)を前から順に比べるので、最後に置く。
    def rarest_data(program, ins, index)
      case ins.opcode
      when *MapOps::OPCODES then map_op(program, ins)
      when *Builtins::VM_OPCODES
        builtin(ins.opcode, program, index)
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
  end
end

# frozen_string_literal: true

require_relative "int_math"
require_relative "execution_result"
require_relative "bytecode/verifier"
require_relative "vm/value_ops"
require_relative "vm/gc_roots"

module Luma
  # スタックVM。実行前に必ずVerifierで検証し、不正なバイトコードはCompileError(LUMA-V0xx)で拒否する(trapとは区別する)。
  # 値スタックは全フレームで共有し、フレームはローカルと戻り先を持つ。最下段のフレームは入口コード用で、
  # 関数フレームの数が再帰の深さ(上限 MAX_CALL_DEPTH、超過はtrap LUMA-R002)。
  # traceはIOを渡したときだけ出力し、結果には影響しない。
  class VM
    include ValueOps
    include GCRoots

    Frame = Struct.new(:function, :locals, :return_pc)

    # 固定表の演算子名だけを使う(利用者入力から演算子名を作らない)。
    ARITHMETIC = {
      ADD: :+, SUB: :-, MUL: :*, EQ: :==, NE: :!=, LT: :<, LE: :<=, GT: :>, GE: :>=
    }.freeze

    CONTROL = %i[JUMP JUMP_IF_FALSE CALL RETURN].freeze

    # heap を渡すとGCの設定(stressなど)を変えられる。実行ごとに新しいヒープを使うなら省略する。
    def initialize(trace: nil, heap: nil)
      @trace = trace
      @heap = heap || Heap.new
      @heap.add_root_source(self)
    end

    def run(program)
      Bytecode::Verifier.new.verify(program)
      @stack = []
      @frames = [Frame.new(nil, Array.new(program.top_locals), nil)]
      @history = []
      execute(program)
    rescue Trap => e
      @trace&.puts("trap #{e.diagnostic.code}: #{e.diagnostic.message}")
      ExecutionResult.new(trap: e.diagnostic, stack_history: @history)
    end

    private

    def execute(program)
      pc = 0
      loop do
        ins = program.instructions[pc]
        return finish if ins.opcode == :HALT

        executing = @frames.last
        next_pc = CONTROL.include?(ins.opcode) ? control(program, ins, pc) : data(program, ins, pc)
        @history << @stack.map { |v| @heap.materialize(v) }.freeze
        trace_line(program, pc, ins, executing)
        pc = next_pc
      end
    end

    # 例: "0000 CONST 0  => [1]"。命令の実行後の値スタックを示す。関数を持つプログラムでは、
    # 実行したフレームと(CALLでは)呼出し先を足す。
    def trace_line(program, index, ins, frame)
      return unless @trace

      line = format("%04d %-10s => [%s]", index, ins, @stack.map { |v| @heap.materialize(v) }.join(", "))
      unless program.functions.empty?
        line += "  @#{frame.function ? frame.function.name : '<entry>'} depth=#{@frames.length - 1}"
        line += " -> #{program.functions[ins.operand[0]].name}" if ins.opcode == :CALL
      end
      @trace.puts(line)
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
      when :NEW_STRUCT, :GET_FIELD then struct_op(program, ins)
      when :TO_S, :STR_BYTESIZE, :STR_SCALARS, :STR_TO_BYTES, :BYTES_SIZE then builtin(ins.opcode)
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
      else return_from_call # RETURN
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

    # 引数を値スタックから取ってローカルのslot 0.. に置き、戻り先を保存して関数の入口へ進む。
    def call(program, ins, index)
      raise Trap.stack_overflow(program.spans[index]) if @frames.length - 1 >= MAX_CALL_DEPTH

      function = program.functions[ins.operand[0]]
      locals = Array.new(function.locals)
      function.arity.times { |i| locals[function.arity - 1 - i] = @stack.pop }
      @frames << Frame.new(function, locals, index + 1)
      function.entry
    end

    # 戻り値は値スタックの先頭に残り、呼出し元の次の命令へ戻る。
    def return_from_call
      @frames.pop.return_pc
    end
  end
end

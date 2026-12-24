# frozen_string_literal: true

require_relative "interpreter_heap"

module Luma
  module MIR
    # MIRを直接実行するインタプリタ(CLIの `--via mir-interp`)。MIRの意味を、バイトコードへの変換を介さずに確かめる基準。
    # 値とtrap(ゼロ除算 LUMA-R001、再帰上限 LUMA-R002)は参照評価器・VMと同じ。検証済みのMIRを前提にする。
    # 文字列(Ref[String])は自作Heap(ADR 0014)のObjRefで持つ。GCのルートは、実行中の全フレームの値環境(値のID → 値)と
    # ローカルで、このインタプリタがルート供給元(each_gc_root)としてHeapに登録される(ADR 0030 第5節)。値は定義された
    # 時点でルートに入るので、まだ名前を持たない一時値(補間の部分など)も、使い終わるまで回収されない。
    class Interpreter
      include HeapOps

      COMPARE = { eq: :==, ne: :!=, lt: :<, le: :<=, gt: :>, ge: :>= }.freeze
      ARITHMETIC = { add: :+, sub: :-, mul: :* }.freeze

      # 燃料(命令と終端の実行回数の上限)。差分テストで、無限ループを失敗にするために使う。nilなら無制限。
      class OutOfFuel < StandardError; end

      # フレーム。値環境(ValueId → 値)とローカル(SymbolId → 値)。どちらもGCのルート。
      Frame = Struct.new(:defined, :locals)

      attr_reader :heap

      # heapを渡すとGCの設定(stressなど)を変えられる。実行ごとに新しいヒープを使うなら省略する。
      def initialize(fuel: nil, heap: Luma::Heap.new)
        @fuel = fuel
        @heap = heap
        @frames = []
        @heap.add_root_source(self)
      end

      def each_gc_root(&block)
        @frames.each do |frame|
          frame.defined.each_value(&block)
          frame.locals.each_value(&block)
        end
      end

      def run(program)
        Verifier.new.verify(program)
        @functions = program.functions.to_h { |function| [function.symbol, function] }
        @depth = 0
        @frames = []
        ExecutionResult.new(value: @heap.materialize(call(@functions.fetch(program.main), [], nil)))
      rescue Luma::Trap => e
        ExecutionResult.new(trap: e.diagnostic)
      end

      private

      # 呼出しの深さは、mainを1として数える。上限に達していたら呼出し式のSpanでtrapする(VMと同じ)。
      def call(function, arguments, span)
        raise Luma::Trap.stack_overflow(span) if @depth >= MAX_CALL_DEPTH

        @depth += 1
        frame = Frame.new({}, function.params.zip(arguments).to_h)
        @frames.push(frame)
        begin
          execute(function, frame)
        ensure
          @frames.pop
          @depth -= 1
        end
      end

      def execute(function, frame)
        blocks = function.blocks.to_h { |block| [block.id, block] }
        values = frame.defined
        locals = frame.locals
        block = blocks.fetch(function.entry)
        previous = nil
        loop do
          enter_phis(block, previous, values)
          block.instructions.each do |instruction|
            burn_fuel
            step(instruction, values, locals)
          end
          terminator = block.terminator
          burn_fuel
          return values.fetch(terminator.value) if terminator.is_a?(Return)

          previous = block.id
          block = blocks.fetch(next_block(terminator, values))
        end
      end

      # ブロックに入るとき、phiは全て「入ってきた辺」の値を、同時に(並列に)読む。
      def enter_phis(block, previous, values)
        phis = block.instructions.take_while { |instruction| instruction.is_a?(Phi) }
        incoming = phis.map { |phi| [phi.dest, values.fetch(phi.sources.fetch(previous))] }
        incoming.each { |dest, value| values[dest] = value }
      end

      def burn_fuel
        return unless @fuel

        raise OutOfFuel, "fuel exhausted" if (@fuel -= 1).negative?
      end

      # 次に進むブロックのID。Trap終端はここでtrapする。
      def next_block(terminator, values)
        case terminator
        when Jump then terminator.target
        when Branch then values.fetch(terminator.condition) ? terminator.then_target : terminator.else_target
        else raise Luma::Trap.division_by_zero(terminator.span, terminator.operator)
        end
      end

      def step(instruction, values, locals)
        case instruction
        when Const then values[instruction.dest] = instruction.value
        when LoadLocal, Param then values[instruction.dest] = locals.fetch(instruction.local)
        when StoreLocal then locals[instruction.local] = values.fetch(instruction.source)
        when Unary then values[instruction.dest] = -values.fetch(instruction.source)
        when Binary then values[instruction.dest] = binary(instruction, values)
        when Call then values[instruction.dest] = call_function(instruction, values)
        else heap_step(instruction, values)
        end
      end

      def call_function(instruction, values)
        arguments = instruction.arguments.map { |argument| values.fetch(argument) }
        call(@functions.fetch(instruction.callee), arguments, instruction.span)
      end

      # 固定表の演算子名だけを使う。div/remの除数は、直前の分岐が0でないと確かめている。
      def binary(instruction, values)
        left = values.fetch(instruction.left)
        right = values.fetch(instruction.right)
        case instruction.op
        when :div then IntMath.div(left, right)
        when :rem then IntMath.rem(left, right)
        when *ARITHMETIC.keys then left.public_send(ARITHMETIC.fetch(instruction.op), right)
        else left.public_send(COMPARE.fetch(instruction.op), right)
        end
      end
    end
  end
end

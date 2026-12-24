# frozen_string_literal: true

require_relative "bytecode_terminators"

module Luma
  module MIR
    # MIRから既存のバイトコード(スタックVM)を出す(ADR 0027)。最適化しない「素朴な」下げ方で、
    # 値(ValueId)ごとに隠しslotを割り当て、命令は `LOAD → 演算 → STORE` に展開する。VMとVerifierは変えない。
    # ブロックは並び順のまま1本の命令列に置き、分岐先は後で埋める。次のブロックへのjumpは省く(落ちる)。
    # Trap終端は、VMにTRAP命令が無いので「必ずtrapする除算 `1 / 0`」(または `1 % 0`)に下げる(ADR 0027)。
    class BytecodeGen
      include Terminators

      OPCODES = {
        add: :ADD, sub: :SUB, mul: :MUL, div: :DIV, rem: :REM,
        eq: :EQ, ne: :NE, lt: :LT, le: :LE, gt: :GT, ge: :GE
      }.freeze

      MEASURES = { bytesize: :STR_BYTESIZE, scalar_count: :STR_SCALARS }.freeze

      def generate(program)
        Verifier.new.verify(program)
        @types = program.types
        @instructions = []
        @constants = []
        @spans = []
        @index = program.functions.each_with_index.to_h { |function, i| [function.symbol, i] }
        main = program.functions.find { |function| function.symbol == program.main }
        emit(:CALL, [@index.fetch(program.main), 0], main.span)
        emit(:HALT, nil, program.span)
        functions = program.functions.map { |function| generate_function(function) }
        Bytecode::Program.new(instructions: @instructions, constants: @constants, spans: @spans, functions: functions,
                              top_locals: 0)
      end

      private

      # SSAのphiは、辺上のコピーへ戻す(設計書6節、ADR 0028 第5節)。先にcritical edgeを分割しておく。
      def generate_function(function)
        function = prepare(function)
        entry = @instructions.length
        assign_slots(function)
        @starts = {}
        @patches = []
        function.blocks.each_with_index do |block, i|
          @starts[block.id] = @instructions.length
          block.instructions.each { |instruction| generate_instruction(instruction) }
          generate_terminator(block, function.blocks[i + 1]&.id)
        end
        @patches.each { |at, target| patch(at, @starts.fetch(target)) }
        bytecode_function(function, entry)
      end

      def prepare(function)
        split = CriticalEdges.split(function)
        @blocks = split.blocks.to_h { |block| [block.id, block] }
        split
      end

      def bytecode_function(function, entry)
        Bytecode::Function.new(name: function.name, params: param_types(function),
                               return_type: type_name(function.return_type), locals: @slot_count, entry: entry)
      end

      # 仮引数をslot 0から並べ、続けてその他のローカル、値の順に割り当てる(VMは引数をslot 0.. に置く)。
      def assign_slots(function)
        @slots = {}
        @slot_count = 0
        (function.params + function.locals.map(&:symbol)).each { |symbol| @slots[symbol] ||= next_slot }
        function.blocks.each do |block|
          block.instructions.each { |instruction| @slots[instruction.dest] = next_slot if instruction.dest }
        end
      end

      def next_slot = (@slot_count += 1) - 1

      def param_types(function)
        types = function.locals.to_h { |local| [local.symbol, local.type] }
        function.params.map { |symbol| type_name(types.fetch(symbol)) }
      end

      def type_name(type) = @types.name_of(type)

      def generate_instruction(instruction)
        span = instruction.span
        case instruction
        when Const, NewString then emit(:CONST, add_constant(instruction.value), span) # 文字列はVMが実行時に割り当てる
        when LoadLocal, Param then emit(:LOAD_LOCAL, @slots.fetch(instruction.local), span)
        when Phi then return # 値は、前任ブロックの末尾(辺上)のコピーで入る
        when StoreLocal
          emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
          return emit(:STORE_LOCAL, @slots.fetch(instruction.local), span)
        else generate_operation(instruction, span)
        end
        emit(:STORE_LOCAL, @slots.fetch(instruction.dest), span)
      end

      def generate_operation(instruction, span)
        case instruction
        when Unary
          emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
          emit(:NEG, nil, span)
        when Binary
          emit(:LOAD_LOCAL, @slots.fetch(instruction.left), span)
          emit(:LOAD_LOCAL, @slots.fetch(instruction.right), span)
          emit(OPCODES.fetch(instruction.op), nil, span)
        when Call
          instruction.arguments.each { |argument| emit(:LOAD_LOCAL, @slots.fetch(argument), span) }
          emit(:CALL, [@index.fetch(instruction.callee), instruction.arguments.length], span)
        else generate_heap_operation(instruction, span)
        end
      end

      # ヒープ命令(ADR 0030)。結果のObjRefは値のslotに入る。slotはフレームのローカルなので、VMのGCルートになる
      # (オペランドもslotにあるので、割当て中に回収されない)。
      def generate_heap_operation(instruction, span)
        case instruction
        when Concat
          instruction.parts.each { |part| emit(:LOAD_LOCAL, @slots.fetch(part), span) }
          emit(:CONCAT, instruction.parts.length, span)
        when ToS
          emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
          emit(:TO_S, nil, span)
        when StrMeasure
          emit(:LOAD_LOCAL, @slots.fetch(instruction.source), span)
          emit(MEASURES.fetch(instruction.op), nil, span)
        end
      end
    end
  end
end

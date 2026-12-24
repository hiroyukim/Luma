# frozen_string_literal: true

require_relative "verifier_types"

module Luma
  module MIR
    # MIRの検証器(Issue #26、ADR 0027)。構築の誤りを実行前に拒否する。利用者の入力の誤りではなく
    # コンパイラの内部不変条件なので、CompileError(LUMA-M0xx)で報告する。検査の内容:
    # M001 終端が無い・終端でないもので終わる / M002 entryから到達できないブロック / M003 jump・branchの先、
    # またはentryが存在しない / M004 値を、全経路で定義済みでないまま使う / M005 同じValueIdを2回定義 /
    # M006 BlockIdの重複 / M007 存在しないローカル・関数、呼出しの引数個数の不一致 /
    # M008 型の不一致(branchの条件がBoolでない、returnの値が戻り型でない、代入先・引数の型違い)。
    class Verifier
      include TypeChecks

      TERMINATORS = [Jump, Branch, Return, Trap].freeze

      def verify(program)
        @functions = program.functions.to_h { |function| [function.symbol, function] }
        @types = program.types
        program.functions.each { |function| verify_function(function) }
        return program if @functions.key?(program.main)

        fail_at("LUMA-M007", "entry function #{program.main} does not exist", program.span)
      end

      private

      def verify_function(function)
        @function = function
        @locals = function.locals.to_h { |local| [local.symbol, local] }
        index_blocks
        check_shape
        check_unique_definitions
        check_flow
        function.blocks.each { |block| check_types(block) }
      end

      def index_blocks
        @blocks = {}
        @function.blocks.each do |block|
          fail_block(block, "LUMA-M006", "block #{block.id} is defined twice") if @blocks.key?(block.id)
          @blocks[block.id] = block
        end
      end

      def check_shape
        unless @blocks.key?(@function.entry)
          fail_at("LUMA-M003", "function #{@function.name} has no entry block #{@function.entry}", @function.span)
        end
        @function.blocks.each { |block| check_terminator(block) }
        reachable = reachable_blocks
        @function.blocks.each do |block|
          fail_block(block, "LUMA-M002", "block #{block.id} is unreachable") unless reachable.include?(block.id)
        end
      end

      def check_terminator(block)
        terminator = block.terminator
        unless TERMINATORS.any? { |type| terminator.is_a?(type) }
          fail_block(block, "LUMA-M001", "block #{block.id} does not end in jump, branch, return or trap")
        end
        terminator.successors.each do |target|
          next if @blocks.key?(target)

          fail_block(block, "LUMA-M003", "block #{block.id} jumps to #{target}, which does not exist")
        end
      end

      def reachable_blocks
        seen = Set.new([@function.entry])
        pending = [@function.entry]
        until pending.empty?
          @blocks.fetch(pending.pop).terminator.successors.each { |target| pending << target if seen.add?(target) }
        end
        seen
      end

      def check_unique_definitions
        @value_types = {}
        @function.blocks.each do |block|
          block.instructions.each do |instruction|
            next unless instruction.dest

            if @value_types.key?(instruction.dest)
              fail_block(block, "LUMA-M005", "#{instruction.dest} is defined twice", instruction)
            end
            @value_types[instruction.dest] = instruction.type
          end
        end
      end

      # 前向きの「必ず定義済み」解析。ブロックの入口の集合は、全ての前任の出口の積集合。
      def check_flow
        defined_in = { @function.entry => Set.new }
        pending = [@function.entry]
        until pending.empty?
          block = @blocks.fetch(pending.shift)
          defined_out = scan_uses(block, defined_in.fetch(block.id).dup)
          block.terminator.successors.each do |target|
            merged = defined_in.key?(target) ? defined_in[target] & defined_out : defined_out.dup
            next if defined_in[target] == merged

            defined_in[target] = merged
            pending << target
          end
        end
      end

      def scan_uses(block, defined)
        (block.instructions + [block.terminator]).each do |instruction|
          instruction.used.each do |value|
            next if defined.include?(value)

            fail_block(block, "LUMA-M004", "#{value} is used in #{block.id} before it is defined on every path",
                       instruction)
          end
          defined << instruction.dest if instruction.respond_to?(:dest) && instruction.dest
        end
        defined
      end

      def fail_block(block, code, message, instruction = nil)
        span = instruction&.span || block.terminator&.span
        fail_at(code, "#{message} (in #{@function.name})", span)
      end

      def fail_at(code, message, span)
        raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
      end
    end
  end
end

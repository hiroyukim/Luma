# frozen_string_literal: true

require_relative "verifier_types"
require_relative "verifier_ssa"
require_relative "verifier_flow"

module Luma
  module MIR
    # MIRの検証器(Issue #26、ADR 0027)。構築の誤りを実行前に拒否する。利用者の入力の誤りではなく
    # コンパイラの内部不変条件なので、CompileError(LUMA-M0xx)で報告する。検査の内容:
    # M001 終端が無い・終端でないもので終わる / M002 entryから到達できないブロック / M003 jump・branchの先、
    # またはentryが存在しない / M004 値を、全経路で定義済みでないまま使う / M005 同じValueIdを2回定義 /
    # M006 BlockIdの重複 / M007 存在しないローカル・関数、呼出しの引数個数の不一致 /
    # M008 型の不一致(branchの条件がBoolでない、returnの値が戻り型でない、代入先・引数の型違い)。
    # SSA形式(Function#form == :ssa、#27・ADR 0028)では、M004の代わりに支配関係を検査する(verifier_ssa.rb):
    # M009 形式に合わない命令(SSAにLoadLocal/StoreLocal、可変ローカル形式にPhi/Param) / M010 phiの入力が前任ブロックと
    # 1対1でない / M011 phiがブロック先頭にない・entryにある / M012 値の使用が、その定義に支配されていない。
    # doブロック(ADR 0052): M019 MakeBlockの不一致 / M020 CallBlockの不一致 / M021 block本体の誤用。
    class Verifier
      include TypeChecks
      include SSAChecks
      include FlowChecks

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
        @shared = SharedLocals.of(function, @functions)
        index_blocks
        check_block_shape
        check_shape
        check_unique_definitions
        check_definitions_reach_uses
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

      def check_definitions_reach_uses
        check_form
        return check_flow unless @function.form == :ssa

        check_phis
        check_dominance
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

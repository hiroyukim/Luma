# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # 可変ローカル形式の「全経路で定義済み」の検査(M004)。Verifierが使う。
      module FlowChecks
        private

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
      end
    end
  end
end

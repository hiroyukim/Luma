# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # コピー伝播(pass名 copy-propagation)。入力が全て同じ値(自分自身を除く)のphiは、その値の別名にすぎない。
      # 使用を元の値に置き換えて、phiを消す。(LoadLocalの置き換えは、SSA構築の名前変更が済ませている。)
      # 全ての入力が同じ値vなら、vは各前任ブロックを支配するので、phiのあるブロックも支配する。
      class CopyPropagation
        PASS = "copy-propagation"

        def initialize(context)
          @context = context
        end

        def run(function)
          aliases = copies(function)
          return function if aliases.empty?

          function = Operands.replace_in(function, Operands.resolve(aliases))
          function.with(blocks: function.blocks.map { |block| without(block, aliases) })
        end

        private

        # { phiの値 => 同じ値の別名 }
        def copies(function)
          phis = function.blocks.flat_map { |block| block.instructions.grep(Phi) }
          phis.each_with_object({}) do |phi, aliases|
            others = phi.sources.values.uniq - [phi.dest]
            next unless others.length == 1

            aliases[phi.dest] = others.first
            note(phi, others.first)
          end
        end

        def note(phi, value)
          @context.note(pass: PASS, rule: "phi-to-copy", before: phi, after: nil,
                        reason: "every input of #{phi.dest} is #{value}, so #{phi.dest} is replaced by it")
        end

        def without(block, aliases)
          instructions = block.instructions.reject { |instruction| aliases.key?(instruction.dest) }
          Block.new(id: block.id, instructions: instructions, terminator: block.terminator)
        end
      end
    end
  end
end

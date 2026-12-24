# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # 不要計算削除(pass名 dead-code)。結果が使われない、純粋な命令を消す。印付け(mark)と掃除(sweep)で、
      # 使い合うだけのphiの輪(ループで運ばれる使われない値)も消える。
      # 純粋 = trapせず、状態も読み書きしない: Const・Unary・Phi・Param・div/rem以外のBinary。
      # 消さない(may_trap・副作用): div/rem(0判定の分岐は別に残る)、Call(再帰・ゼロ除算・無限ループ・将来のIO)。
      # 使われているか否かで判断し、除算は「除数が定数だから安全」とも判断しない(CLAUDE.md 第7節)。
      class DeadCode
        PASS = "dead-code"
        MAY_TRAP = %i[div rem].freeze

        def initialize(context)
          @context = context
        end

        def run(function)
          live = live_values(function)
          dead = function.blocks.flat_map(&:instructions).select { |instruction| dead?(instruction, live) }
          return function if dead.empty?

          dead.each { |instruction| note(instruction) }
          dead_values = dead.to_set(&:dest)
          blocks = function.blocks.map do |block|
            kept = block.instructions.reject { |instruction| dead_values.include?(instruction.dest) }
            Block.new(id: block.id, instructions: kept, terminator: block.terminator)
          end
          function.with(blocks: blocks)
        end

        private

        def removable?(instruction)
          case instruction
          when Const, Unary, Phi, Param then true
          when Binary then !MAY_TRAP.include?(instruction.op)
          else false
          end
        end

        def dead?(instruction, live) = removable?(instruction) && !live.include?(instruction.dest)

        def note(instruction)
          @context.note(pass: PASS, rule: "remove-unused", before: instruction, after: nil,
                        reason: "#{instruction.dest} is never used, and the instruction cannot trap or write state")
        end

        # 終端と、消せない命令が読む値から、定義を辿って生きている値を集める。
        def live_values(function)
          definitions = function.blocks.flat_map(&:instructions).select(&:dest).to_h { |i| [i.dest, i] }
          roots = function.blocks.flat_map { |block| roots_of(block) }
          live = Set.new
          until roots.empty?
            value = roots.pop
            roots.concat(definitions.fetch(value).used) if live.add?(value)
          end
          live
        end

        def roots_of(block)
          block.terminator.used + block.instructions.reject { |instruction| removable?(instruction) }.flat_map(&:used)
        end
      end
    end
  end
end

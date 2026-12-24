# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # 不要計算削除(pass名 dead-code)。結果が使われない、純粋な命令を消す。印付け(mark)と掃除(sweep)で、
      # 使い合うだけのphiの輪(ループで運ばれる使われない値)も消える。
      # 消せるか否かは、副作用の分類表(Effects、ADR 0030 第4節)で決める: trapせず(may_trap でない)、状態を書かず、
      # Hostに触れない命令。Const・Unary・Phi・Param・div/rem以外のBinary・LoadLocal・文字列の割当て(NewString・
      # Concat・ToS)と長さ(StrMeasure)が消せる。
      # 消さない(may_trap・副作用): div/rem(0判定の分岐は別に残る)、Call(再帰・ゼロ除算・無限ループ・将来のIO)、
      # StoreLocal。未使用の文字列の割当てを消しても、観察できるのはGC統計だけで、値・trap・出力は変わらない。
      # 使われているか否かで判断し、除算は「除数が定数だから安全」とも判断しない(CLAUDE.md 第7節)。
      class DeadCode
        PASS = "dead-code"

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

        def removable?(instruction) = Effects.of(instruction).removable?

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

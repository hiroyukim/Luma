# frozen_string_literal: true

module Luma
  module MIR
    module EGraph
      # SSAの1ブロックから取り出す「純粋Int領域」(設計書6節、ADR 0031)。領域に入る命令は、Int定数(Const)と、加算・減算・乗算
      # (Binary add/sub/mul)だけ。それ以外の値(Param・Phi・Call・除算・剰余・比較・文字列・別ブロックの値)は領域の外にあり、
      # 領域の葉になる。領域内の命令は、副作用もtrapも無く、順序を入れ替えても観測できない。
      # 領域は「結果が使われている(生きている)」命令だけ。未使用の命令は領域に入れず、そのまま残す(消すのは基準最適化の仕事)。
      # rootsは、領域の外から使われる値(他の命令・終端・phi・別ブロック)。書き戻しは、rootsだけを定義し直す。
      class Region
        attr_reader :instructions, :roots

        def self.candidate?(instruction)
          (instruction.is_a?(Const) && instruction.value.is_a?(Integer)) ||
            (instruction.is_a?(Binary) && BINARY_OPS.include?(instruction.op))
        end

        def initialize(function, block)
          candidates = block.instructions.select { |instruction| self.class.candidate?(instruction) }
          by_dest = candidates.to_h { |instruction| [instruction.dest, instruction] }
          users = users_of(function, by_dest)
          live = live_set(by_dest, users)
          @instructions = candidates.select { |instruction| live.include?(instruction.dest) }
          @roots = @instructions.select { |instruction| users[instruction.dest].any? { |user| !live.include?(user) } }
        end

        def empty? = @instructions.empty?

        def dests = @instructions.map(&:dest)

        private

        # 候補の値 → それを使う命令のdest(終端は [:terminator, BlockId])。
        def users_of(function, by_dest)
          users = Hash.new { |hash, key| hash[key] = [] }
          function.blocks.each do |block|
            block.instructions.each do |instruction|
              instruction.used.each { |value| users[value] << instruction.dest if by_dest.key?(value) }
            end
            block.terminator.used.each { |value| users[value] << [:terminator, block.id] if by_dest.key?(value) }
          end
          users
        end

        # 候補の外から使われる値を種に、その入力へたどれる候補が「生きている」。
        def live_set(by_dest, users)
          live = {}
          stack = by_dest.keys.select { |value| users[value].any? { |user| !by_dest.key?(user) } }
          until stack.empty?
            value = stack.pop
            next if live.key?(value)

            live[value] = true
            by_dest.fetch(value).used.each { |operand| stack.push(operand) if by_dest.key?(operand) }
          end
          live
        end
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # DEFER / DEFER_END の構造検査(ADR 0020)。Structureが使う。
      # `DEFER e` の本体は直後から e(DEFER_END)まで。本体はVMが関数の終了時に別途実行するので、
      # (1) 本体の中にreturn・HALT・別のDEFERを置かない、(2) 本体の中と外の間で分岐しない、
      # (3) すべてのDEFER_ENDがちょうど1つのDEFERの終端である、ことを要求する。スタックの高さは流れ検査で見る。
      module DeferTable
        private

        # DEFERのオペランドは、同じ領域の、後ろにあるDEFER_ENDの命令番号。
        def check_defer_operand(index, operand, region)
          valid = operand.is_a?(Integer) && operand > index && region.range.cover?(operand) &&
                  @program.instructions[operand].opcode == :DEFER_END
          return if valid

          fail_at(index, "LUMA-V002", "DEFER operand #{operand.inspect} is not a later DEFER_END of the same function")
        end

        def check_defer_regions(region)
          bodies = defer_bodies(region)
          ends = bodies.map(&:last)
          region.range.each do |index|
            next unless @program.instructions[index].opcode == :DEFER_END && !ends.include?(index)

            fail_at(index, "LUMA-V016", "DEFER_END without a matching DEFER")
          end
          bodies.each { |body| check_defer_body(body) }
          check_defer_branches(region, bodies)
        end

        # [開始(DEFERの次), 終端(DEFER_END)] の列。
        def defer_bodies(region)
          region.range.filter_map do |index|
            instruction = @program.instructions[index]
            [index + 1, instruction.operand] if instruction.opcode == :DEFER
          end
        end

        def check_defer_body(body)
          (body.first..body.last).each do |index|
            opcode = @program.instructions[index].opcode
            next unless %i[RETURN RETURN_UNWIND HALT DEFER].include?(opcode)

            fail_at(index, "LUMA-V016", "#{opcode} is not allowed inside a defer body")
          end
        end

        def check_defer_branches(region, bodies)
          region.range.each do |index|
            instruction = @program.instructions[index]
            next unless %i[JUMP JUMP_IF_FALSE].include?(instruction.opcode)
            next if body_at(bodies, index).equal?(body_at(bodies, instruction.operand))

            fail_at(index, "LUMA-V016", "branch crosses the boundary of a defer body")
          end
        end

        def body_at(bodies, index) = bodies.find { |first, last| index.between?(first, last) }
      end
    end
  end
end

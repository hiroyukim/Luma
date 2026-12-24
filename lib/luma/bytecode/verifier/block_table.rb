# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # ブロック型表と MAKE_BLOCK / BLOCK_END / CALL_BLOCK の構造検査(ADR 0021)。Structureが使う。
      # `MAKE_BLOCK [e, t]` の本体は直後から e(BLOCK_END)まで。本体は関数の命令列の途中にあり、呼ばれたときだけ
      # 実行される。(1) 本体の中に return・HALT・defer を置かない、(2) 本体どうしは入れ子か離れているかのどちらか、
      # (3) すべてのBLOCK_ENDがちょうど1つのMAKE_BLOCKの終端、(4) 本体の内外をまたぐ分岐を置かない、ことを要求する。
      # スタックと型は流れ検査で見る。
      module BlockTable
        private

        # 表の各項目は、引数と戻り型がすべて既知の(関数型でない)型である関数型。
        def check_block_table
          types = @program.block_types
          fail_at(-1, "LUMA-V017", "block type table must be a list") unless types.is_a?(Array)
          types.each do |type|
            next if known_function_type?(type)

            fail_at(-1, "LUMA-V017", "block type table has an invalid entry #{type.inspect}")
          end
        end

        def check_block_operand(index, operand, region)
          valid = operand.is_a?(Array) && operand.length == 2 && operand.all?(Integer) && operand[0] > index &&
                  region.range.cover?(operand[0]) && @program.instructions[operand[0]].opcode == :BLOCK_END &&
                  operand[1].between?(0, @program.block_types.length - 1)
          return if valid

          fail_at(index, "LUMA-V002", "MAKE_BLOCK operand #{operand.inspect} is not [a later BLOCK_END, block type]")
        end

        # CALL_BLOCK は [閉包を持つローカルのslot, 引数の個数]。型は流れ検査で見る。
        def check_call_block_operand(index, operand, region)
          valid = operand.is_a?(Array) && operand.length == 2 && operand.all?(Integer) &&
                  operand[0].between?(0, region.locals - 1) && operand[1] >= 0
          return if valid

          fail_at(index, "LUMA-V002", "CALL_BLOCK operand #{operand.inspect} is not [local slot, argument count]")
        end

        def check_block_regions(region)
          bodies = block_bodies(region)
          ends = bodies.map(&:last)
          shared = ends.find { |last| ends.count(last) > 1 }
          fail_at(shared, "LUMA-V017", "two MAKE_BLOCKs share a BLOCK_END") if shared
          region.range.each do |index|
            next unless @program.instructions[index].opcode == :BLOCK_END && !ends.include?(index)

            fail_at(index, "LUMA-V017", "BLOCK_END without a matching MAKE_BLOCK")
          end
          check_block_nesting(bodies)
          bodies.each { |body| check_block_body(body) }
          check_block_branches(region, bodies)
        end

        # [開始(MAKE_BLOCKの次), 終端(BLOCK_END)] の列。
        def block_bodies(region)
          region.range.filter_map do |index|
            instruction = @program.instructions[index]
            [index + 1, instruction.operand[0]] if instruction.opcode == :MAKE_BLOCK
          end
        end

        def check_block_nesting(bodies)
          bodies.combination(2) do |first, second|
            first, second = second, first if second.first < first.first
            next if second.first > first.last || second.last <= first.last # 離れている、または入れ子

            fail_at(second.first, "LUMA-V017", "block bodies overlap without nesting")
          end
        end

        def check_block_body(body)
          (body.first..body.last).each do |index|
            opcode = @program.instructions[index].opcode
            next unless %i[RETURN RETURN_UNWIND HALT DEFER DEFER_END].include?(opcode)

            fail_at(index, "LUMA-V017", "#{opcode} is not allowed inside a block body")
          end
        end

        def check_block_branches(region, bodies)
          region.range.each do |index|
            instruction = @program.instructions[index]
            next unless %i[JUMP JUMP_IF_FALSE].include?(instruction.opcode)
            next if innermost_body(bodies, index) == innermost_body(bodies, instruction.operand)

            fail_at(index, "LUMA-V017", "branch crosses the boundary of a block body")
          end
        end

        # indexを含む最も内側の本体(含まれなければnil)。
        def innermost_body(bodies, index)
          bodies.select { |first, last| index.between?(first, last) }.min_by { |first, last| last - first }
        end

        # 引数と戻り型がすべて既知の、関数型でない型である関数型か(ブロック型表の項目、最後の仮引数の型)。
        def known_function_type?(type)
          return false unless Types.function?(type)

          Types.split(type)[1].all? { |part| known_type?(part) }
        end
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # Map型表の検査(ADR 0061)。Structureが使う。各項目は、キーが Int・String・Bool で値の型が既知の Map型の記号
      # (:"Map[Int,String]")。V014(配列型表と同じcode)。
      module MapTable
        private

        def check_map_table
          tables = @program.map_types
          fail_at(-1, "LUMA-V014", "map type table must be a list") unless tables.is_a?(Array)
          bad = tables.find { |type| !Types.map?(type) || !known_type?(type) }
          fail_at(-1, "LUMA-V014", "map type table has an invalid entry #{bad.inspect}") unless bad.nil?
        end
      end
    end
  end
end

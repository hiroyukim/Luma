# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 配列型表の検査(ADR 0017)。Structureが使う。各項目は要素の型が既知の配列型の記号(:"Array[Int]")。
      module ArrayTable
        private

        def check_array_table
          tables = @program.array_types
          fail_at(-1, "LUMA-V014", "array type table must be a list") unless tables.is_a?(Array)
          bad = tables.find { |type| !Types.array?(type) || !known_type?(type) }
          fail_at(-1, "LUMA-V014", "array type table has an invalid entry #{bad.inspect}") unless bad.nil?
        end
      end
    end
  end
end

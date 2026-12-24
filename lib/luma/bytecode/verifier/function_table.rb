# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 関数表とコード領域の検査(ADR 0011)。Structureが使う。
      module FunctionTable
        private

        def build_regions
          functions = @program.functions
          top_locals = @program.top_locals
          unless top_locals.is_a?(Integer) && top_locals >= 0
            fail_at(-1, "LUMA-V011", "top_locals must be a non-negative integer")
          end
          regions = [Region.new(0...@program.top_end, nil, top_locals)]
          functions.each_with_index do |function, i|
            finish = i + 1 < functions.length ? functions[i + 1].entry : @program.instructions.length
            regions << Region.new(function.entry...finish, function, function.locals)
          end
          regions
        end

        def check_function_table
          previous = 0
          @program.functions.each_with_index do |function, index|
            check_function_shape(function, index)
            unless function.entry > previous && function.entry < @program.instructions.length
              fail_at(-1, "LUMA-V011", "function #{function.name.inspect} entry #{function.entry} is out of order " \
                                       "or out of range")
            end
            previous = function.entry
          end
        end

        def check_function_shape(function, index)
          bad_type = unknown_signature_type(function)
          fail_at(-1, "LUMA-V011", "function ##{index} has unknown type #{bad_type.inspect}") if bad_type
          valid = function.entry.is_a?(Integer) && function.locals.is_a?(Integer) && function.locals >= function.arity
          fail_at(-1, "LUMA-V011", "function ##{index} has an invalid entry or locals count") unless valid
        end

        # 関数型(ブロック)は末尾の仮引数だけ。戻り型・他の仮引数・配列や構造体の中には置けない(第2級、ADR 0021)。
        # 既知でない型があればその型、なければnil。
        def unknown_signature_type(function)
          last = function.params.last
          bad = ([function.return_type] + function.params[0...-1]).find { |type| !known_type?(type) }
          return bad if bad || last.nil? || known_type?(last) || known_function_type?(last)

          last
        end
      end
    end
  end
end

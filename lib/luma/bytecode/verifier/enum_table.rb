# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 列挙型表の検査(ADR 0018)。Structureが使う。名前は空でなく重複せず、組込み型名・構造体名と衝突しない。
      # 各コンストラクタは [名前(文字列), 引数の型の列] で、名前は列挙型の中で重複せず、型は既知であること。
      # 名前の検査は構造体表より先(構造体のフィールドが列挙型を参照できるため)、引数の型の検査は後。
      module EnumTable
        private

        def check_enum_names
          enums = @program.enums
          fail_at(-1, "LUMA-V015", "enum table must be a list") unless enums.is_a?(Array)
          names = enums.map { |e| e.respond_to?(:name) ? e.name : nil }
          fail_at(-1, "LUMA-V015", "enum table has an invalid or duplicate enum name") unless valid_enum_names?(names)
          @enum_names = names.map(&:to_sym)
        end

        # 構造体表と同じ規則(空でなく、重複せず、組込み型名と衝突しない)に加え、構造体名とも衝突しない。
        def valid_enum_names?(names)
          struct_names = @program.structs.map { |s| s.respond_to?(:name) ? s.name : nil }
          valid_names?(names) && names.none? { |name| struct_names.include?(name) }
        end

        def check_enum_variants
          @program.enums.each do |enum|
            variants = enum.variants
            unless well_formed_variants?(variants)
              fail_at(-1, "LUMA-V015",
                      "enum #{enum.name.inspect} has a malformed variant list")
            end
            unless variants.map(&:first).uniq.length == variants.length
              fail_at(-1, "LUMA-V015", "enum #{enum.name.inspect} has duplicate constructor names")
            end
            bad = variants.flat_map(&:last).find { |type| !known_type?(type) }
            fail_at(-1, "LUMA-V015", "enum #{enum.name.inspect} has unknown type #{bad.inspect}") if bad
          end
        end

        def well_formed_variants?(variants)
          variants.is_a?(Array) && variants.all? do |v|
            v.is_a?(Array) && v.length == 2 && v[0].is_a?(String) && v[1].is_a?(Array) && v[1].all?(Symbol)
          end
        end
      end
    end
  end
end

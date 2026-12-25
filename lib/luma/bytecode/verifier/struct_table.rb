# frozen_string_literal: true

module Luma
  module Bytecode
    class Verifier
      # 構造体表の検査(ADR 0013)。Structureが使う。名前は空でなく重複せず組込み型名と衝突しない。
      # フィールド名は文字列で重複せず、型は組込み型か表の構造体。
      module StructTable
        RESERVED_NAMES = %w[Int Bool Unit String Bytes Never Array Map Fn].freeze

        private

        # 組込み型、構造体表の名前、または要素の型が既知の配列型(ADR 0017)。
        def known_type?(type)
          return true if %i[Int Bool Unit String Bytes].include?(type) || @struct_names.include?(type) ||
                         @enum_names.include?(type)

          return known_type?(Types.element(type)) if Types.array?(type)

          Types.map?(type) && Types::MAP_KEY_TYPES.include?(Types.map_key(type)) && known_type?(Types.map_value(type))
        end

        def check_struct_table
          structs = @program.structs
          names = structs.map { |s| s.respond_to?(:name) ? s.name : nil }
          fail_at(-1, "LUMA-V013", "struct table has an invalid or duplicate struct name") unless valid_names?(names)
          @struct_names = names.map(&:to_sym)
          structs.each { |struct| check_struct_fields(struct) }
        end

        def valid_names?(names)
          names.all? { |n| n.is_a?(String) && !n.empty? && !RESERVED_NAMES.include?(n) } &&
            names.uniq.length == names.length
        end

        def check_struct_fields(struct)
          fields = struct.fields
          unless well_formed?(fields)
            fail_at(-1, "LUMA-V013", "struct #{struct.name.inspect} has a malformed field list")
          end
          unless fields.map(&:first).uniq.length == fields.length
            fail_at(-1, "LUMA-V013", "struct #{struct.name.inspect} has duplicate field names")
          end
          bad = fields.find { |_, type| !known_type?(type) }
          fail_at(-1, "LUMA-V013", "struct #{struct.name.inspect} field has unknown type #{bad[1].inspect}") if bad
        end

        def well_formed?(fields)
          fields.is_a?(Array) && fields.all? { |f| f.is_a?(Array) && f.length == 2 && f[0].is_a?(String) }
        end
      end
    end
  end
end

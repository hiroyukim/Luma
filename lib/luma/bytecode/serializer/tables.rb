# frozen_string_literal: true

module Luma
  module Bytecode
    module Serializer
      # 構造体表・配列型表・列挙型表の読込み。形の検査だけを行い、意味(型が既知か)はVerifierに任せる。
      module Tables
        private

        def decode_struct(entry, index)
          entry = object(entry, "struct #{index}")
          fields = list(entry, "fields").map do |field|
            field = object(field, "struct #{index} field")
            [string(field, "name", "struct #{index} field name"),
             type_symbol(string(field, "type", "struct #{index} field type"))]
          end
          StructType.new(name: string(entry, "name", "struct #{index} name"), fields: fields)
        end

        # 配列型表(ADR 0017)。キーが無い文書は空の表として読む(後から足した互換の項目)。
        def decode_array_types(document)
          return [] unless document.key?("array_types")

          types = list(document, "array_types")
          malformed("array_types must be strings") unless types.all?(String)
          types.map { |type| type_symbol(type) }
        end

        # Map型表(ADR 0061)。キーが無い文書は空の表として読む(同じ互換の項目)。
        def decode_map_types(document)
          return [] unless document.key?("map_types")

          types = list(document, "map_types")
          malformed("map_types must be strings") unless types.all?(String)
          types.map { |type| type_symbol(type) }
        end

        # ブロック型表(ADR 0021)。キーが無い文書は空の表として読む(同じ互換の項目)。
        def decode_block_types(document)
          return [] unless document.key?("block_types")

          types = list(document, "block_types")
          malformed("block_types must be strings") unless types.all?(String)
          types.map { |type| type_symbol(type) }
        end

        # 列挙型表(ADR 0018)。キーが無い文書は空の表として読む(同じ互換の項目)。
        def decode_enums(document)
          return [] unless document.key?("enums")

          list(document, "enums").each_with_index.map { |entry, index| decode_enum(entry, index) }
        end

        def decode_enum(entry, index)
          entry = object(entry, "enum #{index}")
          variants = list(entry, "variants").map do |variant|
            variant = object(variant, "enum #{index} variant")
            types = list(variant, "fields")
            malformed("enum #{index} variant fields must be strings") unless types.all?(String)
            [string(variant, "name", "enum #{index} variant name"), types.map { |type| type_symbol(type) }]
          end
          EnumType.new(name: string(entry, "name", "enum #{index} name"), variants: variants)
        end
      end
    end
  end
end

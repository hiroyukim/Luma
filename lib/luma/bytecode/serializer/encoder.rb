# frozen_string_literal: true

require_relative "../../execution_result"

module Luma
  module Bytecode
    module Serializer
      # Program -> JSON用のHash/Array/文字列/整数。
      module Encoder
        module_function

        # 任意精度整数は10進文字列(JSONの数値はdoubleに丸める実装があるため)。
        def constant(value)
          case value
          when Integer then { type: "int", value: value.to_s }
          when true, false then { type: "bool", value: value }
          when UNIT then { type: "unit" }
          when String then { type: "string", value: value }
          else raise ArgumentError, "unserializable constant: #{value.inspect}"
          end
        end

        # 構造体表・配列型表・列挙型表。
        def type_tables(program)
          { structs: program.structs.map { |s| struct_type(s) }, array_types: program.array_types.map(&:to_s),
            enums: program.enums.map { |e| enum_type(e) }, block_types: program.block_types.map(&:to_s) }
            .merge(map_type_table(program))
        end

        # Map型表(ADR 0061)は、Mapを使うプログラムだけに書く。使わないプログラムの .lbc は従来と同じ内容になる。
        def map_type_table(program)
          program.map_types.empty? ? {} : { map_types: program.map_types.map(&:to_s) }
        end

        def struct_type(struct)
          { name: struct.name, fields: struct.fields.map { |name, type| { name: name, type: type.to_s } } }
        end

        def enum_type(enum)
          { name: enum.name,
            variants: enum.variants.map { |name, types| { name: name, fields: types.map(&:to_s) } } }
        end

        def function(function)
          { name: function.name, params: function.params.map(&:to_s), return_type: function.return_type.to_s,
            locals: function.locals, entry: function.entry }
        end

        def instruction(instruction, span)
          { op: instruction.opcode.to_s, operand: instruction.operand,
            span: span && { source_id: span.source_id, start_byte: span.start_byte, end_byte: span.end_byte } }
        end
      end
    end
  end
end

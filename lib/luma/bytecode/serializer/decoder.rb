# frozen_string_literal: true

require "json"
require_relative "fields"

module Luma
  module Bytecode
    module Serializer
      # JSON -> Program。形の検査だけを行い、意味(範囲・型・スタック)はVerifierに任せる。
      class Decoder
        include Fields

        OPCODE_FORMAT = /\A[A-Z][A-Z_]{0,31}\z/

        def initialize(text)
          @text = text
        end

        def decode
          document = parse
          check_header(document)
          [build_program(document), decode_source(document["source"])]
        end

        private

        def build_program(document)
          instructions = list(document, "instructions")
          Program.new(
            instructions: instructions.each_with_index.map { |h, i| decode_instruction(h, i) },
            constants: list(document, "constants").each_with_index.map { |h, i| decode_constant(h, i) },
            spans: instructions.map { |h| decode_span(h) },
            functions: list(document, "functions").each_with_index.map { |h, i| decode_function(h, i) },
            top_locals: natural(document, "top_locals", "top_locals"),
            structs: list(document, "structs").each_with_index.map { |h, i| decode_struct(h, i) },
            array_types: decode_array_types(document)
          )
        end

        # 配列型表(ADR 0017)。キーが無い文書は空の表として読む(後から足した互換の項目)。
        def decode_array_types(document)
          return [] unless document.key?("array_types")

          types = list(document, "array_types")
          malformed("array_types must be strings") unless types.all?(String)
          types.map { |type| type_symbol(type) }
        end

        # JSON::NestingErrorはParserErrorの下位クラス。
        def parse
          text = @text.dup.force_encoding(Encoding::UTF_8)
          fail_with("LUMA-B001", "bytecode is not valid JSON: invalid UTF-8") unless text.valid_encoding?
          JSON.parse(text, max_nesting: MAX_NESTING)
        rescue JSON::ParserError => e
          fail_with("LUMA-B001", "bytecode is not valid JSON: #{e.message.lines.first.to_s.strip[0, 80]}")
        end

        def check_header(document)
          fail_with("LUMA-B002", "bytecode must be a JSON object") unless document.is_a?(Hash)
          fail_with("LUMA-B002", "not a #{FORMAT} file (format marker missing)") unless document["format"] == FORMAT
          version = document["format_version"]
          fail_with("LUMA-B002", "format_version is required and must be an integer") unless version.is_a?(Integer)
          return if version == FORMAT_VERSION

          fail_with("LUMA-B003", "unsupported format_version #{version} (this luma reads #{FORMAT_VERSION})")
        end

        def decode_constant(entry, index)
          entry = object(entry, "constant #{index}")
          case entry["type"]
          when "int" then decimal(string(entry, "value", "constant #{index} value"), index)
          when "bool" then boolean(entry["value"], index)
          when "unit" then UNIT
          when "string" then string(entry, "value", "constant #{index} value").freeze
          else malformed("constant #{index} has unknown type #{entry['type'].inspect[0, 40]}")
          end
        end

        def decode_instruction(entry, index)
          entry = object(entry, "instruction #{index}")
          opcode = string(entry, "op", "instruction #{index} op")
          malformed("instruction #{index} has a malformed opcode name") unless OPCODE_FORMAT.match?(opcode)
          Instruction.new(opcode: opcode.to_sym, operand: decode_operand(entry["operand"], index))
        end

        # オペランドはnil・整数・整数2個の配列(CALLとGET_FIELD)のどれか。範囲はVerifierが見る。
        def decode_operand(operand, index)
          return operand if operand.nil? || operand.is_a?(Integer)
          return operand.freeze if operand.is_a?(Array) && operand.length == 2 && operand.all?(Integer)

          malformed("instruction #{index} operand must be null, an integer or a pair of integers")
        end

        def decode_span(entry)
          malformed("instruction without span key") unless entry.key?("span")
          span = entry["span"]
          return nil if span.nil?

          object(span, "span")
          start_id, first, last = %w[source_id start_byte end_byte].map { |k| natural(span, k, "span #{k}") }
          malformed("span end precedes start") if last < first
          Span.new(source_id: start_id, start_byte: first, end_byte: last)
        end

        def decode_function(entry, index)
          entry = object(entry, "function #{index}")
          params = list(entry, "params")
          malformed("function #{index} params must be strings") unless params.all?(String)
          Function.new(name: string(entry, "name", "function #{index} name"), params: params.map { |p| type_symbol(p) },
                       return_type: type_symbol(string(entry, "return_type", "function #{index} return_type")),
                       locals: natural(entry, "locals", "function #{index} locals"),
                       entry: natural(entry, "entry", "function #{index} entry"))
        end

        def decode_struct(entry, index)
          entry = object(entry, "struct #{index}")
          fields = list(entry, "fields").map do |field|
            field = object(field, "struct #{index} field")
            [string(field, "name", "struct #{index} field name"),
             type_symbol(string(field, "type", "struct #{index} field type"))]
          end
          StructType.new(name: string(entry, "name", "struct #{index} name"), fields: fields)
        end

        def decode_source(entry)
          return nil if entry.nil?

          entry = object(entry, "source")
          text = string(entry, "text", "source text")
          malformed("source text is not valid UTF-8") unless text.dup.force_encoding(Encoding::UTF_8).valid_encoding?
          SourceFile.new(path: string(entry, "path", "source path"), text: text)
        end
      end
    end
  end
end

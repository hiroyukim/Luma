# frozen_string_literal: true

require_relative "program"

module Luma
  module Bytecode
    # Programを人が読める一覧にする(`luma disasm`)。表(定数・構造体・関数)と、関数の境界を示した命令列を出す。
    # 位置は、ソースが分かれば 行:列、無ければバイト範囲で示す。
    class Disassembler
      def disassemble(program, source: nil)
        lines = ["format_version #{Serializer::FORMAT_VERSION}", "top_locals #{program.top_locals}"]
        lines += program.constants.each_with_index.map { |c, i| "constant #{i}: #{constant_text(c)}" }
        lines += type_table_lines(program)
        lines += program.functions.each_with_index.map { |f, i| function_text(f, i) }
        lines << "code:"
        "#{(lines + code_lines(program, source)).join("\n")}\n"
      end

      private

      def type_table_lines(program)
        program.structs.map { |s| struct_text(s) } + program.enums.map { |e| enum_text(e) } +
          program.array_types.each_with_index.map { |t, i| "array_type #{i}: #{t}" } +
          program.map_types.each_with_index.map { |t, i| "map_type #{i}: #{t}" } +
          program.block_types.each_with_index.map { |t, i| "block_type #{i}: #{t}" }
      end

      # 関数の入口の直前に `name:` の見出しを入れる。
      def code_lines(program, source)
        entries = program.functions.to_h { |f| [f.entry, f.name] }
        program.instructions.each_with_index.flat_map do |ins, i|
          line = instruction_text(ins, i, program.spans[i], source)
          entries.key?(i) ? ["  #{entries[i]}:", line] : [line]
        end
      end

      def constant_text(value) = value == UNIT ? "unit" : value.inspect

      def struct_text(struct)
        "struct #{struct.name}(#{struct.fields.map { |name, type| "#{name}: #{type}" }.join(', ')})"
      end

      def enum_text(enum)
        variants = enum.variants.map { |name, types| types.empty? ? name : "#{name}(#{types.join(', ')})" }
        "enum #{enum.name}(#{variants.join(', ')})"
      end

      def function_text(function, index)
        "function #{function.name}(#{function.params.join(', ')}): #{function.return_type} " \
          "[index=#{index} locals=#{function.locals} entry=#{function.entry}]"
      end

      def instruction_text(instruction, index, span, source)
        format("  %04d %-26s %s", index, instruction, span_text(span, source)).rstrip
      end

      def span_text(span, source)
        return "" unless span

        range = "[#{span.start_byte},#{span.end_byte})"
        return "; #{range}" unless source && span.start_byte <= source.bytesize

        where = source.location(span.start_byte)
        "; #{where.line}:#{where.column} #{range}"
      end
    end
  end
end

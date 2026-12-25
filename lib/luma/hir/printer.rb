# frozen_string_literal: true

require_relative "printer_enums"

module Luma
  module HIR
    # HIRの観察用の表示(`luma hir`)。インデントで式の木を示し、各行に型(TypeIdと名前)とバイト範囲を付ける。
    # 例: `binary add : Int(t0) [4,9)`。名前は `x#s2` のように、SymbolIdと対で出す。
    class Printer
      include EnumText

      def print(program)
        @types = program.types
        lines = ["hir program (main = #{program.main})", "types: #{type_list}"]
        lines << "structs: #{struct_list}" unless @types.struct_ids.empty?
        lines << "enums: #{enum_list}" unless @types.enum_ids.empty?
        program.functions.each { |function| lines.concat(function_lines(function)) }
        "#{lines.join("\n")}\n"
      end

      private

      def type_list = @types.entries.map { |id, _name| "#{id}=#{@types.display_name(id)}" }.join(", ")

      def struct_list
        @types.struct_ids.map do |id|
          fields = @types.fields_of(id).map { |name, type| "#{name}: #{@types.display_name(type)}" }
          "#{@types.name_of(id)}(#{fields.join(', ')})"
        end.join("; ")
      end

      def function_lines(function)
        names = function.locals.to_h { |local| [local.symbol, local] }
        @names = names
        params = function.params.map { |symbol| local_text(symbol, with_type: true) }.join(", ")
        header = "function #{function.name}##{function.symbol}(#{params}) -> #{type_text(function.return_type)}"
        locals = function.locals.map { |local| local_text(local.symbol, with_type: true) }.join(", ")
        [header, "  locals: #{locals.empty? ? '(none)' : locals}", "  body:", *expr_lines(function.body, 2)]
      end

      def local_text(symbol, with_type: false)
        local = @names.fetch(symbol)
        text = "#{local.name}##{symbol}"
        with_type ? "#{text}: #{@types.display_name(local.type)}" : text
      end

      # 入口以外のファイル(requireで読み込んだもの。source_id != 0)のSpanは、`#1[41,46)` のようにファイル番号を付ける(ADR 0047)。
      # 入口だけのプログラムの表示は従来のまま。
      def span_text(span)
        prefix = span.source_id.to_i.zero? ? "" : "##{span.source_id}"
        "#{prefix}[#{span.start_byte},#{span.end_byte})"
      end

      def type_text(type) = "#{@types.display_name(type)}(#{type})"

      def expr_lines(expr, depth)
        label, children = describe(expr)
        head = "#{'  ' * depth}#{label} : #{type_text(expr.type)} #{span_text(expr.span)}"
        [head, *children.flat_map { |child| expr_lines(child, depth + 1) }]
      end

      # [ノードの見出し, 子の式の列]
      def describe(expr)
        case expr
        when Const then ["const #{const_text(expr.value)}", []]
        when LocalGet then ["local.get #{local_text(expr.symbol)}", []]
        when LocalSet then ["local.set #{local_text(expr.symbol)}", [expr.value]]
        when Call then ["call #{expr.name}##{expr.callee}", expr.arguments]
        when Interp then ["interp", expr.parts]
        when BuiltinCall then ["builtin #{expr.name}", expr.arguments]
        else describe_compound(expr)
        end
      end

      # 文字列は引用符付き(Rubyのinspectで、改行などを見える形にする)。
      def const_text(value)
        case value
        when UNIT then "()"
        when String then value.inspect
        else value.to_s
        end
      end

      def describe_compound(expr)
        case expr
        when Unary then ["unary #{expr.op}", [expr.operand]]
        when Binary then ["binary #{expr.op}", [expr.left, expr.right]]
        when Logical then ["logical #{expr.op}", [expr.left, expr.right]]
        when If then ["if", [expr.condition, expr.then_branch, expr.else_branch].compact]
        when While then ["while", [expr.condition, expr.body]]
        when Block then ["block", expr.statements]
        when Return then ["return", [expr.value].compact]
        else describe_heap(expr)
        end
      end

      def describe_heap(expr)
        case expr
        when StructNew then ["struct_new #{expr.name}", expr.fields]
        when FieldGet then ["field_get #{expr.name}", [expr.object]]
        else describe_enum(expr)
        end
      end

      def describe_array(expr)
        case expr
        when ArrayLit then ["array_lit", expr.elements]
        when Index then ["index", [expr.array, expr.index]]
        when ArrayPush then ["array_push", [expr.array, expr.value]]
        when ArraySet then ["array_set", [expr.array, expr.index, expr.value]]
        else describe_block(expr)
        end
      end

      # doブロック(ADR 0052)。ブロックの中だけのローカルの名前は、ここで引けるようにする。
      def describe_block(expr)
        case expr
        when DoBlock
          params = block_names(expr, expr.params)
          ["do_block(params: #{params}, captures: #{block_names(expr, expr.captures)})", [expr.body]]
        when BlockCall then ["block_call(#{local_text(expr.block)})", expr.arguments]
        when Each then ["each", [expr.array, expr.block]]
        end
      end

      def block_names(block, symbols)
        @names = @names.merge(block.locals.to_h { |local| [local.symbol, local] })
        symbols.map { |symbol| local_text(symbol) }.join(", ")
      end
    end
  end
end

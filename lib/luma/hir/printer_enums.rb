# frozen_string_literal: true

module Luma
  module HIR
    class Printer
      # 列挙型(ADR 0039)の表示。Printerが使う(@types・local_text・describe_array はPrinter側)。
      module EnumText
        private

        # 例: `Shape(Circle(Int), Rect(Int, Int), Empty); Option[Int](Some(Int), None)`
        def enum_list
          @types.enum_ids.map do |id|
            variants = @types.variants_of(id).map do |constructor, types|
              names = types.map { |type| @types.display_name(type) }
              names.empty? ? constructor : "#{constructor}(#{names.join(', ')})"
            end
            "#{@types.name_of(id)}(#{variants.join(', ')})"
          end.join("; ")
        end

        def describe_enum(expr)
          case expr
          when VariantNew then ["variant_new #{expr.constructor}", expr.fields]
          when Try then ["try", [expr.operand]]
          when Case then ["case", [expr.subject, *expr.arms]]
          when CaseArm then ["arm #{arm_text(expr)}", [expr.body]]
          when Defer then ["defer(captures: #{expr.captures.map do |symbol|
            local_text(symbol)
          end.join(', ')})", [expr.body]]
          else describe_array(expr)
          end
        end

        # 腕の見出し。束縛は `_` かローカルの名前(SymbolId付き)。else の腕は `else`。
        def arm_text(arm)
          return "else" unless arm.constructor
          return arm.constructor if arm.bindings.empty?

          names = arm.bindings.map { |symbol| symbol ? local_text(symbol) : "_" }
          "#{arm.constructor}(#{names.join(', ')})"
        end
      end
    end
  end
end

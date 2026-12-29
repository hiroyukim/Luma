# frozen_string_literal: true

module Luma
  module HIR
    class Lowering
      # 構造体(ADR 0013・0035)の下げ方。Loweringが使う。フィールドの式は宣言順=左から右に下げる(型検査が宣言順を要求済み)。
      # フィールドを書き換える構文は言語に無い(不変)ので、HIRにも書込みの節点は無い。
      module Structs
        private

        # 型検査が単相化した具体的な構造体の表を、型表の元になる形({名前 => [[フィールド名, 型の名前], ...]})にする。
        # ジェネリックな構造体は、使われた具体化(`Pair[Int,String]`)だけが入る(ADR 0130)。
        def struct_declarations(typed)
          (typed.structs || []).to_h { |name, fields| [name.to_sym, fields] }
        end

        # 宣言した構造体を、宣言順に型表へ載せる。フィールドの型が範囲外(Bytes・列挙型など)・自己参照なら H001。
        def intern_structs(program)
          program.items.grep(AST::StructDef).each do |definition|
            next unless definition.params.empty? # 雛形は載せない。使われた具体化は使用位置で載る(ADR 0130)
            next if @types.id_of(definition.name)

            bad = definition.fields.find { |field| @types.id_of(TypeChecker.type_symbol(field.type)).nil? }
            if bad
              unsupported!("struct '#{definition.name}' with field type #{TypeChecker.type_symbol(bad.type)}", bad.span)
            end
            unsupported!("recursive struct '#{definition.name}'", definition.span)
          end
        end

        def lower_struct(typed, type)
          node = typed.node
          if node.is_a?(AST::StructNew)
            StructNew.new(name: node.name, fields: lower_all(typed.children), type: type, span: node.span)
          else
            FieldGet.new(object: lower_expr(typed.children.first), name: node.name, type: type, span: node.span)
          end
        end
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  module HIR
    class Lowering
      # 構造体(ADR 0013・0035)の下げ方。Loweringが使う。フィールドの式は宣言順=左から右に下げる(型検査が宣言順を要求済み)。
      # フィールドを書き換える構文は言語に無い(不変)ので、HIRにも書込みの節点は無い。
      module Structs
        private

        # 宣言した構造体を型表の元になる形({名前 => [[フィールド名, 型の名前], ...]})にする。
        def struct_declarations(program)
          program.items.grep(AST::StructDef).to_h do |definition|
            [definition.name.to_sym, definition.fields.map { |f| [f.name, TypeChecker.type_symbol(f.type)] }]
          end
        end

        # 宣言した構造体を、宣言順に型表へ載せる。フィールドの型が範囲外(Bytes・列挙型など)・自己参照なら H001。
        def intern_structs(program)
          program.items.grep(AST::StructDef).each do |definition|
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

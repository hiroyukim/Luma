# frozen_string_literal: true

module Luma
  class TypeChecker
    # 列挙型の宣言とコンストラクタの検査(ADR 0016・0018)。列挙型は公称型で、型名のシンボル(:Shape)で表す。
    # コンストラクタ名は全体で一意の名前空間に置く(関数名・ローカル名と衝突させない)。
    module Enums
      # variantsは宣言順の {コンストラクタ名 => Ctor}。
      EnumInfo = Struct.new(:name, :variants)
      Ctor = Struct.new(:enum, :index, :name, :types)

      private

      # 型の宣言を、列挙型名 → 構造体 → コンストラクタの引数の順に集める(互いに前方参照できる)。
      def collect_declarations(program)
        struct_defs = program.items.grep(AST::StructDef)
        enum_defs = program.items.grep(AST::EnumDef)
        collect_enums(enum_defs, struct_defs)
        collect_structs(struct_defs)
        collect_variants(enum_defs)
        program.items.grep(AST::Def).each do |definition|
          reject_constructor_name(definition.name, definition.span) # 関数名も同じ名前空間
        end
      end

      # 列挙型名を先に全部登録する(構造体のフィールドや他の列挙型から前方参照できる)。
      def collect_enums(enum_defs, struct_defs)
        taken = struct_defs.map(&:name)
        @enums = {}
        enum_defs.each do |definition|
          if Structs::RESERVED_TYPE_NAMES.include?(definition.name) || taken.include?(definition.name)
            fail_at("LUMA-T005", "enum '#{definition.name}' is already defined or is a built-in type name",
                    definition.span)
          end
          taken << definition.name
          @enums[definition.name] = EnumInfo.new(definition.name, {})
        end
        @ctors = {}
      end

      # 構造体名が登録された後で、コンストラクタの引数の型を解決する。
      def collect_variants(enum_defs)
        enum_defs.each do |definition|
          definition.variants.each_with_index do |variant, index|
            if @ctors.key?(variant.name)
              fail_at("LUMA-T005", "constructor '#{variant.name}' is already defined", variant.span)
            end
            ctor = Ctor.new(definition.name, index, variant.name, variant.types.map { |t| resolve_type(t) })
            @ctors[variant.name] = ctor
            @enums.fetch(definition.name).variants[variant.name] = ctor
          end
        end
      end

      # コンストラクタ名をローカル変数・引数・束縛に使うと、`Name` の意味が文脈で変わるので拒否する。
      def reject_constructor_name(name, span)
        return unless @ctors.key?(name)

        fail_at("LUMA-T005", "'#{name}' is a constructor name and cannot name a variable or function", span)
      end

      def check_named_call(node)
        ctor = @ctors[node.name]
        ctor ? check_ctor_call(node, ctor) : check_call(node)
      end

      def check_ctor_var(node)
        ctor = @ctors.fetch(node.name)
        unless ctor.types.empty?
          fail_at("LUMA-T009", "constructor '#{ctor.name}' takes #{ctor.types.length} argument(s); " \
                               "write #{ctor.name}(...)", node.span)
        end
        TypedNode.new(node, ctor.enum.to_sym)
      end

      def check_ctor_call(node, ctor)
        if node.arguments.length != ctor.types.length
          fail_at("LUMA-T009", "constructor '#{ctor.name}' takes #{ctor.types.length} argument(s), " \
                               "got #{node.arguments.length}", node.span)
        end
        args = node.arguments.zip(ctor.types).map do |arg, type|
          expect_type(check_expr(arg), type, "argument of #{ctor.name}")
        end
        TypedNode.new(node, ctor.enum.to_sym, args)
      end
    end
  end
end

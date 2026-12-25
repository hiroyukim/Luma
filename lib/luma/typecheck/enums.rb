# frozen_string_literal: true

module Luma
  class TypeChecker
    # 列挙型の宣言とコンストラクタの検査(ADR 0016・0018・0019)。列挙型は公称型で、型名のシンボル(:Shape)で表す。
    # ジェネリックな列挙型は単相化した具体的な型(:"Option[Int]")ごとに1つの EnumInfo を持つ(Generics)。
    # コンストラクタ名は全体で一意の名前空間に置く(関数名・ローカル名と衝突させない)。
    module Enums
      include Generics
      include Instantiation
      include Inference

      private

      # 型の宣言を、雛形と名前 → 構造体名 → 具体化 → 構造体のフィールドの順に集める(互いに前方参照できる)。
      def collect_declarations(program)
        struct_defs = program.items.grep(AST::StructDef)
        @enums = {}
        @instance_count = 0
        register_templates(Generics::PRELUDE + program.items.grep(AST::EnumDef), struct_defs)
        register_struct_names(struct_defs)
        instantiate_plain_enums
        resolve_struct_fields(struct_defs)
        validate_generic_templates
        program.items.grep(AST::Def).each do |definition|
          reject_constructor_name(definition.name, definition.span) # 関数名も同じ名前空間
        end
      end

      # 型検査の結果として渡す列挙型表: [[型名, [[コンストラクタ名, 引数の型の列], ...]], ...]。生成順(宣言順が先)。
      def enum_table
        @enums.values.map do |info|
          [info.name, info.variants.values.map { |ctor| [ctor.name, ctor.types] }]
        end
      end

      # コンストラクタ名をローカル変数・引数・束縛に使うと、`Name` の意味が文脈で変わるので拒否する。
      def reject_constructor_name(name, span)
        return unless @ctors.key?(name)

        fail_at("LUMA-T005", "'#{name}' is a constructor name and cannot name a variable or function", span)
      end

      def check_named_call(node, expected = nil)
        decl = @ctors[node.name]
        fail_at("LUMA-T044", "constructor '#{node.name}' does not take a block", node.span) if decl && node.block
        return check_ctor_call(node, decl, expected) if decl
        return check_block_invoke(node) if block_local?(node.name)
        return check_map_new(node) if map_constructor?(node)

        check_call(node)
      end

      def check_ctor_var(node, expected)
        decl = @ctors.fetch(node.name)
        unless decl.type_refs.empty?
          fail_at("LUMA-T009", "constructor '#{decl.name}' takes #{decl.type_refs.length} argument(s); " \
                               "write #{decl.name}(...)", node.span)
        end
        check_ctor_args(node, decl, [], expected)
      end

      def check_ctor_call(node, decl, expected)
        if node.arguments.length != decl.type_refs.length
          fail_at("LUMA-T009", "constructor '#{decl.name}' takes #{decl.type_refs.length} argument(s), " \
                               "got #{node.arguments.length}", node.span)
        end
        check_ctor_args(node, decl, node.arguments, expected)
      end

      # 型パラメータは、期待される型(同じ雛形の型のとき)か、引数の型から決める。決まらなければT026(ADR 0019)。
      def check_ctor_args(node, decl, arg_nodes, expected)
        template = @templates.fetch(decl.template)
        bindings = expected_bindings(template, expected)
        if bindings.length == template.params.length
          return build_ctor(node, template, decl, bindings, arg_nodes) { |i, type| check_expr(arg_nodes[i], type) }
        end

        typed = infer_arguments(decl, template, bindings, arg_nodes)
        missing = template.params - bindings.keys
        unless missing.empty?
          fail_at("LUMA-T026", "cannot infer type parameter(s) #{missing.join(', ')} of #{template.name} for " \
                               "'#{decl.name}'; give the type with a declaration or a typed position", node.span)
        end
        build_ctor(node, template, decl, bindings, arg_nodes) { |i, _| typed.fetch(i) }
      end

      # 引数を左から検査しながら、型パラメータを束縛する。すでに決まった型パラメータだけで決まる引数の型は、
      # 期待型として使う(`Cons(1, Nil)` の Nil)。
      def infer_arguments(decl, template, bindings, arg_nodes)
        arg_nodes.each_with_index.map do |arg, i|
          hint = known_type(decl.type_refs[i], bindings, template.params)
          typed = check_expr(arg, hint)
          unify(decl.type_refs[i], typed.type, bindings, template.params) unless typed.type == :Never
          typed
        end
      end

      def build_ctor(node, template, decl, bindings, arg_nodes)
        instance = instantiate(template, template.params.map { |name| bindings.fetch(name) }, node.span)
        types = @enums.fetch(instance.to_s).variants.fetch(decl.name).types
        args = arg_nodes.each_index.map do |i|
          expect_type(yield(i, types[i]), types[i], "argument of #{decl.name}")
        end
        TypedNode.new(node, instance, args)
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  class TypeChecker
    # 型名の解決と単相化(ADR 0016・0019)。ジェネリックな雛形に型引数を与えて具体的な列挙型を作り、その上限を守る。
    module Instantiation
      private

      def with_type_params(params)
        saved = @tparams
        @tparams = params
        yield
      ensure
        @tparams = saved
      end

      # 雛形に型引数を与えて、具体的な列挙型を(まだ無ければ)作る。作る前に登録するので、自己参照も解決できる。
      def instantiate(template, args, span)
        type = Types.applied(template.name, args)
        return type if @validating || @enums.key?(type.to_s)

        check_instance_limit(template, span)
        info = Generics::EnumInfo.new(type.to_s, template.name, {})
        @enums[type.to_s] = info
        with_type_params(template.params.zip(args).to_h) { fill_variants(info, template) }
        type
      end

      def check_instance_limit(template, span)
        return if template.params.empty?

        @instance_count += 1
        return if @instance_count <= Generics::MAX_INSTANCES

        fail_at("LUMA-T022", "monomorphization limit exceeded: more than #{Generics::MAX_INSTANCES} generic " \
                             "instances (polymorphic recursion?) while expanding '#{template.name}'", span)
      end

      def resolve_applied(template, type_ref)
        unless type_ref.args.length == template.params.length
          fail_at("LUMA-T024", "type '#{template.name}' takes #{template.params.length} type argument(s), " \
                               "got #{type_ref.args.length}", type_ref.span)
        end
        instantiate(template, type_ref.args.map { |arg| resolve_type(arg) }, type_ref.span)
      end

      # 型パラメータの名前は、引数を持たない型名としてだけ使える。
      def resolve_type_param(type_ref)
        unless type_ref.args.empty?
          fail_at("LUMA-T024", "type parameter '#{type_ref.name}' does not take type arguments", type_ref.span)
        end
        @tparams.fetch(type_ref.name)
      end

      def fill_variants(info, template)
        template.variants.each_with_index do |variant, index|
          types = variant.types.map { |t| resolve_type(t) }
          info.variants[variant.name] = Generics::Ctor.new(info.name, index, variant.name, types)
        end
      end

      # 型名を型の記号へ。ジェネリックな列挙型は、型引数ごとに具体的な型へ単相化する。
      def resolve_type(type_ref)
        reject_function_type(type_ref) if type_ref.is_a?(AST::FuncTypeRef)
        name = type_ref.name
        return resolve_type_param(type_ref) if @tparams&.key?(name)
        return resolve_array_type(type_ref) if name == "Array"
        return resolve_map_type(type_ref) if name == "Map"
        return resolve_applied_struct(@struct_templates.fetch(name), type_ref) if @struct_templates.key?(name)
        return resolve_applied(@templates.fetch(name), type_ref) if @templates.key?(name)

        resolve_plain_type(type_ref)
      end

      def resolve_plain_type(type_ref)
        name = type_ref.name
        return resolve_array_type(type_ref) if type_ref.args.any? # T024(Array以外は型引数を取らない)
        return TYPES.fetch(name) if TYPES.key?(name)
        return name.to_sym if @structs.key?(name)

        if @interface_names.include?(name)
          fail_at("LUMA-T067", "interface '#{name}' cannot be used as a type (resolution is static; " \
                               "write the implementing type)", type_ref.span)
        end

        fail_at("LUMA-T002", "undefined type '#{name}'", type_ref.span)
      end
    end
  end
end

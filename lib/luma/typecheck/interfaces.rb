# frozen_string_literal: true

module Luma
  class TypeChecker
    # インターフェースと実装の宣言の登録(Issue #22、ADR 0016 第3節、ADR 0026)。実装は明示的な `impl` だけで、構造的な
    # 一致では満たさない。型とインターフェースの組ごとに実装は1つ。実装のメソッドは、先頭に `self` を足した通常の関数
    # (`Type@Iface.method`)へ下げて検査する。型パラメータ制約・既定メソッド・インターフェース同士の継承は未決(ADR 0016)。
    module Interfaces
      InterfaceInfo = Struct.new(:name, :signatures, :span)
      # 型のメソッド表の項目。functionは下げた関数の名前(Luma::Interfaces.function_name)。
      MethodEntry = Struct.new(:interface, :function)

      private

      # 型の宣言より先に、インターフェース名だけを集める(構造体のフィールドに書かれた名前をT067にするため)。
      def register_interface_names(program)
        @interface_names = program.items.grep(AST::InterfaceDef).map(&:name)
        @interfaces = {}
        @methods = {}
        @impls = []
      end

      # インターフェースと実装の宣言を検査して登録し、実装のメソッドを下げた関数の列を返す。
      def register_interfaces(program)
        program.items.grep(AST::InterfaceDef).each { |definition| register_interface(definition) }
        program.items.grep(AST::ImplDef).flat_map { |impl| register_impl(impl) }
      end

      def register_interface(definition)
        name = definition.name
        if Structs::RESERVED_TYPE_NAMES.include?(name) || declared_type_name?(name) ||
           @interfaces.key?(name)
          fail_at("LUMA-T005", "interface '#{name}' is already defined or is the name of a type", definition.span)
        end
        @interfaces[name] = InterfaceInfo.new(name, signatures_of(definition), definition.span)
      end

      def signatures_of(definition)
        definition.signatures.each_with_object({}) do |sig, table|
          if table.key?(sig.name)
            fail_at("LUMA-T005", "method '#{sig.name}' is declared twice in '#{definition.name}'", sig.span)
          end
          reject_method_params(sig)
          table[sig.name] = Signature.new(sig.params.map { |param| resolve_type(param.type) },
                                          resolve_type(sig.return_type))
        end
      end

      # `self` は暗黙の仮引数なので宣言できない。仮引数名の重複も拒否する。
      def reject_method_params(definition)
        names = definition.params.map(&:name)
        definition.params.each do |param|
          if param.name == Luma::Interfaces::SELF
            fail_at("LUMA-T005", "'self' is an implicit parameter of a method and cannot be declared", param.span)
          end
          next unless names.count(param.name) > 1

          fail_at("LUMA-T005", "parameter '#{param.name}' is already declared", param.span)
        end
      end

      def register_impl(impl)
        interface = @interfaces[impl.interface]
        fail_at("LUMA-T060", "undefined interface '#{impl.interface}'", impl.interface_span) unless interface
        type = impl_target(impl.type)
        if @impls.include?([type, impl.interface])
          fail_at("LUMA-T062", "'#{type}' already implements '#{impl.interface}'", impl.span)
        end
        @impls << [type, impl.interface]
        check_impl_defs(impl)
        Luma::Interfaces.lower(impl).tap do |lowered|
          lowered.zip(impl.defs) { |function, definition| register_method(type, impl.interface, function, definition) }
        end
      end

      def register_method(type, interface, function, definition)
        entries = (@methods[type] ||= {})[definition.name] ||= []
        entries << MethodEntry.new(interface, function.name)
      end

      # 実装できる型は、利用者が宣言した構造体と、型パラメータを持たない列挙型だけ(孤児規則。ADR 0026 第2節の暫定判断)。
      def impl_target(ref)
        name = ref.is_a?(AST::TypeRef) ? ref.name : nil
        return name if name && ref.args.empty? && user_type?(name)

        reject_impl_target(ref, name)
      end

      def reject_impl_target(ref, name)
        if @interface_names.include?(name)
          fail_at("LUMA-T067", "interface '#{name}' cannot be used as a type", ref.span)
        end
        known = name && (Structs::RESERVED_TYPE_NAMES.include?(name) || @templates.key?(name) || @structs.key?(name) ||
                          @struct_templates.key?(name))
        fail_at("LUMA-T002", "undefined type '#{name || ref}'", ref.span) unless known
        fail_at("LUMA-T061", "cannot implement an interface for '#{ref}': only structs and non-generic enums " \
                             "declared in the program can implement interfaces", ref.span)
      end

      def user_type?(name)
        return true if @structs.key?(name)

        template = @templates[name]
        !template.nil? && template.params.empty? && !Generics::PRELUDE_NAMES.include?(name)
      end

      def check_impl_defs(impl)
        impl.defs.each_with_index do |definition, index|
          unless definition.type_params.empty?
            fail_at("LUMA-T068", "method '#{definition.name}' cannot have type parameters", definition.span)
          end
          reject_method_params(definition)
          next unless impl.defs.first(index).any? { |earlier| earlier.name == definition.name }

          fail_at("LUMA-T005", "method '#{definition.name}' is defined twice in this impl", definition.span)
        end
      end
    end
  end
end

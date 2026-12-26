# frozen_string_literal: true

module Luma
  class TypeChecker
    # ジェネリックな関数の特殊化(ADR 0022)。呼出し `f[Int](x)` ごとに特殊化 "f[Int]" を(まだ無ければ)作って検査待ちに入れ、
    # 上限(総数256・深さ8)と多相再帰を T022 で拒否する。
    module Specialization
      # 特殊化の総数の上限と、特殊化が別の特殊化を呼んで広がる深さの上限(ADR 0006: 暫定256と8。T022)。
      MAX_FUNCTION_INSTANCES = 256
      MAX_INSTANTIATION_DEPTH = 8

      # 特殊化された関数。nameは "f[Int]"、bindingsは型パラメータ名 => 型の記号、depthは生成された深さ。
      FunctionInstance = Struct.new(:name, :template, :bindings, :depth)

      private

      # `f[Int](x)` の検査。型引数の個数・型名を調べ、特殊化を(まだ無ければ)作り、その関数への通常の呼出しとして扱う。
      def check_generic_call(node)
        definition = @generic_fns.fetch(node.name)
        check_type_argument_count(node, definition)
        reject_polymorphic_self_call(node, definition)
        args = node.type_args.map { |type_arg| resolve_type(type_arg) }
        check_bounds_satisfied(definition, args, node.span)
        check_specialized_call(node, instantiate_function(definition, args, node.span))
      end

      def check_type_argument_count(node, definition)
        return if node.type_args.length == definition.type_params.length

        fail_at("LUMA-T024", "function '#{node.name}' takes #{definition.type_params.length} type argument(s), " \
                             "got #{node.type_args.length}; write #{node.name}[Type](...)", node.span)
      end

      # 境界つきの型パラメータの型引数が、境界のインターフェースを実装しているか(ADR 0080・0087)。呼出し全体のSpanでT071。
      # 本体の検査中の不透明な型 `T` は、同じ境界を持つときに満たす。
      def check_bounds_satisfied(definition, args, span)
        definition.type_params.zip(definition.bounds, args).each do |param, bound, arg|
          next if bound.nil? || implements_bound?(arg, bound.name)

          fail_at("LUMA-T071", "type argument '#{arg}' for '#{param}' of '#{definition.name}' does not implement " \
                               "interface '#{bound.name}'", span)
        end
      end

      def implements_bound?(type, interface)
        @impls.include?([type.to_s, interface]) || @opaque_bounds&.[](type.to_s) == interface
      end

      # 特殊化した関数への通常の呼出しとして、引数(とブロック)を検査する。型付きの木には特殊化の名前の呼出しを置く。
      def check_specialized_call(node, instance)
        call = AST::Call.new(name: instance.name, arguments: node.arguments, block: node.block, span: node.span)
        sig = @functions.fetch(instance.name)
        typed_args = check_arguments(call, explicit_params(call, sig), "function")
        typed_args << check_do_block(node.block, sig.params.last) if node.block
        TypedNode.new(call, sig.return_type, typed_args)
      end

      # 多相再帰(自分自身を、自分の型パラメータそのままではない型引数で呼ぶ)は初版で拒否する(T022)。
      def reject_polymorphic_self_call(node, definition)
        return unless @current_instance&.template.equal?(definition)
        return if node.type_args.map(&:to_s) == definition.type_params

        fail_at("LUMA-T022", "polymorphic recursion is not supported: '#{node.name}' calls itself with " \
                             "different type arguments", node.span)
      end

      # 型引数ごとの特殊化を(まだ無ければ)作って検査待ちに入れる。上限を超えたらT022。
      def instantiate_function(definition, args, span)
        name = Types.applied(definition.name, args).to_s
        existing = @fn_instances[name]
        return existing if existing

        depth = (@current_instance&.depth || 0) + 1
        check_function_limits(definition, depth, span)
        bindings = definition.type_params.zip(args).to_h
        instance = FunctionInstance.new(name, definition, bindings, depth)
        @functions[name] = with_type_params(bindings) do
          Signature.new(resolve_param_types(definition), resolve_type(definition.return_type))
        end
        @fn_instances[name] = instance
        @fn_queue << instance
        instance
      end

      def check_function_limits(definition, depth, span)
        if depth > MAX_INSTANTIATION_DEPTH
          fail_at("LUMA-T022", "monomorphization depth limit exceeded: specializations of '#{definition.name}' " \
                               "nest deeper than #{MAX_INSTANTIATION_DEPTH} (polymorphic recursion?)", span)
        end
        return if @fn_instances.length < MAX_FUNCTION_INSTANCES

        fail_at("LUMA-T022", "monomorphization limit exceeded: more than #{MAX_FUNCTION_INSTANCES} " \
                             "specializations of generic functions (while expanding '#{definition.name}')", span)
      end

      # 検査待ちの特殊化を、増えなくなるまで検査して、型付きの関数の列を返す(特殊化が別の特殊化を作ることがある)。
      def check_pending_instances
        typed = []
        typed << check_instance(@fn_queue.shift) until @fn_queue.empty?
        typed
      end

      def check_instance(instance)
        saved = @current_instance
        @current_instance = instance
        with_type_params(instance.bindings) { check_def(specialized_def(instance)) }
      ensure
        @current_instance = saved
      end

      # 仮引数と戻り型を具体的な型に置き換えたDef(本体は雛形と同じAST)。コード生成が型の注釈から型の記号を作るため。
      def specialized_def(instance)
        template = instance.template
        sig = @functions.fetch(instance.name)
        params = template.params.zip(sig.params).map do |param, type|
          AST::Param.new(name: param.name, type: type_ref_of(type, param.span), span: param.span)
        end
        AST::Def.new(name: instance.name, params: params, return_type: type_ref_of(sig.return_type, template.span),
                     body: template.body, span: template.span)
      end

      # 型の記号から、同じ型を表す注釈(TypeRef/FuncTypeRef)を作る。
      def type_ref_of(type, span)
        if Types.function?(type)
          return AST::FuncTypeRef.new(params: Types.function_params(type).map { |t| type_ref_of(t, span) },
                                      return_type: type_ref_of(Types.function_return(type), span), span: span)
        end
        parts = Types.split(type)
        return AST::TypeRef.new(name: type.to_s, span: span) unless parts

        AST::TypeRef.new(name: parts[0], args: parts[1].map { |t| type_ref_of(t, span) }, span: span)
      end
    end
  end
end

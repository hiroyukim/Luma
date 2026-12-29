# frozen_string_literal: true

module Luma
  class TypeChecker
    # ジェネリックな関数 `def f[T](x: T): T` と型適用 `f[Int](x)` の単相化(Issue #21・#16、ADR 0006 第3節・0022)。
    # 型引数は呼出しごとに明示する(推論なし)。`f[Int]` と `f[Bool]` はそれぞれ別の関数 "f[Int]"・"f[Bool]" として
    # 型検査され、コード生成以降はジェネリクスを知らない(通常の関数が増えるだけ)。
    # 型パラメータは無制約(ADR 0006): 宣言ごとに、型パラメータを「その名前だけの不透明な型」にして本体を一度検査する
    # (演算や比較は T001)。これは使われなくても行い、結果は捨てる(sandboxed)。
    module GenericFunctions
      include Specialization

      private

      # 関数の署名を集める(普通の関数は @functions、ジェネリックな関数は @generic_fns)。普通の関数の定義の列を返す。
      def collect_functions(program)
        plain, generic = program.items.grep(AST::Def).partition { |d| d.type_params.empty? }
        lowered = register_interfaces(program) # 実装のメソッドは `Type@Iface.method` という通常の関数になる(ADR 0026)
        plain += lowered
        @functions = collect_signatures(plain)
        check_impl_conformance(program)
        @generic_fns = {}
        @fn_instances = {}
        @fn_queue = []
        @current_instance = nil
        register_generic_functions(generic)
        validate_generic_bodies
        plain
      end

      # 普通の関数と、型引数ごとに作られた特殊化を検査する。特殊化ごとに同じ警告が出るので、重複は1つにする。
      def check_definitions(plain)
        children = plain.map { |definition| check_def(definition) } + check_pending_instances
        @warnings.uniq! { |warning| [warning.code, warning.primary_span] }
        children
      end

      def register_generic_functions(defs)
        defs.each do |definition|
          check_generic_params(definition)
          if @functions.key?(definition.name) || @generic_fns.key?(definition.name) || definition.name == Types::MAP
            fail_at("LUMA-T005", "function '#{definition.name}' is already defined", definition.span)
          end
          @generic_fns[definition.name] = definition
          validate_generic_signature(definition)
        end
      end

      # 境界 `[T: Iface]`(ADR 0080・0085・0087)の名前は、宣言されたインターフェースでなければならない。構造体・列挙型・
      # 組込み型・未定義の名前はT060(`impl` の未定義インターフェースと同じ診断)。
      def check_bounds(definition)
        definition.bounds.compact.each do |bound|
          next if @interfaces.key?(bound.name)

          fail_at("LUMA-T060", "bound '#{bound.name}' of type parameter is not a defined interface", bound.span)
        end
      end

      def check_generic_params(definition)
        check_bounds(definition)
        params = definition.type_params
        if params.length > Generics::MAX_PARAMS
          fail_at("LUMA-T023", "function '#{definition.name}' has #{params.length} type parameters; " \
                               "the limit is #{Generics::MAX_PARAMS}", definition.span)
        end
        clash = params.find { |name| params.count(name) > 1 || type_name_taken?(name) }
        return unless clash

        fail_at("LUMA-T005", "type parameter '#{clash}' of '#{definition.name}' is duplicated or is the name " \
                             "of another type", definition.span)
      end

      def type_name_taken?(name)
        Structs::RESERVED_TYPE_NAMES.include?(name) || declared_type_name?(name)
      end

      # 型パラメータを不透明な型として、仮引数と戻り型の型名を解決する(未定義の型名はT002)。
      def validate_generic_signature(definition)
        @validating = true
        with_type_params(opaque_bindings(definition)) do
          resolve_param_types(definition)
          resolve_type(definition.return_type)
        end
      ensure
        @validating = false
      end

      def opaque_bindings(definition) = definition.type_params.to_h { |name| [name, name.to_sym] }

      # 使われているかによらず、型パラメータを不透明な型にして各本体を検査する。結果と作った特殊化は捨てる。
      def validate_generic_bodies
        @generic_fns.each_value do |definition|
          sandboxed do
            with_opaque_bounds(definition) do
              instantiate_function(definition, definition.type_params.map(&:to_sym), definition.span)
              check_pending_instances
            end
          end
        end
      end

      # 境界つきの不透明な型 `T`(の記号)から境界のインターフェース名への表を、ブロックの間だけ有効にする。この間に
      # 特殊化される別のジェネリックな関数の本体でも、同じ `T` が使われるので表は共有する。
      def with_opaque_bounds(definition)
        saved = @opaque_bounds
        @opaque_bounds = definition.type_params.zip(definition.bounds).select(&:last).to_h { |n, b| [n, b.name] }
        yield
      ensure
        @opaque_bounds = saved
      end

      # 検査の副作用(特殊化・列挙型と構造体の具体化・関数表)を、ブロックの後に元へ戻す。警告だけは残す。
      def sandboxed
        saved = [@enums, @instance_count, @fn_instances, @fn_queue, @functions, @current_instance, @structs]
        @enums = @enums.dup
        @structs = @structs.dup
        @fn_instances = {}
        @fn_queue = []
        @functions = @functions.dup
        yield
      ensure
        @enums, @instance_count, @fn_instances, @fn_queue, @functions, @current_instance, @structs = saved
      end
    end
  end
end

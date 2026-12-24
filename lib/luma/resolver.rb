# frozen_string_literal: true

require_relative "resolver_names"

module Luma
  # 名前解決(設計書3.6、ADR 0023)。モジュールの関数を `Module::name` という名前のトップレベルの関数へ平らにし、
  # 呼出しの名前を解決済みの名前にそろえる。型検査・参照評価器は、この結果だけを見る(モジュールを知らない)。
  # 入力のASTは変えず、必要な部分だけ新しいノードにして返す(変更が無ければ同じProgramを返す)。
  class Resolver
    include ResolverNames

    # コンストラクタと同じ名前の関数は、モジュールの中の呼出し `Some(x)` を奪うので置けない(prelude分)。
    PRELUDE_CONSTRUCTORS = %w[Some None Ok Err].freeze
    TYPE_NAMES = %w[Int Bool Unit String Bytes Never Array Fn Option Result].freeze

    def resolve(program)
      Loader.reject_unloaded(program) # requireが残っていればLoaderを通していない(ADR 0024)
      collect(program)
      @top_functions = program.items.grep(AST::Def).map(&:name)
      items = program.items.flat_map { |item| resolve_item(item) }
      unchanged = items.length == program.items.length && items.zip(program.items).all? { |new, old| new.equal?(old) }
      unchanged ? program : AST::Program.new(items: items, span: program.span)
    end

    private

    # モジュール名 => {関数名 => Def}。宣言の重複と名前の衝突は、ここで拒否する。
    def collect(program)
      @modules = {}
      taken = collect_reserved_names(program)
      program.items.grep(AST::ModuleDef).each do |mod|
        if @modules.key?(mod.name) || taken.include?(mod.name)
          fail_at("LUMA-T005", "module '#{mod.name}' is already defined or is the name of a type", mod.span)
        end
        @modules[mod.name] = collect_functions(mod)
      end
    end

    # 型の名前(モジュール名と共有できない)と、コンストラクタの名前(関数名と共有できない)を集める。
    def collect_reserved_names(program)
      enums = program.items.grep(AST::EnumDef)
      @constructors = PRELUDE_CONSTRUCTORS + enums.flat_map { |e| e.variants.map(&:name) }
      TYPE_NAMES + program.items.grep(AST::StructDef).map(&:name) + enums.map(&:name) +
        program.items.grep(AST::InterfaceDef).map(&:name)
    end

    def collect_functions(mod)
      mod.defs.each_with_object({}) do |definition, table|
        if table.key?(definition.name)
          fail_at("LUMA-T005", "function '#{definition.name}' is already defined in module '#{mod.name}'",
                  definition.span)
        end
        if @constructors.include?(definition.name)
          fail_at("LUMA-T005", "function '#{definition.name}' in module '#{mod.name}' has the name of a constructor",
                  definition.span)
        end
        table[definition.name] = definition
      end
    end

    def resolve_item(item)
      case item
      when AST::ModuleDef then item.defs.map { |definition| resolve_def(definition, item.name) }
      when AST::Def then [resolve_def(item, nil)]
      else [rewrite(item, nil, [])]
      end
    end

    def resolve_def(definition, module_name)
      body = rewrite(definition, module_name, [])
      return body unless module_name

      AST::Def.new(**body.to_h, name: "#{module_name}#{SEPARATOR}#{definition.name}")
    end

    # ASTの木を歩き、呼出しの名前を解決する。子が変わらなければ同じノードを返す。
    # shadowedは、仮引数・ブロック引数の名前(関数と同名でも、呼出し `block(x)` はこちらを指す)。
    def rewrite(node, module_name, shadowed)
      case node
      when Array then rewrite_all(node, module_name, shadowed)
      when AST::Call then rewrite_call(node, module_name, shadowed)
      when AST::Def, AST::DoBlock then rewrite_node(node, module_name, shadowed + node.params.map(&:name))
      when Struct then node.is_a?(Span) ? node : rewrite_node(node, module_name, shadowed)
      else node
      end
    end

    def rewrite_all(nodes, module_name, shadowed)
      changed = nodes.map { |child| rewrite(child, module_name, shadowed) }
      changed.zip(nodes).all? { |new, old| new.equal?(old) } ? nodes : changed
    end

    def rewrite_node(node, module_name, shadowed)
      fields = node.to_h
      changed = fields.transform_values { |value| rewrite(value, module_name, shadowed) }
      changed.all? { |key, value| value.equal?(fields[key]) } ? node : node.class.new(**changed)
    end

    def rewrite_call(call, module_name, shadowed)
      name = resolve_call_name(call, module_name, shadowed)
      args = rewrite(call.arguments, module_name, shadowed)
      block = rewrite(call.block, module_name, shadowed)
      return call if name == call.name && args.equal?(call.arguments) && block.equal?(call.block)

      AST::Call.new(**call.to_h, name: name, arguments: args, block: block)
    end

    def resolve_call_name(call, module_name, shadowed)
      return resolve_qualified(call) if call.name.include?(SEPARATOR) || call.name.include?(DOT)
      return call.name if shadowed.include?(call.name)
      return "#{module_name}#{SEPARATOR}#{call.name}" if @modules.dig(module_name, call.name)

      prelude_alias(call.name)
    end

    # 診断のSpanは修飾名そのもの(`Mod` / `Mod::f`)。Parserが `::` の前後の空白を許さないので、バイト数で切り出せる。
    def resolve_qualified(call)
      module_name, member = split_qualified(call.name)
      start = call.span.start_byte
      unless @modules.key?(module_name)
        fail_at("LUMA-T046", "undefined module '#{module_name}'", span_of(call, start, module_name.bytesize))
      end
      return "#{module_name}#{SEPARATOR}#{member}" if @modules[module_name].key?(member)

      fail_at("LUMA-T047", "module '#{module_name}' has no function '#{member}'",
              span_of(call, start, call.name.bytesize))
    end

    def span_of(call, start, length)
      Span.new(source_id: call.span.source_id, start_byte: start, end_byte: start + length)
    end

    def fail_at(code, message, span)
      raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
    end
  end
end

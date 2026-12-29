# frozen_string_literal: true

module Luma
  # ASTの観察用出力。ASTは変更せず、表示用のHashを新しく組み立てる(ADR 0007)。
  class ASTPrinter
    def initialize(source)
      @source = source
    end

    # {type, span, line, column, children} の木。Int/Bool/Strは value(ADR 0012)、
    # 名前を持つノード(Var/Call/Assign/Declare/Param/TypeRef/Def)は name を足す(ADR 0009)。
    def to_h(node)
      loc = @source.location(node.span.start_byte)
      hash = { type: type_name(node), span: node.span.to_h, line: loc.line, column: loc.column }
      hash.merge!(value_field(node))
      hash[:name] = node.name if node.respond_to?(:name)
      hash[:children] = self.class.children_of(node).map { |child| to_h(child) }
      hash
    end

    # 子ノードを、表示順(ソース上の順)で返す。
    def self.children_of(node)
      case node
      when AST::Program then node.items
      when AST::Unary, AST::Try then [node.operand]
      when AST::Binary then [node.left, node.right]
      when AST::Block then node.statements
      when AST::Defer then [node.body]
      when AST::ModuleDef then node.defs
      when AST::Call then [*node.type_args, *node.arguments, node.block].compact
      when AST::Interp then node.parts
      else struct_children(node)
      end
    end

    # 構造体の宣言・生成・参照(ADR 0013)。
    def self.struct_children(node)
      case node
      when AST::StructDef then node.fields
      when AST::StructNew then [*node.type_args, *node.inits]
      when AST::FieldDecl then [node.type]
      when AST::FieldGet then [node.object]
      else enum_children(node)
      end
    end

    # 列挙型の宣言と case/in(ADR 0018)。else の腕は pattern が無いので本体だけを子にする。
    def self.enum_children(node)
      case node
      when AST::EnumDef then node.variants
      when AST::VariantDecl then node.types
      when AST::Case then [node.subject, *node.arms]
      when AST::CaseArm then [node.pattern, node.body].compact
      when AST::Pattern then node.bindings
      else array_children(node)
      end
    end

    # 配列のリテラル・添字・メソッド呼出し(ADR 0017)。
    def self.array_children(node)
      case node
      when AST::ArrayLit then node.elements
      when AST::Index then [node.object, node.index]
      when AST::MethodCall then [node.object, *node.arguments, node.block].compact
      else structural_children(node)
      end
    end

    def self.structural_children(node)
      case node
      when AST::Assign, AST::FieldInit then [node.value]
      when AST::Declare then [node.type, node.value]
      when AST::If then [node.condition, node.then_branch, node.else_branch].compact
      when AST::While then [node.condition, node.body]
      when AST::Return then [node.value].compact
      when AST::Param then [node.type]
      when AST::TypeRef then node.args
      when AST::Def then [*node.bounds.compact, *node.params, node.return_type, node.body]
      else block_children(node)
      end
    end

    # do ブロックと関数型(ADR 0021)。
    def self.block_children(node)
      case node
      when AST::DoBlock then [*node.params, node.body]
      when AST::FuncTypeRef then [*node.params, node.return_type]
      else interface_children(node)
      end
    end

    # インターフェースと実装(ADR 0026)。
    def self.interface_children(node)
      case node
      when AST::InterfaceDef then node.signatures
      when AST::MethodSig then [*node.params, node.return_type]
      when AST::ImplDef then [node.type, *node.defs]
      else []
      end
    end

    private

    # Intは任意精度なので10進文字列、Bool(JSON真偽値)とStr(復号済み)はそのまま。
    def value_field(node)
      case node
      when AST::Int then { value: node.value.to_s }
      when AST::Bool, AST::Str then { value: node.value }
      when AST::Require then { value: node.path }
      when AST::EnumDef then { params: node.params }
      when AST::StructDef then node.params.empty? ? {} : { params: node.params } # 既存の出力を変えない(ADR 0130)
      when AST::Def then bounds_field(node)
      when AST::ImplDef then { interface: node.interface }
      else {}
      end
    end

    # 境界は、あるときだけ出す(境界のない既存の出力をバイト単位で変えない。ADR 0085)。
    def bounds_field(node)
      return {} unless node.bounded?

      pairs = node.type_params.zip(node.bounds).select(&:last)
      { bounds: pairs.to_h { |name, bound| [name, bound.name] } }
    end

    def type_name(node) = node.class.name.split("::").last
  end
end

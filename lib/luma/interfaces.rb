# frozen_string_literal: true

module Luma
  # インターフェースの実装(`impl Iface for Type`)を、通常の関数へ下げる規則(ADR 0026)。解決は静的なので、実装のメソッドは
  # `Type@Iface.method` という名前のトップレベルの関数になり、暗黙の `self` が先頭の仮引数になる。型検査・参照評価器が
  # 同じ規則を共有し、コンパイラ以降はインターフェースを知らない(関数が増えるだけ)。
  module Interfaces
    SELF = "self"

    module_function

    # `@` と `.` は識別子に使えないので、利用者の関数名と衝突しない。
    def function_name(type_name, interface, method) = "#{type_name}@#{interface}.#{method}"

    # implの各メソッドを、先頭に `self: Type` を足した新しいDefにする(入力のASTは変えない)。
    def lower(impl)
      self_param = AST::Param.new(name: SELF, type: impl.type, span: impl.type.span)
      impl.defs.map do |definition|
        AST::Def.new(**definition.to_h, name: function_name(impl.type.name, impl.interface, definition.name),
                                        params: [self_param, *definition.params])
      end
    end

    def lower_all(program) = program.items.grep(AST::ImplDef).flat_map { |impl| lower(impl) }
  end
end

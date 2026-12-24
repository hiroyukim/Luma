# frozen_string_literal: true

module Luma
  # エントリポイントの規則(設計書3.3): M4以降は `def main: Int` を実行する。
  # M7以降の `main: Unit` / `Result[...]` は未対応(ADR 0008の未決事項、ADR 0011)。
  module Entry
    DEFINITIONS = [AST::Def, AST::StructDef, AST::EnumDef, AST::ModuleDef, AST::InterfaceDef, AST::ImplDef].freeze

    module_function

    # トップレベルが定義だけのプログラムか。単一式のプログラム(M1〜M3)はfalse。
    def definitions?(program)
      program.items.all? { |item| DEFINITIONS.any? { |type| item.is_a?(type) } }
    end

    # mainの定義を返す。無い・引数がある・戻り型がIntでないなら LUMA-T012 で拒否する(ADR 0011)。
    def find_main(program)
      main = program.items.grep(AST::Def).find { |d| d.name == "main" }
      fail_with(program.span, "program has no 'def main: Int'") unless main
      fail_with(main.span, "'main' must not be generic") unless main.type_params.empty?
      fail_with(main.span, "'main' must take no parameters") unless main.params.empty?
      return main if main.return_type.name == "Int"

      fail_with(main.return_type.span, "'main' must return Int, got #{main.return_type.name}")
    end

    def fail_with(span, message)
      raise CompileError, Diagnostic.new(code: "LUMA-T012", message: message, primary_span: span)
    end
  end
end

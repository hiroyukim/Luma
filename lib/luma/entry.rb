# frozen_string_literal: true

module Luma
  # エントリポイントの規則(設計書3.3): M4以降は `def main: Int` を実行する。
  # M7以降は `def main: Unit` と `def main: Result[Unit, Error]` も許可する(設計書104行、ADR 0025)。
  # Unit/Okは値を表示せず終了0、Errは `error: メッセージ` をstderrへ出して終了1(CLI)。
  module Entry
    DEFINITIONS = [AST::Def, AST::StructDef, AST::EnumDef, AST::ModuleDef, AST::InterfaceDef, AST::ImplDef].freeze

    module_function

    # トップレベルが定義だけのプログラムか。単一式のプログラム(M1〜M3)はfalse。
    def definitions?(program)
      program.items.all? { |item| DEFINITIONS.any? { |type| item.is_a?(type) } }
    end

    # mainの戻り型の種類(:int / :unit / :result)。find_mainが検査済みの前提。
    def main_kind(definition)
      case definition.return_type.name
      when "Int" then :int
      when "Unit" then :unit
      else :result
      end
    end

    def result_unit_error?(type)
      type.name == "Result" && type.args.map(&:name) == %w[Unit Error]
    end

    # mainの定義を返す。無い・引数がある・戻り型が許可されたものでないなら LUMA-T012 で拒否する(ADR 0011・0025)。
    def find_main(program)
      main = program.items.grep(AST::Def).find { |d| d.name == "main" }
      fail_with(program.span, "program has no 'def main: Int'") unless main
      fail_with(main.span, "'main' must not be generic") unless main.type_params.empty?
      fail_with(main.span, "'main' must take no parameters") unless main.params.empty?
      main_return_type(main.return_type)
      main
    end

    def main_return_type(type)
      return if %w[Int Unit].include?(type.name) || result_unit_error?(type)

      fail_with(type.span, "'main' must return Int, Unit or Result[Unit, Error], got #{type.name}")
    end

    def fail_with(span, message)
      raise CompileError, Diagnostic.new(code: "LUMA-T012", message: message, primary_span: span)
    end
  end
end

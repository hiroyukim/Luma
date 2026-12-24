# frozen_string_literal: true

require "m4_helpers"

# 構造体(Issue #14 の構造体単位、ADR 0013)のテストで共有するソースと補助。
module StructHelpers
  include M4Helpers

  USER = <<~LUMA
    struct User
      name: String
      age: Int
    end
  LUMA

  # 構造体宣言に続けて main を書く。
  def with_user(body) = "#{USER}#{main_of(body)}"

  def error_of(text)
    Luma::TypeChecker.new.check(parse(text))
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def parse_error_of(text)
    parse(text)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  # 参照評価器とVMの両方で実行する。
  def both(text)
    ast = parse(text)
    typed = Luma::TypeChecker.new.check(ast)
    [Luma::Evaluator.new.evaluate(ast), Luma::VM.new.run(Luma::Compiler.new.compile(typed))]
  end
end

# frozen_string_literal: true

require "test_helper"

# M4のコード生成・VM・差分テストで共有する補助。
module M4Helpers
  include LumaTestHelper

  def parse(text) = Luma::Parser.new(Luma::Lexer.new(source(text)).tokens).parse

  def compile(text) = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(text)))

  def run_vm(text, trace: nil) = Luma::VM.new(trace: trace).run(compile(text))

  def opcodes(text) = compile(text).instructions.map(&:opcode)

  def main_of(body) = "def main: Int\n#{"#{body}\n".lines.map { |l| "  #{l}" }.join}end\n"

  # ADR 0008-6: 深さ上限1000。mainが深さ1なので、down(998)で1000フレーム、down(999)で超過する。
  def chain(depth)
    "def down(n: Int): Int\n  if n == 0\n    0\n  else\n    down(n - 1)\n  end\nend\n" \
      "def main: Int\n  down(#{depth})\nend\n"
  end
end

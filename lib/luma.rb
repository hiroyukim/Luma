# frozen_string_literal: true

# Luma言語本体のエントリポイント。Ruby本体と標準ライブラリのみに依存する。
module Luma
  VERSION = "0.0.0-m0"

  # コンパイラ部品は最初に使われるまで読み込まない(下の説明、ADR 0068)。
  autoload :Lexer, File.join(__dir__, "luma/lexer")
  autoload :AST, File.join(__dir__, "luma/ast")
  autoload :ASTPrinter, File.join(__dir__, "luma/ast_printer")
  autoload :JsonWriter, File.join(__dir__, "luma/json_writer")
  autoload :Parser, File.join(__dir__, "luma/parser")
  autoload :Interfaces, File.join(__dir__, "luma/interfaces")
  autoload :Resolver, File.join(__dir__, "luma/resolver")
  autoload :Loader, File.join(__dir__, "luma/loader")
  autoload :TypeChecker, File.join(__dir__, "luma/type_checker")
  autoload :Entry, File.join(__dir__, "luma/entry")
  autoload :Evaluator, File.join(__dir__, "luma/evaluator")
  autoload :Compiler, File.join(__dir__, "luma/compiler")
  autoload :HIR, File.join(__dir__, "luma/hir")
  autoload :MIR, File.join(__dir__, "luma/mir")
  autoload :Native, File.join(__dir__, "luma/native")
end

# 実行(exec・disasm)に必要な部品だけを先に読み込む。コンパイラ部品(Lexer・Parser・Resolver・型検査・Compiler と、
# それらが使うLoader・AST・HIR・MIR・参照評価器)は、最初に使われるまで読み込まない(autoload)。C1/C2の実行時に
# Ruby製コンパイラ部品を呼び出さない検査のため(docs/spec/self_hosting.md 2節、ADR 0068)。
require_relative "luma/span"
require_relative "luma/source"
require_relative "luma/diagnostic"
require_relative "luma/token"
require_relative "luma/types"
require_relative "luma/int_math"
require_relative "luma/host/resources"
require_relative "luma/host/file_system"
require_relative "luma/host/fds"
require_relative "luma/host/jit"
require_relative "luma/builtins"
require_relative "luma/struct_value"
require_relative "luma/enum_value"
require_relative "luma/cycle_value"
require_relative "luma/heap"
require_relative "luma/execution_result"
require_relative "luma/bytecode/verifier"
require_relative "luma/bytecode/serializer"
require_relative "luma/bytecode/disassembler"
require_relative "luma/vm"

require_relative "luma/cli"

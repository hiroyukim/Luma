# frozen_string_literal: true

# Luma言語本体のエントリポイント。Ruby本体と標準ライブラリのみに依存する。
module Luma
  VERSION = "0.0.0-m0"
end

require_relative "luma/span"
require_relative "luma/source"
require_relative "luma/diagnostic"
require_relative "luma/token"
require_relative "luma/types"
require_relative "luma/lexer"
require_relative "luma/ast"
require_relative "luma/parser"
require_relative "luma/interfaces"
require_relative "luma/resolver"
require_relative "luma/loader"
require_relative "luma/type_checker"
require_relative "luma/entry"
require_relative "luma/int_math"
require_relative "luma/host/resources"
require_relative "luma/builtins"
require_relative "luma/struct_value"
require_relative "luma/enum_value"
require_relative "luma/heap"
require_relative "luma/execution_result"
require_relative "luma/evaluator"
require_relative "luma/bytecode/verifier"
require_relative "luma/bytecode/serializer"
require_relative "luma/bytecode/disassembler"
require_relative "luma/compiler"
require_relative "luma/vm"
require_relative "luma/cli"

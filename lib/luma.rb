# frozen_string_literal: true

# Luma言語本体のエントリポイント。Ruby本体と標準ライブラリのみに依存する。
module Luma
  VERSION = "0.0.0-m0"
end

require_relative "luma/span"
require_relative "luma/source"
require_relative "luma/diagnostic"
require_relative "luma/token"
require_relative "luma/lexer"
require_relative "luma/ast"
require_relative "luma/parser"
require_relative "luma/cli"

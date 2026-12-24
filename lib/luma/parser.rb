# frozen_string_literal: true

require_relative "parser/cursor"
require_relative "parser/expressions"
require_relative "parser/primaries"
require_relative "parser/type_applications"
require_relative "parser/definitions"
require_relative "parser/structs"
require_relative "parser/arrays"
require_relative "parser/enums"
require_relative "parser/blocks"
require_relative "parser/modules"
require_relative "parser/interfaces"
require_relative "parser/statements"

module Luma
  # 設計書3.2・3.3・3.6節の文法に対する再帰下降Parser。入力はLexerのトークン列(EOF終端)。
  # NEWLINEの継続判定は文脈で行う: 括弧内と二項演算子・代入・`,` 直後の改行は読み飛ばす。
  # if/while/def の本体の中では括弧の継続規則を解除し、改行を文区切りとして扱う。
  class Parser
    include Expressions
    include Primaries
    include TypeApplications
    include Definitions
    include Structs
    include Arrays
    include Enums
    include Blocks
    include Modules
    include Interfaces
    include Statements

    TOP_LEVEL = %i[def struct enum module require interface impl].freeze

    def initialize(tokens)
      @tokens = tokens
      @pos = 0
      @paren_depth = 0
    end

    # 先頭が def ならトップレベルは def の列(ADR 0009)。そうでなければ M1〜M3 と同じ単一の式。
    def parse
      skip_separators
      items = TOP_LEVEL.include?(peek.type) ? parse_definitions : parse_single_expression
      AST::Program.new(items: items, span: join(items.first.span, items.last.span))
    end

    private

    def parse_single_expression
      expr = parse_expression
      skip_separators
      token = peek
      error("LUMA-P003", "unexpected #{describe(token)} after expression", token) unless token.type == :eof
      [expr]
    end

    # トップレベルは def・struct・enum を任意の順に並べられる(ADR 0013・0018)。
    def parse_definitions
      items = []
      while TOP_LEVEL.include?(peek.type)
        items << parse_definition
        require_separator_or_eof("after 'end'")
        skip_separators
      end
      token = peek
      return items if token.type == :eof

      error("LUMA-P006", "only 'def', 'struct', 'enum', 'module', 'interface', 'impl' or 'require' is allowed " \
                         "at top level " \
                         "after a definition, " \
                         "found #{describe(token)}", token)
    end

    def parse_definition
      case peek.type
      when :def then parse_def
      when :struct then parse_struct
      when :module then parse_module
      when :require then parse_require
      when :interface then parse_interface
      when :impl then parse_impl
      else parse_enum
      end
    end
  end
end

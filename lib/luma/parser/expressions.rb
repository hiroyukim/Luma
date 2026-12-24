# frozen_string_literal: true

module Luma
  class Parser
    # 式。優先順位は || < && < 等値 < 順序比較 < 加減 < 乗除 < 単項 < primary(ADR 0005)。
    module Expressions
      include Cursor

      OR = { or_or: AST::Or }.freeze
      AND = { and_and: AST::And }.freeze
      EQUALITY = { eq: AST::Eq, ne: AST::Ne }.freeze
      RELATIONAL = { lt: AST::Lt, le: AST::Le, gt: AST::Gt, ge: AST::Ge }.freeze
      ADDITIVE = { plus: AST::Add, minus: AST::Sub }.freeze
      MULTIPLICATIVE = { star: AST::Mul, slash: AST::Div, percent: AST::Rem }.freeze
      UNARY = { plus: AST::Pos, minus: AST::Neg }.freeze

      private

      def parse_expression = parse_binary(OR) { parse_and }

      def parse_and = parse_binary(AND) { parse_equality }

      def parse_equality = parse_non_associative(EQUALITY) { parse_relational }

      def parse_relational = parse_non_associative(RELATIONAL) { parse_additive }

      def parse_additive = parse_binary(ADDITIVE) { parse_term }

      def parse_term = parse_binary(MULTIPLICATIVE) { parse_unary }

      # 左結合: 左辺を畳み込みながら同じ優先順位の演算子を消費する。
      def parse_binary(operators)
        left = yield
        while (klass = operators[peek.type])
          advance
          skip_newlines # 二項演算子の直後の改行は継続
          right = yield
          left = klass.new(left: left, right: right, span: join(left.span, right.span))
        end
        left
      end

      # 比較は非結合(ADR 0005)。同じ水準の演算子が続いたら構文エラーにする。
      def parse_non_associative(operators)
        left = yield
        klass = operators[peek.type]
        return left unless klass

        advance
        skip_newlines
        right = yield
        node = klass.new(left: left, right: right, span: join(left.span, right.span))
        chained = peek
        return node unless operators.key?(chained.type)

        error("LUMA-P007", "comparison operators do not chain; add parentheses", chained)
      end

      # 後置のフィールド参照 `expr.name`、メソッド呼出し `expr.name(args)`、添字 `expr[index]`。
      # 左結合で、単項より強く結びつく(ADR 0013・0016・0017)。
      def parse_postfix
        node = parse_primary
        loop do
          case peek.type
          when :dot then node = parse_member(node)
          when :lbracket then node = parse_index(node)
          else return node
          end
        end
      end

      # `.name` の直後(同じ行)に `(` があればメソッド呼出し、`do` があれば引数なしのブロック付き呼出し
      # (`items.each do |x| ... end`)、どちらも無ければフィールド参照。
      def parse_member(object)
        advance
        name = expect(:identifier, "field name after '.'")
        return parse_method_call(object, name) if @tokens[@pos].type == :lparen

        block = parse_trailing_block
        return AST::FieldGet.new(object: object, name: name.lexeme, span: join(object.span, name.span)) unless block

        AST::MethodCall.new(object: object, name: name.lexeme, arguments: [], block: block,
                            span: join(object.span, block.span))
      end

      def parse_method_call(object, name)
        advance
        @paren_depth += 1
        args = []
        unless peek.type == :rparen
          args << parse_expression
          args << parse_expression while accept?(:comma)
        end
        close = close_paren("method call")
        block = parse_trailing_block
        AST::MethodCall.new(object: object, name: name.lexeme, arguments: args, block: block,
                            span: join(object.span, (block || close).span))
      end

      # ParserはIndexとして読み、添字か型適用かは型検査が名前解決で決める(ADR 0016)。
      def parse_index(object)
        advance
        @paren_depth += 1
        index = parse_expression
        close = close_bracket("index")
        AST::Index.new(object: object, index: index, span: join(object.span, close.span))
      end

      def parse_unary
        token = peek
        klass = UNARY[token.type]
        return parse_postfix unless klass

        advance
        operand = parse_unary
        klass.new(operand: operand, span: join(token.span, operand.span))
      end
    end
  end
end

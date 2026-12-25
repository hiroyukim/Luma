# frozen_string_literal: true

require_relative "int_math"
require_relative "execution_result"
require_relative "entry"
require_relative "evaluator/statements"
require_relative "evaluator/arrays"
require_relative "evaluator/maps"
require_relative "evaluator/enums"
require_relative "evaluator/defers"
require_relative "evaluator/blocks"

module Luma
  # 参照評価器。ASTを直接歩く。VMの結果を比較するための基準なので、最適化や共有状態を持たない。
  # 評価順は左から右(左オペランドを先に評価し、左でtrapすれば右は評価しない。引数も左から)。
  # 型検査済みのASTを前提にする(型は見ない)。関数呼出しはローカル環境を新しく作り、深さ上限はVMと同じ。
  class Evaluator
    include Statements
    include Arrays
    include Maps
    include Enums
    include Defers
    include Blocks

    OPERATORS = {
      AST::Add => :+, AST::Sub => :-, AST::Mul => :*,
      AST::Eq => :==, AST::Ne => :!=, AST::Lt => :<, AST::Le => :<=, AST::Gt => :>, AST::Ge => :>=
    }.freeze

    # 環境に束縛が無かったことを示す印(束縛を腕の終わりに戻すため)。
    MISSING = Object.new.freeze

    # 明示的 `return` を呼出し境界まで運ぶ内部用の中断。利用者のエラーではない。
    class ReturnSignal < StandardError
      attr_reader :value

      def initialize(value)
        @value = value
        super("return")
      end
    end

    # 閉包(ADR 0021)。blockはDoBlockのAST、envはそれを作ったときの環境。
    BlockClosure = Struct.new(:block, :env)

    # resourcesはHost経由の資源の窓口(ADR 0020)。テストは偽I/Oを注入する。
    # console・text_filesは標準出力とテキスト読込みの窓口(ADR 0025)。
    # fdはfd操作・引数の窓口(Host::Fds、ADR 0066)。
    def initialize(resources: Host::Resources.new, console: Host::Console.new,
                   text_files: Host::TextFiles.new(Host::FileSystem.new), fds: Host::Fds.new)
      @resources = resources
      @console = console
      @text_files = text_files
      @fds = fds
    end

    def evaluate(program)
      program = Resolver.new.resolve(program) # 型検査と同じ名前解決(ADR 0023)
      declare(program)
      @depth = 0
      @env = {}
      @defers = []
      value = if Entry.definitions?(program)
                call_function(Entry.find_main(program), [], nil)
              else
                eval_node(program.expression)
              end
      ExecutionResult.new(value: value)
    rescue Trap => e
      ExecutionResult.new(trap: e.diagnostic)
    end

    private

    # 関数・構造体・コンストラクタ・実装のメソッドの表を作る。
    def declare(program)
      @functions = (program.items.grep(AST::Def) + Interfaces.lower_all(program)).to_h { |d| [d.name, d] }
      @methods = method_table(program)
      @struct_fields = program.items.grep(AST::StructDef).to_h { |s| [s.name, s.fields.map(&:name)] }
      @variants = variant_table(program)
    end

    def eval_node(node)
      case node
      when AST::Int, AST::Bool, AST::Str then node.value
      when AST::Interp then Builtins.concat(node.parts.map { |part| Builtins.display(eval_node(part)) }) # 左から右
      when AST::Unit then UNIT
      when AST::Var then eval_var(node)
      when AST::Unary then eval_unary(node)
      when AST::Binary then eval_binary(node)
      else eval_statement(node)
      end
    end

    def eval_unary(node)
      value = eval_node(node.operand)
      node.is_a?(AST::Neg) ? -value : value
    end

    def eval_binary(node)
      return eval_node(node.left) && eval_node(node.right) if node.is_a?(AST::And) # 短絡
      return eval_node(node.left) || eval_node(node.right) if node.is_a?(AST::Or)

      left = eval_node(node.left)
      right = eval_node(node.right)
      case node
      when AST::Div then divide(node, right, "/") { IntMath.div(left, right) }
      when AST::Rem then divide(node, right, "%") { IntMath.rem(left, right) }
      else left.public_send(OPERATORS.fetch(node.class), right) # 固定表の演算子名だけを使う
      end
    end

    def divide(node, right, operator)
      raise Trap.division_by_zero(node.span, operator) if right.zero?

      yield
    end
  end
end

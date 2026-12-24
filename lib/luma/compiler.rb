# frozen_string_literal: true

require_relative "bytecode/program"
require_relative "entry"
require_relative "compiler/statements"
require_relative "compiler/text"
require_relative "compiler/structs"
require_relative "compiler/arrays"
require_relative "compiler/enums"
require_relative "compiler/operators"

module Luma
  # 型付きAST(TypedNode)から直接バイトコードを出す初期コンパイラ(設計書4節)。後置順に出すので左→右の評価順が
  # 保たれる。ASTを渡した場合は先に型検査する(M2の呼出しとの互換)。
  # すべての式は値を1個積む。文として捨てる位置ではPOPする(Assign/Declare/Whileは値のUnitを積まずに済ます)。
  class Compiler
    include Statements
    include Text
    include Structs
    include Arrays
    include Enums
    include Operators

    ARITHMETIC = {
      AST::Add => :ADD, AST::Sub => :SUB, AST::Mul => :MUL, AST::Div => :DIV, AST::Rem => :REM,
      AST::Eq => :EQ, AST::Ne => :NE, AST::Lt => :LT, AST::Le => :LE, AST::Gt => :GT, AST::Ge => :GE
    }.freeze

    def compile(input)
      typed = input.is_a?(TypedNode) ? input : TypeChecker.new.check(input)
      @instructions = []
      @constants = []
      @spans = []
      @functions = []
      @array_types = []
      @struct_types = typed.node.items.grep(AST::StructDef).map { |d| struct_type(d) }
      @enum_types = enum_types(typed.enums || [])
      @variants = variant_table(@enum_types)
      if Entry.definitions?(typed.node)
        compile_definitions(typed)
      else
        compile_expression(typed)
      end
    end

    private

    def program(top_locals)
      Bytecode::Program.new(instructions: @instructions, constants: @constants, spans: @spans,
                            functions: @functions, top_locals: top_locals, structs: @struct_types,
                            array_types: @array_types, enums: @enum_types)
    end

    def compile_expression(typed)
      start_function(nil)
      emit_node(typed.children.first)
      emit(:HALT, nil, typed.span)
      program(@slot_count)
    end

    # 入口は `CALL main; HALT`。続けて各関数の本体を、定義順に1本の命令列へ並べる。
    def compile_definitions(typed)
      main = Entry.find_main(typed.node)
      @indices = typed.children.each_with_index.to_h { |d, i| [d.node.name, i] }
      emit(:CALL, [@indices.fetch("main"), 0], main.span)
      emit(:HALT, nil, typed.span)
      typed.children.each { |definition| compile_function(definition) }
      program(0)
    end

    def compile_function(definition)
      node = definition.node
      entry = @instructions.length
      start_function(node.params.map(&:name))
      @return_type = TypeChecker.type_symbol(node.return_type)
      emit_node(definition.children.first)
      emit(:RETURN, nil, node.body.span)
      @functions << Bytecode::Function.new(
        name: node.name, params: node.params.map { |p| TypeChecker.type_symbol(p.type) },
        return_type: TypeChecker.type_symbol(node.return_type), locals: @slot_count, entry: entry
      )
    end

    def start_function(param_names)
      @slots = {}
      @slot_count = 0
      param_names&.each { |name| slot_for(name) }
    end

    def slot_for(name) = @slots[name] ||= new_slot

    # 名前に結びつかない隠しslotや、同名の外側のローカルを隠す束縛のslotも、ここで割り当てる。
    def new_slot
      @slot_count += 1
      @slot_count - 1
    end

    def emit_node(typed)
      node = typed.node
      case node
      when AST::Int, AST::Bool, AST::Str then emit_constant(node)
      when AST::Interp then emit_interpolation(typed)
      when AST::Unit then emit_unit(node.span)
      when AST::Var then emit_var(typed)
      when AST::Pos then emit_node(typed.children.first) # 値を変えないので命令は出さない
      when AST::Neg then emit_node(typed.children.first).then { emit(:NEG, nil, node.span) }
      when AST::And, AST::Or then emit_logical(typed)
      when AST::Binary then emit_binary(typed)
      else emit_statement(typed)
      end
    end

    def emit_unit(span) = emit(:CONST, add_constant(UNIT), span)

    def emit_bool(value, span) = emit(:CONST, add_constant(value), span)

    # 同じ値の定数は共有する(trueとfalseは別。Integerの 1 と true も別物として扱う)。
    def add_constant(value)
      found = @constants.index { |c| c.instance_of?(value.class) && c == value }
      return found if found

      @constants << value
      @constants.length - 1
    end

    # 命令を足してその番号を返す。分岐先が未定の命令は patch で後から埋める。
    def emit(opcode, operand, span)
      @instructions << Bytecode::Instruction.new(opcode: opcode, operand: operand)
      @spans << span
      @instructions.length - 1
    end

    def patch(index)
      old = @instructions[index]
      @instructions[index] = Bytecode::Instruction.new(opcode: old.opcode, operand: @instructions.length)
    end
  end
end

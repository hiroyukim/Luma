# frozen_string_literal: true

require "block_helpers"
require "verifier_helpers"

# ブロックのバイトコード(ADR 0021)を手で組み立てるテストの共有部品。
module BlockVerifierHelpers
  include BlockHelpers
  include VerifierM4Helpers

  FN = :"Fn[Int,Int]"
  G_CODE = [[:CONST, 0], [:CALL_BLOCK, [0, 1]], [:RETURN]].freeze # g(block: Fn[Int,Int]): Int = block(1)

  # 行は [opcode, operand, label]。operandの中のSymbolは、その名前のラベルの命令番号に置き換える。
  # 関数0(f)は命令2から、g はその直後。constants: 0 => 1, 1 => true, 2 => "n"
  # 指定できるもの: g(gの命令)、block_types、f_locals、g_params、g_locals、array_types。
  def build(list, **options)
    opts = { g: G_CODE, block_types: [FN], f_locals: 2, g_params: [FN], g_locals: 1, array_types: [] }.merge(options)
    code = assemble(list)
    functions = [fn(2, locals: opts[:f_locals]),
                 fn(code.length, params: opts[:g_params], locals: opts[:g_locals], name: "g")]
    code += opts[:g].map { |opcode, operand| ins(opcode, operand) }
    spans = Array.new(code.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    B::Program.new(instructions: code, constants: [1, true, "n"], spans: spans, functions: functions,
                   block_types: opts[:block_types], array_types: opts[:array_types])
  end

  # 入口(`CALL f; HALT`)の後ろに、ラベルを解決した関数fの命令を並べる。
  def assemble(list)
    labels = {}
    list.each_with_index { |row, i| labels[row[2]] = i + 2 if row[2] }
    [ins(:CALL, [0, 0]), ins(:HALT)] + list.map { |opcode, operand, _| ins(opcode, resolve(operand, labels)) }
  end

  def resolve(operand, labels)
    case operand
    when Symbol then labels.fetch(operand)
    when Array then operand.map { |part| resolve(part, labels) }
    else operand
    end
  end

  def code(list, **) = code_of(build(list, **))

  # f(): Int = g { |v| v + 1 }
  def good(body_tail = [[:ADD]])
    [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0], [:CONST, 0], *body_tail,
     [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]]
  end
end

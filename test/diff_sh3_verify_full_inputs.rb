# frozen_string_literal: true

require "json"
require "diff_sh3_verify_inputs"

# Issue #81(SH3: Verifier の Luma 移植)の「完全な検証」の差分テストで使う入力(ADR 0108)。第1段(Int・Bool・Unit の命令21個、
# DiffSh3VerifyInputs)に続き、C0 の Verifier が持つ残りの命令45個(文字列・構造体・列挙型・配列・Map・Bytes・fd・Host・defer・ブロック)と、
# 空でない構造体表・配列型表・Map型表・列挙型表・ブロック型表、文字列の定数、String/Bytes/Array/Map/Fn の型を、手書きの .lbc で覆う。
# 入力の形は C0 の Verifier のテスト(test/unit/*verifier*_test.rb、test/block_verifier_helpers.rb)に倣う。
# 根拠: docs/spec/self_hosting.md 7節 SH3・8節、ADR 0004・0011・0013・0017・0018・0020・0021・0054・0057・0059・0061・0062・0066・0073。
# 期待する code(第2要素)は、C0 の出力をなぞらないよう手で固定している(nil は検証に合格)。C0 の出力との一致は差分テストが見る。
module DiffSh3VerifyFullInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、手書きバイトコードの表(データ)
  V = DiffSh3VerifyInputs
  B = Luma::Bytecode
  ST = B::StructType
  ET = B::EnumType
  UNIT = Luma::UNIT

  Case = V::Case

  # 定数表: 0 => "s"(String)、1 => 1(Int)、2 => true(Bool)、3 => UNIT。
  CONSTS = ["s", 1, true, UNIT].freeze
  S = [:CONST, 0].freeze
  N = [:CONST, 1].freeze
  T = [:CONST, 2].freeze
  U = [:CONST, 3].freeze

  USER = ST.new(name: "User", fields: [["name", :String], ["age", :Int]])
  PT = ST.new(name: "Pt", fields: [["x", :Int], ["y", :Int]])
  SHAPE = ET.new(name: "Shape", variants: [["Circle", [:Int]], ["Rect", %i[Int Int]], ["Empty", []]])

  def self.option(type) = ET.new(name: "Option[#{type}]", variants: [["Some", [type]], ["None", []]])

  # 表の添字: 構造体 0 User・1 Pt。列挙型 0 Shape・1 Option[Int]・2 Option[String]・3 Option[Bool]・4 Option[Array[Int]]。
  # 配列型 0 Array[Int]・1 Array[String]・2 Array[Array[Int]]・3 Array[User]・4 Array[Bool]。
  # Map型 0 Map[String,Int]・1 Map[Int,Bool]・
  # 2 Map[String,Array[Int]]。ブロック型 0 Fn[Int,Int]・1 Fn[Unit]・2 Fn[String,Int,Bool]。
  TABLES = {
    structs: [USER, PT],
    enums: [SHAPE, option(:Int), option(:String), option(:Bool), option(:"Array[Int]")],
    array_types: [:"Array[Int]", :"Array[String]", :"Array[Array[Int]]", :"Array[User]", :"Array[Bool]"],
    map_types: [:"Map[String,Int]", :"Map[Int,Bool]", :"Map[String,Array[Int]]"],
    block_types: %i[Fn[Int,Int] Fn[Unit] Fn[String,Int,Bool]]
  }.freeze

  # 型ごとに、その型の値を1つ積む命令列。
  PUSH = {
    Int: [N], Bool: [T], Unit: [U], String: [S], Bytes: [S, [:STR_TO_BYTES]],
    "Array[Int]": [[:NEW_ARRAY, [0, 0]]], "Array[String]": [[:NEW_ARRAY, [1, 0]]],
    "Map[String,Int]": [[:NEW_MAP, 0]], "Map[Int,Bool]": [[:NEW_MAP, 1]],
    User: [S, N, [:NEW_STRUCT, 0]], Shape: [[:NEW_VARIANT, [0, 2]]]
  }.freeze

  module_function

  def ins(opcode, operand = nil) = V.ins(opcode, operand)

  # 行は [opcode, operand, label]。operand の中の Symbol は、その名前のラベルの命令番号に置き換える。
  def resolve(operand, labels)
    case operand
    when Symbol then labels.fetch(operand)
    when Array then operand.map { |part| resolve(part, labels) }
    else operand
    end
  end

  def assemble(rows, base)
    labels = {}
    rows.each_with_index { |row, i| labels[row[2]] = base + i if row[2] }
    rows.map { |op, operand, _| ins(op, resolve(operand, labels)) }
  end

  # 関数 f(命令 2 から。入口は `CALL 0,0; HALT`)の本体。extra は後ろに並べる関数 [name, params, ret, locals, rows]。
  # 本体の末尾に RETURN を足す(bare: true なら足さない)。
  def program(rows, ret: :Int, params: [], locals: 3, bare: false, extra: [], top: nil, top_locals: 0, tables: {}, # rubocop:disable Metrics/ParameterLists, Metrics/AbcSize
              constants: CONSTS)
    top_code = top || [ins(:CALL, [0, 0]), ins(:HALT)]
    rows += [[:RETURN]] unless bare
    code = top_code + assemble(rows, top_code.length)
    functions = [V.fn(top_code.length, params: params, ret: ret, locals: locals)]
    extra.each do |name, eparams, eret, elocals, erows|
      functions << V.fn(code.length, params: eparams, ret: eret, locals: elocals, name: name)
      code += assemble(erows, code.length)
    end
    spans = Array.new(code.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    t = TABLES.merge(tables)
    B::Program.new(instructions: code, constants: constants, spans: spans, functions: functions, top_locals: top_locals,
                   structs: t[:structs], array_types: t[:array_types], enums: t[:enums], block_types: t[:block_types],
                   map_types: t[:map_types])
  end

  # 入口だけ(関数表なし)の式モード。
  def expression(rows, constants: CONSTS, tables: {})
    code = assemble(rows, 0)
    t = TABLES.merge(tables)
    spans = Array.new(code.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    B::Program.new(instructions: code, constants: constants, spans: spans, structs: t[:structs],
                   array_types: t[:array_types], enums: t[:enums], block_types: t[:block_types],
                   map_types: t[:map_types])
  end

  def dump(prog) = V.dump(prog)

  # 集めた事例。name => [.lbc の本文, 期待する code(nil は合格)]。
  class Table
    attr_reader :cases

    def initialize = @cases = {}

    def add(name, prog, code)
      raise "重複した名前: #{name}" if @cases.key?(name)

      @cases[name] = [DiffSh3VerifyFullInputs.dump(prog), code]
    end

    def ok(name, rows, **) = add(name, DiffSh3VerifyFullInputs.program(rows, **), nil)

    def bad(name, code, rows, **) = add(name, DiffSh3VerifyFullInputs.program(rows, **), code)
  end

  def push(*types) = types.flat_map { |type| PUSH.fetch(type) }

  # 取り出す・積む型が固定の命令(オペランドなし)。opcode => [引数の型(積む順), 結果の型]。
  SIMPLE = {
    STR_BYTESIZE: [%i[String], :Int], STR_SCALARS: [%i[String], :Int], STR_TO_BYTES: [%i[String], :Bytes],
    BYTES_SIZE: [%i[Bytes], :Int], RES_OPEN: [%i[String], :Int], RES_CLOSE: [%i[Int], :Unit],
    BYTES_TO_ARRAY: [%i[Bytes], :"Array[Int]"], BYTES_GET: [%i[Bytes Int], :Int],
    BYTES_SLICE: [%i[Bytes Int Int], :Bytes], BYTES_CONCAT: [%i[Bytes Bytes], :Bytes],
    BYTES_FROM_ARRAY: [[:"Array[Int]"], :Bytes], FD_OPEN: [%i[String Int], :Int], FD_READ: [%i[Int Int], :Int],
    FD_WRITE: [%i[Int Bytes], :Int], FD_CLOSE: [%i[Int], :Int], HOST_ARGS: [[], :"Array[String]"],
    HOST_TAKE_ERROR: [[], :String], HOST_TAKE_BYTES: [[], :Bytes], HOST_EXIT: [%i[Int], :Unit],
    TERM_RAW: [%i[Int Int], :Int], TERM_SIZE: [%i[Int], :Int], POLL: [%i[Int Int], :Int], # ADR 0107・0113・0114
    ARRAY_LEN: [[:"Array[Int]"], :Int], MAP_LEN: [[:"Map[String,Int]"], :Int],
    MAP_KEYS: [[:"Map[String,Int]"], :"Array[String]"]
  }.freeze

  def wrong_type(type) = type == :Unit ? :Bool : :Unit

  # 命令ごとに、合格・スタック不足・各引数の型違い・(引数が2個以上なら)1個足りない を作る。
  def simple_ops(table)
    SIMPLE.each do |opcode, (params, result)|
      name = opcode.to_s.downcase
      table.ok("ok_#{name}", [*push(*params), [opcode]], ret: result)
      next if params.empty?

      table.bad("v003_#{name}_empty_stack", "LUMA-V003", [[opcode]], ret: result)
      if params.size > 1
        table.bad("v003_#{name}_one_short", "LUMA-V003", [*push(*params.drop(1)), [opcode]],
                  ret: result)
      end
      params.each_index do |i|
        types = params.dup
        types[i] = wrong_type(params[i])
        table.bad("v012_#{name}_arg#{i}_has_wrong_type", "LUMA-V012", [*push(*types), [opcode]], ret: result)
      end
    end
  end

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Layout/LineLength -- 以下は、手書きバイトコードの並び(データ)

  # 空でない表・関数表の型(Structure の表の検査。命令の検査より先)。
  def tables
    tab = Table.new
    body = [N]
    tab.ok("ok_all_tables_and_cross_references", body, tables: {
             structs: [USER, PT, ST.new(name: "Holder", fields: [["u", :User], ["a", :"Array[Int]"], ["m", :"Map[String,Int]"], ["s", :Shape],
                                                                 ["o", :"Option[Int]"]])],
             enums: TABLES[:enums] + [ET.new(name: "L", variants: [["Nil", []], ["Cons", %i[Int L]]]), ET.new(name: "Box", variants: [["B", [:Holder]]])]
           })
    tab.bad("v013_duplicate_struct_names", "LUMA-V013", body, tables: { structs: [USER, USER] })
    tab.bad("v013_reserved_struct_name_int", "LUMA-V013", body, tables: { structs: [ST.new(name: "Int", fields: [])] })
    tab.bad("v013_reserved_struct_name_array", "LUMA-V013", body, tables: { structs: [ST.new(name: "Array", fields: [])] })
    tab.bad("v013_reserved_struct_name_fn", "LUMA-V013", body, tables: { structs: [ST.new(name: "Fn", fields: [])] })
    tab.bad("v013_empty_struct_name", "LUMA-V013", body, tables: { structs: [ST.new(name: "", fields: [])] })
    tab.bad("v013_duplicate_field_names", "LUMA-V013", body, tables: { structs: [ST.new(name: "A", fields: [["x", :Int], ["x", :Bool]])] })
    tab.bad("v013_unknown_field_type", "LUMA-V013", body, tables: { structs: [ST.new(name: "A", fields: [["x", :Nope]])] })
    tab.bad("v013_unknown_bracketed_field_type", "LUMA-V013", body, tables: { structs: [ST.new(name: "A", fields: [["x", :"Array[Nope]"]])] })
    tab.bad("v013_function_type_field", "LUMA-V013", body, tables: { structs: [ST.new(name: "A", fields: [["x", :"Fn[Int]"]])] })
    tab.bad("v013_map_with_bytes_key_field", "LUMA-V013", body, tables: { structs: [ST.new(name: "A", fields: [["x", :"Map[Bytes,Int]"]])] })
    tab.bad("v013_second_struct_is_the_bad_one", "LUMA-V013", body, tables: { structs: [USER, ST.new(name: "A", fields: [["q\"x", :Zzz]])] })
    tab.bad("v015_duplicate_enum_names", "LUMA-V015", body, tables: { enums: [SHAPE, SHAPE] })
    tab.bad("v015_enum_named_like_a_struct", "LUMA-V015", body, tables: { enums: [ET.new(name: "User", variants: [])] })
    tab.bad("v015_reserved_enum_name", "LUMA-V015", body, tables: { enums: [ET.new(name: "Bool", variants: [])] })
    tab.bad("v015_empty_enum_name", "LUMA-V015", body, tables: { enums: [ET.new(name: "", variants: [])] })
    tab.bad("v015_duplicate_constructor_names", "LUMA-V015", body, tables: { enums: [ET.new(name: "E", variants: [["A", []], ["A", [:Int]]])] })
    tab.bad("v015_unknown_payload_type", "LUMA-V015", body, tables: { enums: [ET.new(name: "E", variants: [["A", []], ["B", %i[Int Nope]]])] })
    tab.bad("v015_unknown_bracketed_payload_type", "LUMA-V015", body, tables: { enums: [ET.new(name: "E", variants: [["B", [:"Map[Bool,Nope]"]]])] })
    # 検査の順序: 列挙型の名前 → 構造体表 → 列挙型の変種 → 配列型表 → Map型表 → ブロック型表 → 関数表。
    tab.bad("order_enum_names_before_struct_table", "LUMA-V015", body,
            tables: { structs: [ST.new(name: "Int", fields: [])], enums: [SHAPE, SHAPE] })
    tab.bad("order_struct_table_before_enum_variants", "LUMA-V013", body,
            tables: { structs: [ST.new(name: "A", fields: [["x", :Nope]])], enums: [ET.new(name: "E", variants: [["A", [:Nope]]])] })
    tab.bad("order_enum_variants_before_array_table", "LUMA-V015", body,
            tables: { enums: [ET.new(name: "E", variants: [["A", [:Nope]]])], array_types: [:Int] })
    tab.bad("order_array_table_before_map_table", "LUMA-V014", body, tables: { array_types: [:Int], map_types: [:Int] })
    tab.bad("order_map_table_before_block_table", "LUMA-V014", body, tables: { map_types: [:Int], block_types: [:Int] })
    tab.bad("order_block_table_before_function_table", "LUMA-V017", body, tables: { block_types: [:Int] }, ret: :Nope)
    tab.bad("order_tables_before_instructions", "LUMA-V013", [[:BOGUS]], tables: { structs: [USER, USER] })
    tab.bad("v014_array_entry_not_an_array", "LUMA-V014", body, tables: { array_types: [:Int] })
    tab.bad("v014_array_of_unknown", "LUMA-V014", body, tables: { array_types: [:"Array[Nope]"] })
    tab.bad("v014_array_of_map_with_float_value", "LUMA-V014", body, tables: { array_types: [:"Array[Map[Int,Float]]"] })
    tab.bad("v014_map_entry_not_a_map", "LUMA-V014", body, tables: { map_types: [:Int] })
    tab.bad("v014_map_with_bytes_key", "LUMA-V014", body, tables: { map_types: [:"Map[Bytes,Int]"] })
    tab.bad("v014_map_with_one_argument", "LUMA-V014", body, tables: { map_types: [:"Map[Int]"] })
    tab.bad("v014_map_of_unknown_value", "LUMA-V014", body, tables: { map_types: [:"Map[String,Nope]"] })
    tab.ok("ok_nested_array_and_map_types", body, tables: { array_types: [:"Array[Map[String,Array[Int]]]", :"Array[Array[User]]"], map_types: [:"Map[Bool,Array[Array[Int]]]", :"Map[Int,User]", :"Map[String,Shape]"] })
    tab.bad("v017_block_entry_not_a_function_type", "LUMA-V017", body, tables: { block_types: [:Int] })
    tab.bad("v017_block_with_unknown_param", "LUMA-V017", body, tables: { block_types: [:"Fn[Nope]"] })
    tab.bad("v017_block_with_function_param", "LUMA-V017", body, tables: { block_types: [:"Fn[Fn[Int],Int]"] })
    # 関数表の型(V011)。
    sig = ->(params, ret) { [["g", params, ret, params.length, [*(PUSH[ret] || [N]), [:RETURN]]]] }
    [%i[String Bytes], %i[Array[Int]], %i[Map[String,Int] User], [:Shape, :"Array[Map[Int,Bool]]"], %i[Option[Int]], [:"Fn[Int,Int]"],
     %i[Int Fn[Unit]], [:"Fn[String,Int,Bool]"]].each_with_index do |params, i|
      tab.ok("ok_signature_params_#{i}", [N], extra: sig.call(params, :Int))
    end
    %i[String Bytes User Array[Int] Map[String,Int]].each { |ret| tab.ok("ok_signature_return_#{ret.to_s.gsub(/\W/, '_')}", [N], extra: sig.call([], ret)) }
    tab.bad("v011_unknown_struct_param", "LUMA-V011", [N], extra: sig.call([:Zed], :Int))
    tab.bad("v011_struct_param_not_declared", "LUMA-V011", [N], extra: sig.call([:User], :Int), tables: { structs: [], array_types: [] })
    tab.bad("v011_unknown_array_element_param", "LUMA-V011", [N], extra: sig.call([:"Array[Nope]"], :Int))
    tab.bad("v011_map_with_bytes_key_param", "LUMA-V011", [N], extra: sig.call([:"Map[Bytes,Int]"], :Int))
    tab.bad("v011_function_type_in_first_param", "LUMA-V011", [N], extra: sig.call(%i[Fn[Int] Int], :Int))
    tab.bad("v011_function_type_return", "LUMA-V011", [N], extra: sig.call([], :"Fn[Int]"))
    tab.bad("v011_function_type_with_unknown_param", "LUMA-V011", [N], extra: sig.call([:"Fn[Nope,Int]"], :Int))
    tab.bad("v011_function_type_inside_array", "LUMA-V011", [N], extra: sig.call([:"Array[Fn[Int]]"], :Int))
    tab.bad("v011_second_function_is_the_bad_one", "LUMA-V011", [N], extra: sig.call([], :Int) + [["h", [:Zed], :Int, 1, [N, [:RETURN]]]])
    tab.cases
  end

  # オペランドの形と範囲(V002・V007)。命令を前から見て、最初の違反。
  def operands
    tab = Table.new
    {
      "concat_zero" => [[:CONCAT, 0]], "concat_negative" => [[:CONCAT, -1]], "concat_without_operand" => [[:CONCAT]],
      "concat_pair" => [[:CONCAT, [1, 2]]], "to_s_with_operand" => [S, [:TO_S, 0]],
      "new_struct_out_of_table" => [[:NEW_STRUCT, 9]], "new_struct_negative" => [[:NEW_STRUCT, -1]],
      "new_struct_without_operand" => [[:NEW_STRUCT]], "new_struct_pair" => [[:NEW_STRUCT, [0, 0]]],
      "get_field_integer" => [[:GET_FIELD, 0]], "get_field_field_out_of_range" => [[:GET_FIELD, [0, 2]]],
      "get_field_struct_out_of_range" => [[:GET_FIELD, [3, 0]]], "get_field_negative_struct" => [[:GET_FIELD, [-1, 0]]],
      "get_field_negative_field" => [[:GET_FIELD, [0, -1]]], "get_field_without_operand" => [[:GET_FIELD]],
      "get_field_triple" => [[:GET_FIELD, [0, 0, 0]]],
      "new_array_table_out_of_range" => [[:NEW_ARRAY, [9, 0]]], "new_array_negative_count" => [[:NEW_ARRAY, [0, -1]]],
      "new_array_integer" => [[:NEW_ARRAY, 1]], "new_array_without_operand" => [[:NEW_ARRAY]],
      "new_array_triple" => [[:NEW_ARRAY, [0, 0, 0]]], "new_array_negative_table" => [[:NEW_ARRAY, [-1, 0]]],
      "new_variant_enum_out_of_range" => [[:NEW_VARIANT, [9, 0]]], "new_variant_variant_out_of_range" => [[:NEW_VARIANT, [0, 7]]],
      "new_variant_negative_enum" => [[:NEW_VARIANT, [-1, 0]]], "new_variant_negative_variant" => [[:NEW_VARIANT, [0, -1]]],
      "new_variant_integer" => [[:NEW_VARIANT, 3]], "new_variant_without_operand" => [[:NEW_VARIANT]],
      "new_variant_triple" => [[:NEW_VARIANT, [0, 0, 0]]],
      "is_variant_enum_out_of_range" => [[:IS_VARIANT, [9, 0]]], "is_variant_triple" => [[:IS_VARIANT, [0, 0, 0]]],
      "get_variant_field_out_of_range" => [[:GET_VARIANT_FIELD, [0, 0, 1]]],
      "get_variant_field_negative" => [[:GET_VARIANT_FIELD, [0, 0, -1]]], "get_variant_field_pair" => [[:GET_VARIANT_FIELD, [0, 0]]],
      "get_variant_field_variant_out_of_range" => [[:GET_VARIANT_FIELD, [0, 9, 0]]],
      "array_pop_enum_out_of_table" => [[:ARRAY_POP, 9]], "array_pop_negative" => [[:ARRAY_POP, -1]],
      "array_pop_pair" => [[:ARRAY_POP, [0, 0]]], "array_pop_without_operand" => [[:ARRAY_POP]],
      "str_from_bytes_out_of_table" => [[:STR_FROM_BYTES, 9]], "str_from_bytes_without_operand" => [[:STR_FROM_BYTES]],
      "map_get_out_of_table" => [[:MAP_GET, 9]], "map_get_without_operand" => [[:MAP_GET]],
      "new_map_out_of_table" => [[:NEW_MAP, 9]], "new_map_negative" => [[:NEW_MAP, -1]], "new_map_without_operand" => [[:NEW_MAP]],
      "new_map_pair" => [[:NEW_MAP, [0, 0]]],
      "str_bytesize_with_operand" => [[:STR_BYTESIZE, 1]], "host_args_with_operand" => [[:HOST_ARGS, 0]],
      "fd_write_with_operand" => [[:FD_WRITE, [1, 2]]], "array_len_with_operand" => [[:ARRAY_LEN, 0]],
      "map_len_with_operand" => [[:MAP_LEN, 0]], "index_get_with_operand" => [[:INDEX_GET, 0]],
      "block_end_with_operand" => [[:BLOCK_END, 0]], "defer_end_with_operand" => [[:DEFER_END, 0]],
      "return_unwind_with_operand" => [[:RETURN_UNWIND, 0]],
      "call_block_integer" => [[:CALL_BLOCK, 0]], "call_block_slot_out_of_range" => [[:CALL_BLOCK, [3, 1]]],
      "call_block_negative_argc" => [[:CALL_BLOCK, [0, -1]]], "call_block_negative_slot" => [[:CALL_BLOCK, [-1, 0]]],
      "call_block_without_operand" => [[:CALL_BLOCK]], "call_block_triple" => [[:CALL_BLOCK, [0, 0, 0]]],
      "make_block_integer" => [[:MAKE_BLOCK, 3]], "make_block_without_operand" => [[:MAKE_BLOCK]],
      "make_block_not_a_later_block_end" => [[:MAKE_BLOCK, [0, 0]]], "make_block_target_out_of_range" => [[:MAKE_BLOCK, [99, 0]]],
      "defer_integer_out_of_range" => [[:DEFER, 99]], "defer_without_operand" => [[:DEFER]], "defer_pair" => [[:DEFER, [5, 1]]],
      "defer_to_itself" => [[:DEFER, 2]],
      "const_string_out_of_table" => [[:CONST, 4]]
    }.each { |name, rows| tab.bad("v002_#{name}", "LUMA-V002", rows) }
    # 操作の相手が正しくても、オペランドの形が先に見られる(流れ検査より前)。
    tab.bad("v002_wins_over_a_flow_error_before_it", "LUMA-V002", [[:ADD], [:NEW_STRUCT, 9]])
    # 関数の中の領域ごと: 入口コードの違反が先。
    tab.bad("v002_in_the_entry_code_first", "LUMA-V002", [N], top: [ins(:NEW_MAP, 9), ins(:CALL, [0, 0]), ins(:HALT)])
    tab.bad("v001_unknown_opcode_with_table_operand", "LUMA-V001", [[:NEW_STRUCTS, 0]])
    tab.bad("v011_return_unwind_in_the_entry_code", "LUMA-V011", [N], top: [ins(:CONST, 1), ins(:RETURN_UNWIND), ins(:HALT)])
    tab.bad("v011_halt_in_a_function_with_defer", "LUMA-V011", [%i[DEFER e], [:HALT], [:DEFER_END, nil, :e], N])
    tab.cases
  end

  # 型・スタックの検査(Effects・Flow)。
  def flow
    tab = Table.new
    simple_ops(tab)
    arithmetic_ops(tab)
    flow_text(tab)
    flow_struct_enum(tab)
    flow_array(tab)
    flow_map(tab)
    flow_bytes_and_calls(tab)
    flow_merges(tab)
    tab.cases
  end

  # 第1段の入力が覆わない算術・比較(SUB・MUL・DIV・REM・LE・GT・GE)。左右の型違い・スタック不足・結果の型。
  def arithmetic_ops(tab)
    { SUB: :Int, MUL: :Int, DIV: :Int, REM: :Int, LE: :Bool, GT: :Bool, GE: :Bool }.each do |opcode, result|
      name = opcode.to_s.downcase
      tab.ok("ok_#{name}", [N, N, [opcode]], ret: result)
      tab.bad("v012_#{name}_left_is_bool", "LUMA-V012", [T, N, [opcode]], ret: result)
      tab.bad("v012_#{name}_right_is_string", "LUMA-V012", [N, S, [opcode]], ret: result)
      tab.bad("v003_#{name}_one_operand", "LUMA-V003", [N, [opcode]], ret: result)
      tab.bad("v012_#{name}_result_type", "LUMA-V012", [N, N, [opcode]], ret: result == :Int ? :Bool : :Int)
    end
  end

  def flow_text(tab)
    tab.ok("ok_string_constant_return", [S], ret: :String)
    tab.ok("ok_to_s_all_displayable", [N, [:TO_S], T, [:TO_S], [:CONCAT, 2], U, [:TO_S], S, [:TO_S], [:CONCAT, 3]], ret: :String)
    tab.bad("v012_to_s_bytes", "LUMA-V012", [*push(:Bytes), [:TO_S]], ret: :String)
    tab.bad("v012_to_s_struct", "LUMA-V012", [*push(:User), [:TO_S]], ret: :String)
    tab.bad("v012_to_s_array", "LUMA-V012", [*push(:"Array[Int]"), [:TO_S]], ret: :String)
    tab.bad("v003_to_s_empty", "LUMA-V003", [[:TO_S]], ret: :String)
    tab.ok("ok_concat_one", [S, [:CONCAT, 1]], ret: :String)
    tab.bad("v012_concat_int_part", "LUMA-V012", [S, N, [:CONCAT, 2]], ret: :String)
    tab.bad("v012_concat_first_part_bool", "LUMA-V012", [T, S, [:CONCAT, 2]], ret: :String)
    tab.bad("v003_concat_too_few", "LUMA-V003", [S, [:CONCAT, 2]], ret: :String)
    tab.bad("v012_return_string_as_int", "LUMA-V012", [S])
    tab.bad("v012_add_string", "LUMA-V012", [S, N, [:ADD]])
    tab.bad("v012_neg_string", "LUMA-V012", [S, [:NEG]])
    tab.ok("ok_string_equality", [S, S, [:EQ]], ret: :Bool)
    tab.ok("ok_bytes_equality", [*push(:Bytes), *push(:Bytes), [:NE]], ret: :Bool)
    tab.bad("v012_string_equals_int", "LUMA-V012", [S, N, [:EQ]], ret: :Bool)
    tab.bad("v012_string_ordering", "LUMA-V012", [S, S, [:LT]], ret: :Bool)
    tab.bad("v012_struct_equality", "LUMA-V012", [*push(:User), *push(:User), [:EQ]], ret: :Bool)
    tab.bad("v012_array_equality", "LUMA-V012", [*push(:"Array[Int]"), *push(:"Array[Int]"), [:EQ]], ret: :Bool)
    tab.bad("v012_map_equality", "LUMA-V012", [*push(:"Map[String,Int]"), *push(:"Map[String,Int]"), [:NE]], ret: :Bool)
    tab.bad("v012_enum_equality", "LUMA-V012", [*push(:Shape), *push(:Shape), [:EQ]], ret: :Bool)
    tab.bad("v012_option_equality", "LUMA-V012", [[:NEW_VARIANT, [1, 1]], [:NEW_VARIANT, [1, 1]], [:EQ]], ret: :Bool)
    tab.ok("ok_store_and_load_string", [S, [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0]], ret: :String)
    tab.bad("v009_load_string_local_unassigned", "LUMA-V009", [[:LOAD_LOCAL, 1]], ret: :String)
    tab.bad("v012_call_with_string_for_int", "LUMA-V012", [S, [:CALL, [1, 1]]], extra: [["g", [:Int], :Int, 1, [[:LOAD_LOCAL, 0], [:RETURN]]]])
    tab.ok("ok_call_with_string_and_struct", [S, *push(:User), [:CALL, [1, 2]]], ret: :Int,
                                                                                 extra: [["g", %i[String User], :Int, 2, [[:LOAD_LOCAL, 1], [:GET_FIELD, [0, 1]], [:RETURN]]]])
    tab.bad("v012_call_argument_order", "LUMA-V012", [*push(:User), S, [:CALL, [1, 2]]], ret: :Int,
                                                                                         extra: [["g", %i[String User], :Int, 2, [N, [:RETURN]]]])
    tab.ok("ok_call_returns_array", [[:CALL, [1, 0]], [:ARRAY_LEN]], extra: [["g", [], :"Array[Int]", 0, [*push(:"Array[Int]"), [:RETURN]]]])
  end

  def flow_struct_enum(tab)
    tab.ok("ok_new_struct_returns_user", push(:User), ret: :User)
    tab.ok("ok_get_field_name", [*push(:User), [:GET_FIELD, [0, 0]]], ret: :String)
    tab.ok("ok_get_field_age", [*push(:User), [:GET_FIELD, [0, 1]]])
    tab.ok("ok_new_struct_without_fields", [[:NEW_STRUCT, 1]].tap { |r| r.unshift(N, N) }, ret: :Pt)
    tab.bad("v012_new_struct_field_order", "LUMA-V012", [N, S, [:NEW_STRUCT, 0]], ret: :User)
    tab.bad("v012_new_struct_field_type", "LUMA-V012", [S, T, [:NEW_STRUCT, 0]], ret: :User)
    tab.bad("v003_new_struct_underflow", "LUMA-V003", [S, [:NEW_STRUCT, 0]], ret: :User)
    tab.bad("v003_new_struct_empty", "LUMA-V003", [[:NEW_STRUCT, 0]], ret: :User)
    tab.bad("v012_get_field_on_int", "LUMA-V012", [N, [:GET_FIELD, [0, 1]]])
    tab.bad("v012_get_field_on_other_struct", "LUMA-V012", [*push(:User), [:GET_FIELD, [1, 0]]])
    tab.bad("v003_get_field_empty", "LUMA-V003", [[:GET_FIELD, [0, 0]]])
    tab.bad("v012_get_field_result_type", "LUMA-V012", [*push(:User), [:GET_FIELD, [0, 0]]])
    tab.bad("v012_return_struct_as_int", "LUMA-V012", push(:User))
    tab.ok("ok_new_variant_circle", [N, [:NEW_VARIANT, [0, 0]]], ret: :Shape)
    tab.ok("ok_new_variant_rect", [N, N, [:NEW_VARIANT, [0, 1]]], ret: :Shape)
    tab.ok("ok_new_variant_empty", [[:NEW_VARIANT, [0, 2]]], ret: :Shape)
    tab.ok("ok_is_variant", [N, [:NEW_VARIANT, [0, 0]], [:IS_VARIANT, [0, 0]]], ret: :Bool)
    tab.ok("ok_get_variant_field", [N, N, [:NEW_VARIANT, [0, 1]], [:GET_VARIANT_FIELD, [0, 1, 1]]])
    tab.bad("v012_new_variant_payload_type", "LUMA-V012", [T, [:NEW_VARIANT, [0, 0]]], ret: :Shape)
    tab.bad("v003_new_variant_underflow", "LUMA-V003", [N, [:NEW_VARIANT, [0, 1]]], ret: :Shape)
    tab.bad("v003_new_variant_empty", "LUMA-V003", [[:NEW_VARIANT, [0, 0]]], ret: :Shape)
    tab.bad("v003_is_variant_empty", "LUMA-V003", [[:IS_VARIANT, [0, 0]]], ret: :Bool)
    tab.bad("v003_get_variant_field_empty", "LUMA-V003", [[:GET_VARIANT_FIELD, [0, 0, 0]]])
    tab.bad("v012_is_variant_on_int", "LUMA-V012", [N, [:IS_VARIANT, [0, 0]]], ret: :Bool)
    tab.bad("v012_get_variant_field_on_int", "LUMA-V012", [N, [:GET_VARIANT_FIELD, [0, 0, 0]]])
    tab.bad("v012_is_variant_other_enum", "LUMA-V012", [N, [:NEW_VARIANT, [0, 0]], [:IS_VARIANT, [1, 0]]], ret: :Bool)
    tab.bad("v012_get_variant_field_string_payload_as_int", "LUMA-V012", [S, [:NEW_VARIANT, [2, 0]], [:GET_VARIANT_FIELD, [2, 0, 0]]], ret: :Int)
    tab.bad("v012_get_variant_field_result_type", "LUMA-V012", [N, [:NEW_VARIANT, [0, 0]], [:GET_VARIANT_FIELD, [0, 0, 0]]], ret: :Bool)
    tab.ok("ok_option_some_and_none", [N, [:NEW_VARIANT, [1, 0]], [:POP], [:NEW_VARIANT, [1, 1]], [:POP], N])
    tab.ok("ok_return_option_type", [N, [:NEW_VARIANT, [1, 0]]], ret: :"Option[Int]")
    tab.bad("v012_return_option_of_other_type", "LUMA-V012", [N, [:NEW_VARIANT, [1, 0]]], ret: :"Option[String]")
    tab.ok("ok_return_unwind_keeps_the_top_value", [N, N, N, [:NEW_VARIANT, [1, 0]], [:RETURN_UNWIND]], ret: :"Option[Int]", bare: true)
    tab.bad("v003_return_unwind_empty", "LUMA-V003", [[:RETURN_UNWIND]], bare: true)
    tab.bad("v012_return_unwind_type", "LUMA-V012", [N, S, [:RETURN_UNWIND]], bare: true)
    tab.ok("ok_return_unwind_single", [N, [:RETURN_UNWIND]], bare: true)
    tab.bad("v012_return_unwind_wins_over_stack_shape", "LUMA-V012", [S, N, [:RETURN_UNWIND]], ret: :String, bare: true)
    tab.bad("v004_return_with_two_values", "LUMA-V004", [N, N])
    tab.bad("v004_return_with_two_strings", "LUMA-V004", [S, S], ret: :String)
  end

  def flow_array(tab)
    tab.ok("ok_new_array_ints", [N, N, [:NEW_ARRAY, [0, 2]]], ret: :"Array[Int]")
    tab.ok("ok_new_array_of_arrays", [*push(:"Array[Int]"), [:NEW_ARRAY, [2, 1]]], ret: :"Array[Array[Int]]")
    tab.ok("ok_new_array_of_structs", [*push(:User), [:NEW_ARRAY, [3, 1]]], ret: :"Array[User]")
    tab.bad("v012_new_array_element_type", "LUMA-V012", [N, S, [:NEW_ARRAY, [0, 2]]], ret: :"Array[Int]")
    tab.bad("v003_new_array_underflow", "LUMA-V003", [N, [:NEW_ARRAY, [0, 2]]], ret: :"Array[Int]")
    tab.bad("v003_new_array_huge_count", "LUMA-V003", [N, [:NEW_ARRAY, [0, 10**40]]], ret: :"Array[Int]")
    tab.bad("v012_return_array_of_other_element", "LUMA-V012", [[:NEW_ARRAY, [1, 0]]], ret: :"Array[Int]")
    tab.ok("ok_index_get", [*push(:"Array[Int]"), N, [:INDEX_GET]])
    tab.ok("ok_index_get_nested", [[:NEW_ARRAY, [2, 0]], N, [:INDEX_GET], [:ARRAY_LEN]])
    tab.bad("v012_index_get_index_type", "LUMA-V012", [*push(:"Array[Int]"), S, [:INDEX_GET]])
    tab.bad("v012_index_get_on_int", "LUMA-V012", [N, N, [:INDEX_GET]])
    tab.bad("v003_index_get_one_value", "LUMA-V003", [N, [:INDEX_GET]])
    tab.bad("v012_index_get_result_type", "LUMA-V012", [*push(:"Array[String]"), N, [:INDEX_GET]])
    tab.ok("ok_array_push", [*push(:"Array[Int]"), N, [:ARRAY_PUSH]], ret: :Unit)
    tab.bad("v012_array_push_value_type", "LUMA-V012", [*push(:"Array[Int]"), S, [:ARRAY_PUSH]], ret: :Unit)
    tab.bad("v012_array_push_on_string", "LUMA-V012", [S, N, [:ARRAY_PUSH]], ret: :Unit)
    tab.bad("v003_array_push_underflow", "LUMA-V003", [N, [:ARRAY_PUSH]], ret: :Unit)
    tab.ok("ok_array_set", [*push(:"Array[String]"), N, S, [:ARRAY_SET]], ret: :Unit)
    tab.bad("v012_array_set_index_type", "LUMA-V012", [*push(:"Array[String]"), S, S, [:ARRAY_SET]], ret: :Unit)
    tab.bad("v012_array_set_value_type", "LUMA-V012", [*push(:"Array[String]"), N, N, [:ARRAY_SET]], ret: :Unit)
    tab.bad("v012_array_set_on_int", "LUMA-V012", [N, N, N, [:ARRAY_SET]], ret: :Unit)
    tab.bad("v003_array_set_underflow", "LUMA-V003", [N, N, [:ARRAY_SET]], ret: :Unit)
    tab.ok("ok_array_pop_int", [*push(:"Array[Int]"), [:ARRAY_POP, 1]], ret: :"Option[Int]")
    tab.ok("ok_array_pop_string", [*push(:"Array[String]"), [:ARRAY_POP, 2]], ret: :"Option[String]")
    tab.bad("v002_array_pop_wrong_option", "LUMA-V002", [*push(:"Array[Int]"), [:ARRAY_POP, 2]], ret: :"Option[String]")
    tab.bad("v002_array_pop_option_with_the_wrong_payload", "LUMA-V002", [*push(:"Array[Int]"), [:ARRAY_POP, 1]], ret: :"Option[Int]",
                                                                                                                  tables: { enums: [SHAPE, ET.new(name: "Option[Int]", variants: [["Some", [:String]], ["None", []]])] })
    tab.bad("v002_array_pop_not_an_option", "LUMA-V002", [*push(:"Array[Int]"), [:ARRAY_POP, 0]], ret: :Shape)
    tab.bad("v012_array_pop_on_int", "LUMA-V012", [N, [:ARRAY_POP, 1]], ret: :"Option[Int]")
    tab.bad("v003_array_pop_empty", "LUMA-V003", [[:ARRAY_POP, 1]], ret: :"Option[Int]")
    tab.bad("v012_array_len_on_map", "LUMA-V012", [*push(:"Map[String,Int]"), [:ARRAY_LEN]])
    tab.ok("ok_array_in_a_local_across_a_loop", [*push(:"Array[Int]"), [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0], N, [:ARRAY_PUSH], [:POP], [:LOAD_LOCAL, 0], [:ARRAY_LEN]])
  end

  def flow_map(tab)
    tab.ok("ok_new_map", [[:NEW_MAP, 0]], ret: :"Map[String,Int]")
    tab.ok("ok_map_set", [*push(:"Map[String,Int]"), S, N, [:MAP_SET]], ret: :Unit)
    tab.ok("ok_map_set_int_keys", [*push(:"Map[Int,Bool]"), N, T, [:MAP_SET]], ret: :Unit)
    tab.bad("v012_map_set_key_type", "LUMA-V012", [*push(:"Map[String,Int]"), N, N, [:MAP_SET]], ret: :Unit)
    tab.bad("v012_map_set_value_type", "LUMA-V012", [*push(:"Map[String,Int]"), S, S, [:MAP_SET]], ret: :Unit)
    tab.bad("v012_map_set_on_array", "LUMA-V012", [*push(:"Array[Int]"), S, N, [:MAP_SET]], ret: :Unit)
    tab.bad("v003_map_set_underflow", "LUMA-V003", [S, N, [:MAP_SET]], ret: :Unit)
    tab.ok("ok_map_get", [*push(:"Map[String,Int]"), S, [:MAP_GET, 1]], ret: :"Option[Int]")
    tab.ok("ok_map_get_bool_value", [*push(:"Map[Int,Bool]"), N, [:MAP_GET, 3]], ret: :"Option[Bool]")
    tab.ok("ok_map_get_array_value", [[:NEW_MAP, 2], S, [:MAP_GET, 4]], ret: :"Option[Array[Int]]")
    tab.bad("v002_map_get_wrong_option", "LUMA-V002", [*push(:"Map[String,Int]"), S, [:MAP_GET, 2]], ret: :"Option[String]")
    tab.bad("v012_map_get_key_type", "LUMA-V012", [*push(:"Map[String,Int]"), N, [:MAP_GET, 1]], ret: :"Option[Int]")
    tab.bad("v012_map_get_on_string", "LUMA-V012", [S, S, [:MAP_GET, 1]], ret: :"Option[Int]")
    tab.bad("v003_map_get_underflow", "LUMA-V003", [S, [:MAP_GET, 1]], ret: :"Option[Int]")
    tab.ok("ok_map_has", [*push(:"Map[String,Int]"), S, [:MAP_HAS]], ret: :Bool)
    tab.ok("ok_map_remove", [*push(:"Map[Int,Bool]"), N, [:MAP_REMOVE]], ret: :Bool)
    tab.bad("v012_map_has_key_type", "LUMA-V012", [*push(:"Map[String,Int]"), T, [:MAP_HAS]], ret: :Bool)
    tab.bad("v012_map_remove_key_type", "LUMA-V012", [*push(:"Map[Int,Bool]"), S, [:MAP_REMOVE]], ret: :Bool)
    tab.bad("v012_map_remove_on_int", "LUMA-V012", [N, N, [:MAP_REMOVE]], ret: :Bool)
    tab.bad("v003_map_has_underflow", "LUMA-V003", [S, [:MAP_HAS]], ret: :Bool)
    tab.bad("v012_map_len_on_array", "LUMA-V012", [*push(:"Array[Int]"), [:MAP_LEN]])
    tab.ok("ok_map_keys_of_int_map", [*push(:"Map[Int,Bool]"), [:MAP_KEYS]], ret: :"Array[Int]")
    tab.bad("v012_map_keys_on_string", "LUMA-V012", [S, [:MAP_KEYS]], ret: :"Array[String]")
    tab.bad("v012_map_keys_result_type", "LUMA-V012", [*push(:"Map[String,Int]"), [:MAP_KEYS]], ret: :"Array[Int]")
  end

  def flow_bytes_and_calls(tab)
    tab.ok("ok_str_from_bytes", [*push(:Bytes), [:STR_FROM_BYTES, 2]], ret: :"Option[String]")
    tab.bad("v002_str_from_bytes_wrong_option", "LUMA-V002", [*push(:Bytes), [:STR_FROM_BYTES, 1]], ret: :"Option[Int]")
    tab.bad("v012_str_from_bytes_on_string", "LUMA-V012", [S, [:STR_FROM_BYTES, 2]], ret: :"Option[String]")
    tab.bad("v003_str_from_bytes_empty", "LUMA-V003", [[:STR_FROM_BYTES, 2]], ret: :"Option[String]")
    tab.ok("ok_defer_resource_pair", [S, [:RES_OPEN], [:RES_CLOSE], [:POP], N])
    tab.ok("ok_host_write_to_stdout", [N, *push(:Bytes), [:FD_WRITE]])
  end

  def at(row, label) = [row[0], row[1], label]

  def label_first(rows, label) = rows.each_with_index.map { |row, i| i.zero? ? at(row, label) : row }

  # T; JUMP_IF_FALSE else; <left>; JUMP join; else: <right>; join: <tail>
  def diamond(left, right, tail) = [T, %i[JUMP_IF_FALSE else], *left, %i[JUMP join], *label_first(right, :else), *label_first(tail, :join)]

  def flow_merges(tab)
    PUSH.each_key do |type|
      tab.ok("ok_merge_same_#{type.to_s.gsub(/\W/, '_')}", diamond(PUSH[type], PUSH[type], [[:RETURN]]), ret: type, bare: true)
    end
    {
      "int_with_string" => [%i[Int String], :Int], "string_with_bytes" => [%i[String Bytes], :String],
      "user_with_pt" => [[:User, [N, N, [:NEW_STRUCT, 1]]], :User],
      "array_int_with_array_string" => [%i[Array[Int] Array[String]], :"Array[Int]"],
      "shape_with_option" => [[:Shape, [N, [:NEW_VARIANT, [1, 0]]]], :Shape],
      "map_with_other_map" => [%i[Map[String,Int] Map[Int,Bool]], :"Map[String,Int]"],
      "unit_with_bool" => [%i[Unit Bool], :Unit]
    }.each do |name, (pair, ret)|
      left = PUSH.fetch(pair[0])
      right = pair[1].is_a?(Array) ? pair[1] : PUSH.fetch(pair[1])
      tab.bad("v008_merge_#{name}", "LUMA-V008", diamond(left, right, [[:RETURN]]), ret: ret, bare: true)
    end
    tab.bad("v008_merge_heights", "LUMA-V008", diamond([N, N], [N], [[:RETURN]]), bare: true)
    tab.bad("v008_merge_height_of_strings", "LUMA-V008", diamond([S], [S, S], [[:RETURN]]), ret: :String, bare: true)
    # ローカルの合流: 同じ型なら残り、違う型・片方だけなら未初期化になる。
    tab.ok("ok_merge_locals_same_string", diamond([S, [:STORE_LOCAL, 0]], [S, [:STORE_LOCAL, 0]], [[:LOAD_LOCAL, 0], [:RETURN]]), ret: :String, bare: true)
    tab.bad("v009_merge_locals_different_types", "LUMA-V009", diamond([S, [:STORE_LOCAL, 0]], [N, [:STORE_LOCAL, 0]], [[:LOAD_LOCAL, 0], [:RETURN]]), ret: :String, bare: true)
    tab.bad("v009_merge_locals_one_arm_only", "LUMA-V009", diamond([*push(:User), [:STORE_LOCAL, 0]], [N, [:POP]], [[:LOAD_LOCAL, 0], [:RETURN]]), ret: :User, bare: true)
    tab.ok("ok_merge_locals_function_value_kept", diamond([N, [:POP]], [N, [:POP]], [N, [:RETURN]]), bare: true)
    tab.bad("v012_return_after_merge", "LUMA-V012", diamond([S], [S], [[:RETURN]]), bare: true)
    tab.bad("v005_arm_falls_off_the_end", "LUMA-V005", [T, %i[JUMP_IF_FALSE else], N, [:RETURN], at(S, :else)], bare: true)
    tab.bad("v012_branch_condition_string", "LUMA-V012", [S, %i[JUMP_IF_FALSE else], N, [:RETURN], at(N, :else), [:RETURN]], bare: true)
  end

  DEFER_GOOD = [%i[DEFER e], N, [:POP], [:DEFER_END, nil, :e], N, [:RETURN]].freeze

  # DEFER・DEFER_END(V016・V002・V003・V005・V009・V011)。関数の中で、`bare: true` で RETURN を自分で書く。
  def defers
    tab = Table.new
    tab.ok("ok_defer_basic", DEFER_GOOD, bare: true)
    tab.ok("ok_defer_empty_body", [%i[DEFER e], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.ok("ok_defer_with_a_value_on_the_stack", [N, %i[DEFER e], N, [:POP], [:DEFER_END, nil, :e], [:RETURN]], bare: true)
    tab.ok("ok_defer_with_a_string_resource", [S, [:RES_OPEN], [:STORE_LOCAL, 0], %i[DEFER e], [:LOAD_LOCAL, 0], [:RES_CLOSE], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.ok("ok_defer_in_the_entry_code", [N], top: [ins(:DEFER, 1), ins(:DEFER_END), ins(:CALL, [0, 0]), ins(:HALT)])
    tab.ok("ok_defer_reads_a_local_assigned_before", [N, [:STORE_LOCAL, 0], %i[DEFER e], [:LOAD_LOCAL, 0], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v002_defer_operand_not_a_defer_end", "LUMA-V002", [[:DEFER, 4], N, [:POP], [:DEFER_END], N, [:RETURN]], bare: true)
    tab.bad("v002_defer_operand_is_an_earlier_defer_end", "LUMA-V002", [%i[DEFER d], [:DEFER_END, nil, :d], %i[DEFER d], [:DEFER_END], N, [:RETURN]], bare: true)
    tab.bad("v002_defer_operand_is_itself", "LUMA-V002", [[:DEFER, 2], N, [:RETURN]], bare: true)
    tab.bad("v002_defer_operand_out_of_range", "LUMA-V002", [[:DEFER, 99], N, [:RETURN]], bare: true)
    tab.bad("v002_defer_operand_missing", "LUMA-V002", [[:DEFER], [:DEFER_END], N, [:RETURN]], bare: true)
    tab.bad("v002_defer_operand_pair", "LUMA-V002", [[:DEFER, [5, 1]], [:DEFER_END], N, [:RETURN]], bare: true)
    tab.bad("v016_return_in_defer_body", "LUMA-V016", [%i[DEFER e], N, [:RETURN], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v016_return_unwind_in_defer_body", "LUMA-V016", [%i[DEFER e], N, [:RETURN_UNWIND], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v016_nested_defer", "LUMA-V016", [%i[DEFER outer], %i[DEFER inner], [:DEFER_END, nil, :inner], [:DEFER_END, nil, :outer], N, [:RETURN]], bare: true)
    tab.bad("v016_defer_end_without_defer", "LUMA-V016", [[:DEFER_END], N, [:RETURN]], bare: true)
    tab.bad("v016_second_defer_end_is_unmatched", "LUMA-V016", [%i[DEFER e], [:DEFER_END, nil, :e], [:DEFER_END], N, [:RETURN]], bare: true)
    tab.bad("v016_branch_into_a_body", "LUMA-V016", [T, %i[JUMP_IF_FALSE in], %i[DEFER e], N, [:POP, nil, :in], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v016_branch_out_of_a_body", "LUMA-V016", [%i[DEFER e], T, %i[JUMP_IF_FALSE out], [:DEFER_END, nil, :e], N, [:RETURN, nil, :out]], bare: true)
    tab.bad("v016_body_leaves_a_value", "LUMA-V016", [%i[DEFER e], N, [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v016_body_consumes_a_value", "LUMA-V016", [N, %i[DEFER e], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v016_body_changes_the_type_below", "LUMA-V016", [N, %i[DEFER e], [:POP], S, [:DEFER_END, nil, :e], [:RETURN]], bare: true)
    tab.bad("v003_underflow_in_a_body", "LUMA-V003", [%i[DEFER e], [:POP], N, [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v009_uninitialized_read_in_a_body", "LUMA-V009", [%i[DEFER e], [:LOAD_LOCAL, 0], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v012_type_error_in_a_body", "LUMA-V012", [%i[DEFER e], S, N, [:ADD], [:POP], [:DEFER_END, nil, :e], N, [:RETURN]], bare: true)
    tab.bad("v005_falls_off_after_defer_end", "LUMA-V005", [N, %i[DEFER e], N, [:POP], [:DEFER_END, nil, :e]], bare: true)
    tab.bad("v005_defer_end_is_the_last_row_of_the_function", "LUMA-V005", [N, %i[DEFER e], [:DEFER_END, nil, :e]], bare: true)
    tab.bad("v012_res_open_wants_string", "LUMA-V012", [N, [:RES_OPEN], [:RETURN]], bare: true)
    tab.bad("v012_res_close_wants_int", "LUMA-V012", [S, [:RES_CLOSE], [:POP], N, [:RETURN]], bare: true)
    tab.cases
  end

  G = ["g", [:"Fn[Int,Int]"], :Int, 1, [N, [:CALL_BLOCK, [0, 1]], [:RETURN]]].freeze
  GOOD_BLOCK = [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0], N, [:ADD], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]].freeze

  def block_rows(rows, **) = { rows: rows, extra: [G], bare: true, ** }

  # MAKE_BLOCK・BLOCK_END・CALL_BLOCK と Fn 型(V017・V018・V002・V009・V010・V012)。f は命令 2 から、g(ブロックを受ける関数)がその後ろ。
  def blocks # rubocop:disable Metrics/MethodLength
    tab = Table.new
    add = ->(name, code, rows, **opts) { code ? tab.bad(name, code, rows, extra: [G], bare: true, **opts) : tab.ok(name, rows, extra: [G], bare: true, **opts) }
    add.call("ok_block_basic", nil, GOOD_BLOCK)
    add.call("ok_block_nested", nil, [[:MAKE_BLOCK, [:outer, 0]], [:STORE_LOCAL, 0], [:MAKE_BLOCK, [:inner, 0]], [:STORE_LOCAL, 1], [:LOAD_LOCAL, 1], [:BLOCK_END, nil, :inner],
                                      [:CALL, [1, 1]], [:BLOCK_END, nil, :outer], [:CALL, [1, 1]], [:RETURN]])
    add.call("ok_block_with_branches_inside", nil, [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], T, %i[JUMP_IF_FALSE else], [:LOAD_LOCAL, 0], %i[JUMP end],
                                                    at(N, :else), [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("ok_block_in_a_loop", nil, [at(T, :top), %i[JUMP_IF_FALSE out], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end],
                                         [:CALL, [1, 1]], [:POP], %i[JUMP top], at(N, :out), [:RETURN]], locals: 1)
    add.call("ok_block_inside_a_defer_body", nil, [%i[DEFER d], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP],
                                                   [:DEFER_END, nil, :d], N, [:RETURN]])
    add.call("ok_block_without_params", nil, [[:MAKE_BLOCK, [:end, 1]], N, [:POP], U, [:BLOCK_END, nil, :end], [:STORE_LOCAL, 0], [:CALL_BLOCK, [0, 0]], [:POP], N, [:RETURN]])
    add.call("ok_block_with_string_and_int_params", nil, [[:MAKE_BLOCK, [:end, 2]], [:STORE_LOCAL, 1], [:POP], T, [:BLOCK_END, nil, :end], [:STORE_LOCAL, 0], S, N, [:CALL_BLOCK, [0, 2]], [:POP], N, [:RETURN]])
    add.call("ok_call_block_in_the_entry_function_result", nil, [*GOOD_BLOCK.first(7), [:RETURN]])
    [[[6, 0]], [[7, 5]], [[2, 0]], [7], [nil], [[99, 0]], [[0, 0]], [[7, -1]]].each_with_index do |(operand), i|
      rows = GOOD_BLOCK.dup
      rows[0] = [:MAKE_BLOCK, operand]
      add.call("v002_make_block_operand_#{i}", "LUMA-V002", rows)
    end
    add.call("v017_block_end_without_make_block", "LUMA-V017", [N, [:BLOCK_END], [:RETURN]])
    add.call("v017_two_make_blocks_share_a_block_end", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:MAKE_BLOCK, [:end, 0]], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v017_overlapping_bodies", "LUMA-V017", [[:MAKE_BLOCK, [:a, 0]], [:MAKE_BLOCK, [:b, 0]], N, [:BLOCK_END, nil, :a], N, [:BLOCK_END, nil, :b], [:CALL, [1, 1]], [:RETURN]])
    add.call("v017_return_in_a_body", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:RETURN], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v017_return_unwind_in_a_body", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:RETURN_UNWIND], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v017_defer_in_a_body", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], %i[DEFER d], [:DEFER_END, nil, :d], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v017_branch_into_a_body", "LUMA-V017", [T, %i[JUMP_IF_FALSE inside], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0, :inside], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]], locals: 1)
    add.call("v017_branch_out_of_a_body", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], T, %i[JUMP_IF_FALSE after], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1], :after], [:RETURN]], locals: 1)
    add.call("v017_body_leaves_no_value", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v017_body_leaves_two_values", "LUMA-V017", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], N, N, [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v012_body_result_type", "LUMA-V012", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], S, [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v003_body_underflow", "LUMA-V003", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:POP], N, [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v005_block_at_the_end_of_the_function", "LUMA-V005", [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end]])
    add.call("v012_call_with_a_block_of_the_wrong_type", "LUMA-V012", [[:MAKE_BLOCK, [:end, 1]], U, [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v012_call_block_on_a_non_function_local", "LUMA-V012", [N, [:STORE_LOCAL, 0], N, [:CALL_BLOCK, [0, 1]], [:RETURN]])
    add.call("v009_call_block_on_an_unassigned_local", "LUMA-V009", [N, [:CALL_BLOCK, [1, 1]], [:RETURN]])
    add.call("v010_call_block_argc_differs", "LUMA-V010", [*GOOD_BLOCK.first(6), [:STORE_LOCAL, 1], N, N, [:CALL_BLOCK, [1, 2]], [:RETURN]])
    add.call("v012_call_block_argument_type", "LUMA-V012", [*GOOD_BLOCK.first(6), [:STORE_LOCAL, 1], S, [:CALL_BLOCK, [1, 1]], [:RETURN]])
    add.call("v003_call_block_without_arguments", "LUMA-V003", [*GOOD_BLOCK.first(6), [:STORE_LOCAL, 1], [:CALL_BLOCK, [1, 1]], [:RETURN]])
    add.call("v012_call_block_bool_result_returned_as_int", "LUMA-V012",
             [[:MAKE_BLOCK, [:end, 2]], [:STORE_LOCAL, 1], [:POP], T, [:BLOCK_END, nil, :end], [:STORE_LOCAL, 0], S, N, [:CALL_BLOCK, [0, 2]], [:RETURN]])
    add.call("v002_make_block_targets_an_earlier_block_end", "LUMA-V002", [*GOOD_BLOCK.first(6), [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 1], N, [:RETURN]])
    add.call("v012_call_block_result_is_checked", "LUMA-V012", [*GOOD_BLOCK.first(6), [:STORE_LOCAL, 1], N, [:CALL_BLOCK, [1, 1]], [:TO_S], [:RETURN]])
    # ブロック本体の STORE_LOCAL(V018、ADR 0054)。
    add.call("v018_body_stores_another_type_into_an_outer_local", "LUMA-V018",
             [N, [:STORE_LOCAL, 1], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], S, [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("ok_body_stores_the_same_type_into_an_outer_local", nil,
             [N, [:STORE_LOCAL, 1], [:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], N, [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    add.call("v018_nested_body_stores_into_the_function_local", "LUMA-V018",
             [N, [:STORE_LOCAL, 2], [:MAKE_BLOCK, [:outer, 0]], [:STORE_LOCAL, 0], [:MAKE_BLOCK, [:inner, 0]], [:STORE_LOCAL, 1], T, [:STORE_LOCAL, 2], [:LOAD_LOCAL, 1],
              [:BLOCK_END, nil, :inner], [:CALL, [1, 1]], [:BLOCK_END, nil, :outer], [:CALL, [1, 1]], [:RETURN]])
    add.call("v018_nested_body_stores_into_a_local_made_by_the_outer_body", "LUMA-V018",
             [[:MAKE_BLOCK, [:outer, 0]], [:STORE_LOCAL, 0], N, [:STORE_LOCAL, 2], [:MAKE_BLOCK, [:inner, 0]], [:STORE_LOCAL, 1], S, [:STORE_LOCAL, 2], [:LOAD_LOCAL, 1],
              [:BLOCK_END, nil, :inner], [:CALL, [1, 1]], [:BLOCK_END, nil, :outer], [:CALL, [1, 1]], [:RETURN]])
    add.call("v018_outer_store_of_another_type_into_a_slot_the_body_writes", "LUMA-V018",
             [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], N, [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP], S, [:STORE_LOCAL, 1], N, [:RETURN]])
    add.call("ok_uninitialized_slots_written_with_one_type", nil,
             [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], N, [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:POP], N, [:STORE_LOCAL, 1], N, [:RETURN]])
    add.call("v018_two_stores_in_the_body_with_different_types", "LUMA-V018",
             [[:MAKE_BLOCK, [:end, 0]], [:STORE_LOCAL, 0], N, [:STORE_LOCAL, 1], T, [:STORE_LOCAL, 1], [:LOAD_LOCAL, 0], [:BLOCK_END, nil, :end], [:CALL, [1, 1]], [:RETURN]])
    tab.cases
  end

  # 読込み(B004)のうち、新しい表・定数の形。合格する文書の JSON を壊して作る。
  def decode_tables
    full = JSON.parse(dump(program([S, [:STR_BYTESIZE]])))
    alter = lambda do |doc, &block|
      copy = JSON.parse(JSON.generate(doc))
      block.call(copy)
      JSON.generate(copy)
    end
    {
      "ok_string_constant_document" => [alter.call(full) { |d| d["constants"][0] = { "type" => "string", "value" => "\u3042\u3044\"x\\\n" } }, nil],
      "ok_array_types_key_may_be_missing" => [alter.call(full) { |d| d.delete("array_types") }, nil],
      "ok_all_optional_table_keys_missing" => [alter.call(full) { |d| %w[array_types map_types enums block_types].each { |k| d.delete(k) } }, nil],
      "b004_structs_key_missing" => [alter.call(full) { |d| d.delete("structs") }, "LUMA-B004"],
      "b004_structs_not_array" => [alter.call(full) { |d| d["structs"] = {} }, "LUMA-B004"],
      "b004_struct_not_object" => [alter.call(full) { |d| d["structs"] = [1] }, "LUMA-B004"],
      "b004_struct_fields_missing" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A" }] }, "LUMA-B004"],
      "b004_struct_field_not_object" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A", "fields" => [5] }] }, "LUMA-B004"],
      "b004_struct_field_name_not_string" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A", "fields" => [{ "name" => 1, "type" => "Int" }] }] }, "LUMA-B004"],
      "b004_struct_field_type_not_string" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A", "fields" => [{ "name" => "x", "type" => 1 }] }] }, "LUMA-B004"],
      "b004_struct_field_type_not_identifier" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A", "fields" => [{ "name" => "x", "type" => "1Int" }] }] }, "LUMA-B004"],
      "b004_struct_name_not_string" => [alter.call(full) { |d| d["structs"] = [{ "name" => 1, "fields" => [] }] }, "LUMA-B004"],
      "b004_struct_name_missing_after_fields" => [alter.call(full) { |d| d["structs"] = [{ "fields" => [] }] }, "LUMA-B004"],
      "b004_array_types_not_array" => [alter.call(full) { |d| d["array_types"] = "x" }, "LUMA-B004"],
      "b004_array_types_not_strings" => [alter.call(full) { |d| d["array_types"] = [1] }, "LUMA-B004"],
      "b004_array_types_not_identifier" => [alter.call(full) { |d| d["array_types"] = ["Array[Int] "] }, "LUMA-B004"],
      "b004_map_types_not_strings" => [alter.call(full) { |d| d["map_types"] = [nil] }, "LUMA-B004"],
      "b004_map_types_null" => [alter.call(full) { |d| d["map_types"] = nil }, "LUMA-B004"],
      "b004_block_types_not_strings" => [alter.call(full) { |d| d["block_types"] = [{}] }, "LUMA-B004"],
      "b004_block_types_not_identifier" => [alter.call(full) { |d| d["block_types"] = ["Fn(Int)"] }, "LUMA-B004"],
      "b004_enums_not_array" => [alter.call(full) { |d| d["enums"] = 1 }, "LUMA-B004"],
      "b004_enum_not_object" => [alter.call(full) { |d| d["enums"] = [[]] }, "LUMA-B004"],
      "b004_enum_variants_missing" => [alter.call(full) { |d| d["enums"] = [{ "name" => "E" }] }, "LUMA-B004"],
      "b004_enum_variant_not_object" => [alter.call(full) { |d| d["enums"] = [{ "name" => "E", "variants" => ["A"] }] }, "LUMA-B004"],
      "b004_enum_variant_fields_not_strings" => [alter.call(full) { |d| d["enums"] = [{ "name" => "E", "variants" => [{ "name" => "A", "fields" => [1] }] }] }, "LUMA-B004"],
      "b004_enum_variant_name_not_string" => [alter.call(full) { |d| d["enums"] = [{ "name" => "E", "variants" => [{ "name" => 1, "fields" => [] }] }] }, "LUMA-B004"],
      "b004_enum_variant_field_not_identifier" => [alter.call(full) { |d| d["enums"] = [{ "name" => "E", "variants" => [{ "name" => "A", "fields" => ["a b"] }] }] }, "LUMA-B004"],
      "b004_enum_name_not_string" => [alter.call(full) { |d| d["enums"] = [{ "name" => 1, "variants" => [] }] }, "LUMA-B004"],
      "b004_string_constant_value_not_string" => [alter.call(full) { |d| d["constants"][0] = { "type" => "string", "value" => 1 } }, "LUMA-B004"],
      "b004_string_constant_value_missing" => [alter.call(full) { |d| d["constants"][0] = { "type" => "string" } }, "LUMA-B004"],
      # 読込みの検査の順序: 関数表(B004)は型の表より先、構造体表は配列型表より先。
      "b004_function_error_before_table_error" => [alter.call(full) do |d|
        d["functions"][0]["entry"] = -1
        d["structs"] = 1
      end, "LUMA-B004"],
      "v013_via_json_duplicate_struct" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A", "fields" => [] }, { "name" => "A", "fields" => [] }] }, "LUMA-V013"],
      "v015_via_json_enum_unknown_payload" => [alter.call(full) { |d| d["enums"] = [{ "name" => "E", "variants" => [{ "name" => "A", "fields" => ["Zed"] }] }] }, "LUMA-V015"],
      "v014_via_json_array_type_unknown" => [alter.call(full) { |d| d["array_types"] = ["Array[Zed]"] }, "LUMA-V014"],
      "v017_via_json_block_type_not_function" => [alter.call(full) { |d| d["block_types"] = ["Int"] }, "LUMA-V017"],
      "ok_struct_name_with_unicode_and_quote" => [alter.call(full) do |d|
        d["array_types"] = []
        d["structs"] = [{ "name" => "\u9332x\"", "fields" => [{ "name" => "x\n", "type" => "Int" }] }]
      end, nil],
      "v013_struct_name_with_unicode_unknown_field_type" => [alter.call(full) { |d| d["structs"] = [{ "name" => "\u69cb\u9020", "fields" => [{ "name" => "x\u3042", "type" => "Nope" }] }] }, "LUMA-V013"],
      "v013_duplicate_field_name_with_unicode" => [alter.call(full) { |d| d["structs"] = [{ "name" => "A", "fields" => [{ "name" => "\u3042\"", "type" => "Int" }, { "name" => "\u3042\"", "type" => "Int" }] }] }, "LUMA-V013"]
    }
  end

  # 埋め込みソースつきの診断(新しい命令の違反に 行:列 が付く。列は Unicode スカラー値単位、Span は UTF-8 のバイト位置)。
  def with_source
    source = Luma::SourceFile.new(path: "p.lm", text: "s = \"\u3042\u3044\" + 1\nu = 2\n")
    spans = [0, 0, 0, 12, 13, 13].map { |s| Luma::Span.new(source_id: 0, start_byte: s, end_byte: s + 1) }
    bad = program([S, N, [:ADD]])
    ok = program([S, [:STR_BYTESIZE]])
    {
      "src_v012_string_plus_int_position" => [B::Serializer.dump(B::Program.new(**bad.to_h, spans: spans), source: source), "LUMA-V012"],
      "src_ok_with_strings" => [B::Serializer.dump(B::Program.new(**ok.to_h, spans: spans), source: source), nil]
    }
  end

  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength, Layout/LineLength

  # 全入力。すべて scope: :in(C0 と完全に一致する。第1段の「範囲外」は、この単位で範囲内になった)。
  def corpus
    cases = []
    [tables, operands, flow, defers, blocks, decode_tables, with_source].each do |table|
      table.each { |name, (text, code)| cases << Case.new(name: name, text: text, code: code, scope: :in) }
    end
    cases
  end
end

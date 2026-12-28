# frozen_string_literal: true

require "json"

# Issue #81(SH3: Verifier の Luma 移植)の差分テストで使う入力。手書きのバイトコード(C0 の Verifier のテスト入力 test/unit/verifier_test.rb・
# verifier_structure_m4_test.rb・verifier_helpers.rb の形を流用)を .lbc に書き出し、C0 の `verify` と C1 の `verify` で比べる。
# 根拠: docs/spec/self_hosting.md 7節 SH3・8節、ADR 0004・0011(Verifier)、ADR 0096(verify の入口)。
# 期待する code(第2要素)は、C0 の出力をなぞるだけにしないよう手で固定している(nil は検証に合格)。
module DiffSh3VerifyInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、手書きバイトコードの表(データ)
  B = Luma::Bytecode
  # C0 の定数 UNIT(Luma::UNIT)。.lbc では {"type": "unit"}。
  UNIT = Luma::UNIT

  Case = Struct.new(:name, :text, :code, :scope, keyword_init: true)

  module_function

  def ins(opcode, operand = nil) = B::Instruction.new(opcode: opcode, operand: operand)

  def fn(entry, params: [], ret: :Int, locals: nil, name: "f")
    B::Function.new(name: name, params: params, return_type: ret, locals: locals || params.length, entry: entry)
  end

  TOP = -> { [ins(:CALL, [0, 0]), ins(:HALT)] }

  # 先頭は `CALL 0,0; HALT` の入口、関数0は2番目の命令から(test/verifier_helpers.rb と同じ形)。
  def program(body, functions: nil, constants: [1, true], top: TOP.call, top_locals: 0, spans: nil) # rubocop:disable Metrics/ParameterLists -- 表の部品
    code = top + body
    spans ||= Array.new(code.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    B::Program.new(instructions: code, constants: constants, spans: spans, functions: functions || [fn(top.length)],
                   top_locals: top_locals)
  end

  # 入口だけのプログラム(式モード。関数表なし)。
  def expression(code, constants: [1, 2])
    spans = Array.new(code.length) { |i| Luma::Span.new(source_id: 0, start_byte: i, end_byte: i + 1) }
    B::Program.new(instructions: code, constants: constants, spans: spans)
  end

  def dump(program, source: nil) = B::Serializer.dump(program, source: source)

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength, Layout/LineLength -- 以下の4つの表は、手書きバイトコードの並び(データ)

  # 合格するもの(`ok:` の1行)。範囲内の命令だけで、構造・流れの検査を通る境界を含む。
  def valid
    {
      "ok_const_return" => program([ins(:CONST, 0), ins(:RETURN)]),
      "ok_expression_mode" => expression([ins(:CONST, 0), ins(:CONST, 1), ins(:ADD), ins(:HALT)]),
      "ok_two_functions" => program([ins(:CONST, 0), ins(:CALL, [1, 1]), ins(:RETURN), ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                    functions: [fn(2), fn(5, params: [:Int], name: "g")]),
      "ok_branch_both_return" => program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:RETURN),
                                          ins(:CONST, 0), ins(:RETURN)]),
      "ok_branch_both_assign" => program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 7), ins(:CONST, 0), ins(:STORE_LOCAL, 0),
                                          ins(:JUMP, 9), ins(:CONST, 0), ins(:STORE_LOCAL, 0), ins(:LOAD_LOCAL, 0),
                                          ins(:RETURN)],
                                         functions: [fn(2, locals: 1)]),
      "ok_unreachable_code_is_not_flow_checked" => program([ins(:CONST, 0), ins(:RETURN), ins(:ADD), ins(:RETURN)]),
      "ok_infinite_loop_is_not_invalid" => program([ins(:JUMP, 2)]),
      "ok_unit_and_bool_equality" => program([ins(:CONST, 1), ins(:CONST, 1), ins(:EQ), ins(:RETURN)],
                                             functions: [fn(2, ret: :Bool)]),
      "ok_store_may_change_the_type_of_a_slot" => program([ins(:CONST, 0), ins(:STORE_LOCAL, 0), ins(:CONST, 1),
                                                           ins(:STORE_LOCAL, 0), ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                                          functions: [fn(2, ret: :Bool, locals: 1)]),
      "ok_neg_and_ordering" => program([ins(:CONST, 0), ins(:NEG), ins(:CONST, 0), ins(:LT), ins(:RETURN)],
                                       functions: [fn(2, ret: :Bool)]),
      "ok_top_locals" => program([ins(:CONST, 0), ins(:RETURN)],
                                 top: [ins(:CONST, 0), ins(:STORE_LOCAL, 1), ins(:CALL, [0, 0]), ins(:HALT)],
                                 top_locals: 2),
      "ok_function_name_with_quote_and_unicode" => program([ins(:CONST, 0), ins(:RETURN)],
                                                           functions: [fn(2, name: "f\"\u95A2\u6570")])
    }.transform_values { |p| [dump(p), nil] }
  end

  # 構造の検査(Structure)。到達可能性に関係なく全命令を見る。
  def structure
    ret = [ins(:CONST, 0), ins(:RETURN)]
    {
      "v001_unknown_opcode_top" => [dump(expression([ins(:BOGUS), ins(:HALT)])), "LUMA-V001"],
      "v001_unknown_opcode_in_function" => [dump(program([ins(:BOGUS), ins(:CONST, 0), ins(:RETURN)])), "LUMA-V001"],
      "v002_const_outside_constants" => [dump(expression([ins(:CONST, 2), ins(:HALT)])), "LUMA-V002"],
      "v002_const_without_operand" => [dump(expression([ins(:CONST), ins(:HALT)])), "LUMA-V002"],
      "v002_neg_takes_no_operand" => [dump(expression([ins(:CONST, 0), ins(:NEG, 0), ins(:HALT)])), "LUMA-V002"],
      "v002_add_with_pair_operand" => [dump(expression([ins(:CONST, 0), ins(:CONST, 0), ins(:ADD, [1, 2]),
                                                        ins(:HALT)])), "LUMA-V002"],
      "v002_local_slot_out_of_range" => [dump(program([ins(:LOAD_LOCAL, 1), ins(:RETURN)],
                                                      functions: [fn(2, locals: 1)])), "LUMA-V002"],
      "v002_store_without_slot" => [dump(program([ins(:CONST, 0), ins(:STORE_LOCAL), ins(:CONST, 0), ins(:RETURN)],
                                                 functions: [fn(2, locals: 1)])), "LUMA-V002"],
      "v002_call_unknown_function" => [dump(program(ret, top: [ins(:CALL, [3, 0]), ins(:HALT)])), "LUMA-V002"],
      "v002_call_integer_operand" => [dump(program(ret, top: [ins(:CALL, 0), ins(:HALT)])), "LUMA-V002"],
      "v002_call_without_operand" => [dump(program(ret, top: [ins(:CALL), ins(:HALT)])), "LUMA-V002"],
      "v002_const_with_pair_operand" => [dump(expression([ins(:CONST, [0, 1]), ins(:HALT)])), "LUMA-V002"],
      "v005_empty_code" => [dump(expression([])), "LUMA-V005"],
      "v005_top_without_halt" => [dump(expression([ins(:CONST, 0)])), "LUMA-V005"],
      "v005_code_after_halt" => [dump(expression([ins(:CONST, 0), ins(:HALT), ins(:HALT)])), "LUMA-V005"],
      "v007_jump_out_of_range" => [dump(program([ins(:JUMP, 99), *ret])), "LUMA-V007"],
      "v007_jump_without_operand" => [dump(program([ins(:JUMP), *ret])), "LUMA-V007"],
      "v007_jump_just_past_the_function" => [dump(program([ins(:JUMP, 5), *ret])), "LUMA-V007"],
      "v007_jump_into_top_level" => [dump(program([ins(:JUMP, 0), *ret])), "LUMA-V007"],
      "v007_jump_into_other_function" => [dump(program([*ret, ins(:JUMP, 2), *ret],
                                                       functions: [fn(2), fn(4, name: "g")])), "LUMA-V007"],
      "v007_conditional_jump_out_of_range" => [dump(program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 50), *ret])),
                                               "LUMA-V007"],
      "v010_call_argc_differs_from_arity" => [dump(program(ret, top: [ins(:CALL, [0, 1]), ins(:HALT)])), "LUMA-V010"],
      "v011_halt_in_function" => [dump(program([ins(:CONST, 0), ins(:HALT)])), "LUMA-V011"],
      "v011_return_in_top_level" => [dump(program(ret, top: [ins(:CONST, 0), ins(:RETURN)], functions: [fn(2)])),
                                     "LUMA-V011"],
      "v011_function_entry_is_first_instruction" => [dump(program(ret, functions: [fn(0)])), "LUMA-V011"],
      "v011_locals_fewer_than_params" => [dump(program(ret, functions: [fn(2, params: [:Int], locals: 0)])),
                                          "LUMA-V011"],
      "v011_unknown_return_type" => [dump(program(ret, functions: [fn(2, ret: :Float)])), "LUMA-V011"],
      "v011_unknown_bracketed_type" => [dump(program(ret, functions: [fn(2, ret: :"Foo[Int]")])), "LUMA-V011"],
      "v011_unknown_param_type" => [dump(program(ret, functions: [fn(2, params: [:Foo], locals: 1)])), "LUMA-V011"],
      "v011_entries_out_of_order" => [dump(program(ret + ret, functions: [fn(4), fn(2, name: "g")])), "LUMA-V011"],
      "v011_entries_equal" => [dump(program(ret, functions: [fn(2), fn(2, name: "q\"x")])), "LUMA-V011"]
    }
  end

  # 流れの検査(Flow)。スタックの高さと型、ローカルの初期化、分岐の合流、CALL・RETURN・HALT。
  def flow
    {
      "v003_add_underflow" => [dump(expression([ins(:CONST, 0), ins(:ADD), ins(:HALT)])), "LUMA-V003"],
      "v003_neg_underflow" => [dump(expression([ins(:NEG), ins(:HALT)])), "LUMA-V003"],
      "v003_branch_underflow" => [dump(program([ins(:JUMP_IF_FALSE, 4), ins(:CONST, 0), ins(:RETURN)])), "LUMA-V003"],
      "v003_call_underflow" => [dump(program([ins(:CALL, [1, 1]), ins(:RETURN), ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                             functions: [fn(2), fn(4, params: [:Int], name: "g")])), "LUMA-V003"],
      "v003_return_empty_stack" => [dump(program([ins(:RETURN)])), "LUMA-V003"],
      "v004_halt_empty_stack" => [dump(expression([ins(:HALT)])), "LUMA-V004"],
      "v004_halt_two_values" => [dump(expression([ins(:CONST, 0), ins(:CONST, 1), ins(:HALT)])), "LUMA-V004"],
      "v005_function_falls_off_the_end" => [dump(program([ins(:CONST, 0)])), "LUMA-V005"],
      "v005_branch_falls_off_the_end" => [dump(program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0),
                                                        ins(:RETURN), ins(:CONST, 0)])), "LUMA-V005"],
      "v008_merge_stack_height" => [dump(program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:JUMP, 6),
                                                  ins(:RETURN)])), "LUMA-V008"],
      "v008_merge_stack_type" => [dump(program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0), ins(:JUMP, 7),
                                                ins(:CONST, 1), ins(:RETURN)])), "LUMA-V008"],
      "v009_read_before_assign" => [dump(program([ins(:LOAD_LOCAL, 0), ins(:RETURN)], functions: [fn(2, locals: 1)])),
                                    "LUMA-V009"],
      "v009_assigned_on_one_branch_only" => [dump(program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 6), ins(:CONST, 0),
                                                           ins(:STORE_LOCAL, 0), ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                                          functions: [fn(2, locals: 1)])), "LUMA-V009"],
      "v009_top_level_local" => [dump(program([ins(:CONST, 0), ins(:RETURN)],
                                              top: [ins(:LOAD_LOCAL, 0), ins(:POP), ins(:CALL, [0, 0]), ins(:HALT)],
                                              top_locals: 1)), "LUMA-V009"],
      # 合流の順序に依存しない: 代入済みの経路が先に着き、未代入の経路が後から着く(合流で未代入になる)。
      "v009_assigned_path_merges_first" => [dump(program([ins(:CONST, 1), ins(:JUMP_IF_FALSE, 7), ins(:CONST, 0),
                                                          ins(:STORE_LOCAL, 0), ins(:JUMP, 8), ins(:JUMP, 8),
                                                          ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                                         functions: [fn(2, locals: 1)])), "LUMA-V009"],
      "v012_add_bool" => [dump(expression([ins(:CONST, 0), ins(:CONST, 1), ins(:ADD), ins(:HALT)], constants: [1, true])),
                          "LUMA-V012"],
      "v012_neg_bool" => [dump(expression([ins(:CONST, 1), ins(:NEG), ins(:HALT)], constants: [1, true])), "LUMA-V012"],
      "v012_eq_int_with_bool" => [dump(expression([ins(:CONST, 0), ins(:CONST, 1), ins(:EQ), ins(:HALT)],
                                                  constants: [1, true])), "LUMA-V012"],
      "v012_eq_unit" => [dump(expression([ins(:CONST, 0), ins(:CONST, 0), ins(:NE), ins(:HALT)], constants: [UNIT])),
                         "LUMA-V012"],
      "v012_branch_condition_int" => [dump(program([ins(:CONST, 0), ins(:JUMP_IF_FALSE, 5), ins(:CONST, 0), ins(:RETURN),
                                                    ins(:CONST, 0), ins(:RETURN)])), "LUMA-V012"],
      "v012_return_type_differs" => [dump(program([ins(:CONST, 0), ins(:RETURN)], functions: [fn(2, ret: :Bool)])),
                                     "LUMA-V012"],
      "v012_argument_type_differs" => [dump(program([ins(:CONST, 1), ins(:CALL, [1, 1]), ins(:RETURN),
                                                     ins(:LOAD_LOCAL, 0), ins(:RETURN)],
                                                    functions: [fn(2), fn(5, params: [:Int], name: "g")])),
                                       "LUMA-V012"],
      # 構造の違反は、流れの違反より先に出る(Structure が先に全体を見る)。V003 の命令が先でも V002 が勝つ。
      "order_structure_before_flow" => [dump(program([ins(:ADD), ins(:CONST, 9), ins(:RETURN)])), "LUMA-V002"],
      # 領域は入口コード、関数0、関数1の順。最初の違反だけを報告する。
      "order_first_region_first" => [dump(program([ins(:ADD), ins(:RETURN), ins(:CONST, 1), ins(:NEG), ins(:RETURN)],
                                                  functions: [fn(2), fn(4, name: "g")])), "LUMA-V003"]
    }
  end

  # 埋め込みソースつき(診断に 行:列 が付く。列はUnicodeスカラー値単位、span はUTF-8のバイト位置)。
  def with_source
    text = "x = 1 + true\ny = \u3042\u3044 + 1\n"
    path = "p.lm"
    source = Luma::SourceFile.new(path: path, text: text)
    spans = [0, 4, 8, 12, 13, 17].map { |s| Luma::Span.new(source_id: 0, start_byte: s, end_byte: s + 1) }
    code = [ins(:CONST, 0), ins(:CONST, 1), ins(:ADD), ins(:RETURN)]
    top = [ins(:CALL, [0, 0]), ins(:HALT)]
    bad = program(code, constants: [1, true], top: top, spans: spans)
    {
      "src_v012_add_bool_with_position" => [dump(bad, source: source), "LUMA-V012"],
      "src_v012_multibyte_column" => [dump(program(code, constants: [1, true], top: top,
                                                         spans: [0, 0, 0, 16, 20, 24].map do |s|
                                                           Luma::Span.new(source_id: 0, start_byte: s, end_byte: s + 1)
                                                         end), source: source), "LUMA-V012"],
      "src_v007_with_position" => [dump(program([ins(:JUMP, 99), ins(:CONST, 0), ins(:RETURN)], spans: spans[0, 5]),
                                        source: source), "LUMA-V007"],
      "src_ok" => [dump(program([ins(:CONST, 0), ins(:RETURN)], spans: spans[0, 4]), source: source), nil],
      "src_no_span_for_instruction" => [dump(program([ins(:ADD), ins(:RETURN)],
                                                     spans: [nil, nil, nil, nil]), source: source), "LUMA-V003"]
    }
  end

  def base_document = JSON.parse(dump(program([ins(:CONST, 0), ins(:RETURN)])))

  def altered
    doc = base_document
    yield doc
    JSON.generate(doc)
  end

  # 読込みの検査(LUMA-B002〜B004)。形の不正は Verifier の前に拒否される。B001(JSON でない)は文言が Ruby の json に依存するので別。
  def decode
    {
      "b002_not_an_object" => ["[]", "LUMA-B002"],
      "b002_nesting_of_sixteen_is_allowed" => ["#{'[' * 16}#{']' * 16}", "LUMA-B002"],
      "b002_wrong_format_marker" => [altered { |d| d["format"] = "other" }, "LUMA-B002"],
      "b002_version_missing" => [altered { |d| d.delete("format_version") }, "LUMA-B002"],
      "b002_version_is_a_string" => [altered { |d| d["format_version"] = "1" }, "LUMA-B002"],
      "b003_unsupported_version" => [altered { |d| d["format_version"] = 2 }, "LUMA-B003"],
      "b004_instructions_not_array" => [altered { |d| d["instructions"] = {} }, "LUMA-B004"],
      "b004_instruction_not_object" => [altered { |d| d["instructions"][0] = 5 }, "LUMA-B004"],
      "b004_op_lowercase_single_letter" => [altered { |d| d["instructions"][0]["op"] = "c" }, "LUMA-B004"],
      "b004_op_lowercase" => [altered { |d| d["instructions"][0]["op"] = "const" }, "LUMA-B004"],
      "b004_operand_float" => [altered { |d| d["instructions"][0]["operand"] = 1.5 }, "LUMA-B004"],
      "b004_operand_bool" => [altered { |d| d["instructions"][0]["operand"] = true }, "LUMA-B004"],
      "b004_span_key_missing" => [altered { |d| d["instructions"][0].delete("span") }, "LUMA-B004"],
      "b004_span_end_before_start" => [altered { |d| d["instructions"][0]["span"]["start_byte"] = 5 }, "LUMA-B004"],
      "b004_constant_unknown_type_nil" => [altered { |d| d["constants"][0] = {} }, "LUMA-B004"],
      "b004_constant_unknown_type_string" => [altered { |d| d["constants"][0] = { "type" => "float\n\"x\"" } },
                                              "LUMA-B004"],
      "b004_constant_unknown_type_array" => [altered { |d| d["constants"][0] = { "type" => [1, "a", nil] } },
                                             "LUMA-B004"],
      "b004_constant_int_not_string" => [altered { |d| d["constants"][0] = { "type" => "int", "value" => 1 } },
                                         "LUMA-B004"],
      "b004_constant_int_minus_zero" => [altered { |d| d["constants"][0] = { "type" => "int", "value" => "-0" } },
                                         "LUMA-B004"],
      "b004_constant_bool_string" => [altered { |d| d["constants"][0] = { "type" => "bool", "value" => "true" } },
                                      "LUMA-B004"],
      "b004_functions_missing" => [altered { |d| d.delete("functions") }, "LUMA-B004"],
      "b004_function_params_not_strings" => [altered { |d| d["functions"][0]["params"] = [1] }, "LUMA-B004"],
      "b004_type_name_too_long" => [altered { |d| d["functions"][0]["return_type"] = "T" * 129 }, "LUMA-B004"],
      "b004_constant_unknown_type_long" => [altered { |d| d["constants"][0] = { "type" => "k" * 60 } }, "LUMA-B004"],
      "b004_type_name_not_identifier" => [altered { |d| d["functions"][0]["return_type"] = "1Int" }, "LUMA-B004"],
      "b004_function_entry_float" => [altered { |d| d["functions"][0]["entry"] = 2.0 }, "LUMA-B004"],
      "b004_top_locals_missing" => [altered { |d| d.delete("top_locals") }, "LUMA-B004"],
      "b004_source_text_not_string" => [altered { |d| d["source"] = { "path" => "p.lm", "text" => 1 } }, "LUMA-B004"],
      "b004_instructions_error_wins_over_constants" => [altered do |d|
        d["instructions"][0]["op"] = 5
        d["constants"] = 1
      end, "LUMA-B004"],
      "b004_big_integers_in_operands_are_integers" => [altered { |d| d["instructions"][0]["operand"] = 10**40 }, "LUMA-V002"]
    }
  end

  # 読込みの検査のうち、メッセージが Ruby の json の版に依存する(B001: JSON として読めない)。code・stdout・終了コードだけを比べる。
  def not_json
    {
      "b001_garbage" => "garbage",
      "b001_empty" => "",
      "b001_truncated" => dump(program([ins(:CONST, 0), ins(:RETURN)]))[0, 40],
      "b001_trailing_comma" => "{\"format\": \"luma-bytecode\",}",
      "b001_single_quotes" => "{'a': 1}",
      "b001_nan" => "{\"format_version\": NaN}",
      "b001_too_deep" => "#{'[' * 17}1#{']' * 17}",
      "b001_invalid_utf8" => "{\"format\": \"\xFF\"}".b
    }
  end

  # 第1段(ADR 0096)では C1 が「未対応」と表示して非0で終わった入力(文字列定数・構造体表・配列型表・範囲外の命令・範囲外の型)。
  # 完全な検証(ADR 0108)で範囲内になり、C0 と完全に一致する。期待する code は手で固定(nil は合格)。
  def formerly_out_of_scope
    string_const = JSON.parse(dump(program([ins(:CONST, 0), ins(:RETURN)])))
    string_const["constants"] = [{ "type" => "string", "value" => "x" }]
    struct_table = base_document.merge("structs" => [{ "name" => "P", "fields" => [{ "name" => "x", "type" => "Int" }] }])
    {
      # 戻り値が String で、関数の戻り型 Int と合わない。
      "out_string_constant" => [JSON.generate(string_const), "LUMA-V012"],
      "out_struct_table" => [JSON.generate(struct_table), nil],
      "out_array_type_table" => [JSON.generate(base_document.merge("array_types" => ["Array[Int]"])), nil],
      "out_concat_opcode" => [dump(program([ins(:CONST, 0), ins(:CONCAT, 1), ins(:RETURN)])), "LUMA-V012"],
      "out_new_array_opcode" => [dump(program([ins(:NEW_ARRAY, [0, 0]), ins(:RETURN)])), "LUMA-V002"],
      # 入口の `CALL 0,0` の引数の個数が、関数の引数の個数(1)と合わない。
      "out_string_param_type" => [dump(program([ins(:CONST, 0), ins(:RETURN)], functions: [fn(2, params: [:String], locals: 1)])),
                                  "LUMA-V010"],
      "out_array_return_type" => [dump(program([ins(:CONST, 0), ins(:RETURN)], functions: [fn(2, ret: :"Array[Int]")])), "LUMA-V012"]
    }
  end

  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength, Layout/LineLength

  # 全入力(すべて scope: :in。C0 と完全に一致する。第1段の範囲外は、完全な検証で範囲内になった。ADR 0108)。
  def corpus
    cases = []
    [valid, structure, flow, with_source, decode].each do |table|
      table.each { |name, (text, code)| cases << Case.new(name: name, text: text, code: code, scope: :in) }
    end
    not_json.each { |name, text| cases << Case.new(name: name, text: text, code: "LUMA-B001", scope: :in) }
    formerly_out_of_scope.each do |name, (text, code)|
      cases << Case.new(name: name, text: text, code: code, scope: :in)
    end
    cases
  end
end

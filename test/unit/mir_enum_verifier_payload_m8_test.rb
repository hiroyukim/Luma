# frozen_string_literal: true

require "m8_enum_ir_helpers"

# Issue #34 受け入れ条件2(列挙型命令の型検証: M016 コンストラクタ・payloadの不一致、R004)。
# 根拠: ADR 0039 第3節(M016)、ADR 0018(別の変種の読み出しはtrap R004)。
class MIREnumVerifierPayloadM8Test < Minitest::Test
  include SSAVerifierHelpers
  include M8EnumIRHelpers

  def test_new_variant_payload_of_the_wrong_type_is_m016
    prog = program([block(0, [const(0, type: @bool, value: true), new_variant(1, 0, [0])], ret(0))])
    assert_equal "LUMA-M016", code_of(prog)
  end

  def test_new_variant_with_too_few_or_too_many_payloads_is_m016
    assert_equal "LUMA-M016", code_of(program([block(0, [const(0), new_variant(1, 1, [0])], ret(0))]))
    assert_equal "LUMA-M016", code_of(program([block(0, [const(0), new_variant(1, 2, [0])], ret(0))]))
    assert_equal "LUMA-M016", code_of(program([block(0, [const(0), new_variant(1, 0, [0, 0])], ret(0))]))
  end

  def test_variant_index_out_of_range_or_mismatched_name_is_m016
    assert_equal "LUMA-M016", code_of(program([block(0, [new_variant(0, 3, [])], ret(0))]))
    assert_equal "LUMA-M016", code_of(program([block(0, [new_variant(0, -1, [])], ret(0))]))
    assert_equal "LUMA-M016", code_of(program([block(0, [new_variant(0, 2, []).with(constructor: "Rect")], ret(0))]))
  end

  def test_is_variant_with_a_bad_variant_is_m016
    base = [new_variant(0, 2, [])]
    assert_equal "LUMA-M016", code_of(program([block(0, base + [variant_test(1, 0, 5)], ret(0))]))
    assert_equal "LUMA-M016",
                 code_of(program([block(0, base + [variant_test(1, 0, 0).with(constructor: "Rect")], ret(0))]))
  end

  def test_is_variant_result_must_be_bool_m008
    prog = program([block(0, [new_variant(0, 2, []), variant_test(1, 0, 0, type: @int)], ret(1))])
    assert_equal "LUMA-M008", code_of(prog)
  end

  def test_variant_field_index_out_of_range_is_m016
    base = [const(0), new_variant(1, 0, [0])]
    assert_equal "LUMA-M016", code_of(program([block(0, base + [variant_field(2, 1, 0, 1)], ret(2))]))
    assert_equal "LUMA-M016", code_of(program([block(0, base + [variant_field(2, 1, 0, -1)], ret(2))]))
    assert_equal "LUMA-M016", code_of(program([block(0, base + [variant_field(2, 1, 2, 0)], ret(2))]))
  end

  def test_variant_field_result_must_be_the_payload_type_m016
    base = [const(0), new_variant(1, 0, [0])]
    assert_equal "LUMA-M016", code_of(program([block(0, base + [variant_field(2, 1, 0, 0, type: @bool)], ret(0))]))
  end

  def test_variant_field_of_a_string_payload_has_a_ref_type
    base = [new_string(0), new_variant(1, 0, [0], type: @msg).with(constructor: "Text")]
    measure = M::StrMeasure.new(dest: value(3), type: @int, op: :bytesize, source: value(2), span: @span)
    ok = program([block(0, base + [variant_field(2, 1, 0, 0, type: @str).with(constructor: "Text"), measure], ret(3))])
    assert_same ok, M::Verifier.new.verify(ok)
    wrong = program([block(0, base + [variant_field(2, 1, 0, 0, type: @int).with(constructor: "Text")], ret(2))])
    assert_equal "LUMA-M016", code_of(wrong)
  end

  def test_array_push_of_an_enum_into_an_int_array_is_m014
    arr = @types.id_of(:"Array[Int]")
    new_array = M::NewArray.new(dest: value(2), type: arr, elements: [], span: @span)
    push = M::ArrayPush.new(dest: value(3), type: @unit, array: value(2), value: value(1), span: @span)
    prog = program([block(0, [const(0), new_variant(1, 0, [0]), new_array, push], ret(0))])
    assert_equal "LUMA-M014", code_of(prog)
  end

  # 別の変種の中身を読む VariantField は、検証に通るが(変種までは証明できない)、実行時に R004 でtrapする(VMの GET_VARIANT_FIELD と
  # 同じcode・メッセージ・Span)。コンパイラは判定の後にだけ置くので、手書きのMIRでだけ起きる。
  def test_variant_field_on_another_variant_traps_r004_on_both_interpreter_and_vm
    prog = program([block(0, [new_variant(0, 2, []), variant_field(1, 0, 0, 0)], ret(1))])
    assert_same prog, M::Verifier.new.verify(prog)
    interp = Luma::MIR::Interpreter.new.run(prog)
    vm = run_vm_of(prog)
    assert_equal "LUMA-R004", interp.trap.code
    assert_equal interp.trap, vm.trap
    assert_equal [@span.start_byte, @span.end_byte], bytes_of(interp.trap.primary_span)
  end
end

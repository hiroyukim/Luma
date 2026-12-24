# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 対象言語のソースを単引用符のRuby文字列で書くため

require "minitest/autorun" unless defined?(Minitest::Test)
require "m4_helpers"
require "verifier_helpers"

# Issue #14 受け入れ条件1・4: コード生成、VM命令、Verifier拡張(String/Bytes)。
# 根拠: compiler_blueprint 3.4、3.6、5節(Verifier)、ADR 0012。
class StringVMM5Test < Minitest::Test
  include M4Helpers
  include VerifierM4Helpers

  # --- コード生成: 補間は左から右に評価し、非String部分にTO_Sを挟み、CONCAT nで連結する(3.6)
  def test_codegen_for_interpolation
    assert_equal %i[CONST CONST TO_S CONST CONCAT HALT], opcodes('"a#{1}b"')
  end

  def test_codegen_concat_operand_is_part_count
    prog = compile('"a#{1}b#{true}"')
    concat = prog.instructions.find { |i| i.opcode == :CONCAT }
    assert_equal 4, concat.operand
  end

  def test_codegen_string_part_needs_no_to_s
    assert_equal %i[CONST CONST CONCAT HALT], opcodes('"#{"x"}y"')
  end

  def test_codegen_plain_literal_is_one_const
    assert_equal %i[CONST HALT], opcodes('"hi"')
  end

  def test_codegen_builtin_calls_are_instructions
    assert_equal %i[CONST STR_BYTESIZE HALT], opcodes('bytesize("a")')
    assert_equal %i[CONST STR_SCALARS HALT], opcodes('scalar_count("a")')
    assert_equal %i[CONST STR_TO_BYTES BYTES_SIZE HALT], opcodes('byte_length(to_bytes("a"))')
  end

  def test_string_constants_are_shared
    assert_equal 1, compile('"a#{"a"}"').constants.count("a")
  end

  # --- VM: 値(3.4 バイト長とUnicodeスカラー値数の区別)
  def test_vm_values
    {
      '"hi"' => "hi",
      '"a#{1 + 2}b"' => "a3b",
      '"#{true}/#{false}/#{()}"' => "true/false/()",
      '"#{1}#{2}#{3}"' => "123",
      '"line\\n\\ttab"' => "line\n\ttab",
      'bytesize("héllo")' => 6,
      'scalar_count("héllo")' => 5,
      'bytesize("あ😀")' => 7,
      'scalar_count("あ😀")' => 2,
      'bytesize("")' => 0,
      "scalar_count(\"e\u0301\")" => 2, # 結合文字は2スカラー値(表示上の1文字とは数えない)
      'byte_length(to_bytes("あ"))' => 3,
      'bytesize("a#{"あ"}")' => 4
    }.each { |text, expected| assert_equal expected, run_vm(text).value, text }
  end

  def test_vm_to_bytes_value_is_binary_not_string
    value = run_vm('to_bytes("あ")').value
    assert_equal Encoding::BINARY, value.encoding
    assert_equal "\xE3\x81\x82".b, value
  end

  def test_vm_result_string_is_frozen_utf8
    value = run_vm('"a#{1}"').value
    assert_equal Encoding::UTF_8, value.encoding
  end

  def test_vm_trap_in_interpolation_has_division_span
    result = run_vm('"x#{1 / 0}"')
    assert_equal "LUMA-R001", result.trap.code
    assert_equal [4, 9], [result.trap.primary_span.start_byte, result.trap.primary_span.end_byte]
  end

  def test_vm_trace_shows_concat
    out = StringIO.new
    run_vm('"a#{1}"', trace: out)
    assert_includes out.string, "CONCAT 2"
    assert_includes out.string, "[a1]"
  end
end

# rubocop:enable Lint/InterpolationCheck

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "bytes_builtins_helpers"

# Issue #53 受け入れ条件: 値とtrapの一致(参照評価器・VM・--gc-stress のVM)。根拠: ADR 0057 決定1、ADR 0062。
class BytesBuiltinsTest < Minitest::Test
  include BytesBuiltinsHelpers

  BytesBuiltinsValues::VALUES.each do |name, (text, expected)|
    define_method("test_value_agrees_#{slug(name)}") do
      all_three(text).each do |result|
        refute result.trapped?, name
        assert_equal expected, result.value, name
      end
    end
  end

  BytesBuiltinsTraps::TRAPS.each do |name, (text, code, snippet)|
    define_method("test_trap_agrees_#{slug(name)}") do
      ref, vm, stress = all_three(text)
      assert ref.trapped?, name
      assert_equal code, ref.trap.code, name
      assert_equal snippet, text_at(text, ref.trap), name
      assert_equal ref.trap, vm.trap
      assert_equal ref.trap, stress.trap
    end
  end

  # Bytes の結果は中身が見え(byte_array)、String の結果は String として使える(bytesize・scalar_count)。
  def test_bytes_and_string_results_keep_their_kind_and_content
    text = <<~LUMA
      def main: Int
        c = bytes_concat(bytes_slice(to_bytes("xあy"), 1, 3), bytes_from_array([255]))
        ys = byte_array(c)
        case string_from_utf8(bytes_slice(c, 0, 3))
        in Some(s)
          (ys[0] * 1000000) + (ys[3] * 1000) + (bytesize(s) * 10) + scalar_count(s)
        in None
          0 - 1
        end
      end
    LUMA
    all_three(text).each { |result| assert_equal 227_255_031, result.value }
  end

  # 引数の配列は呼出し時点の内容でコピーされる(Bytes は不変)。
  def test_from_array_copies_the_array_at_the_call
    text = main_of("xs = [1, 2, 3]\nb = bytes_from_array(xs)\nxs.push(4)\nxs.set(0, 9)\n" \
                   "(byte_length(b) * 100) + (bytes_get(b, 0) * 10) + bytes_get(b, 2)")
    all_three(text).each { |result| assert_equal 313, result.value }
  end

  # 固定seedのランダム入力: 3つが一致し、Rubyの判定(オラクル)とも一致する。
  def test_seeded_random_utf8_inputs_agree_with_the_ruby_oracle
    [1, 2, 3, 7, 42, 99, 2026].each do |seed|
      expected = BytesBuiltinsPrograms.expected_total(seed)
      all_three(BytesBuiltinsPrograms.random_program(seed)).each do |result|
        assert_equal expected, result.value, "seed #{seed}"
      end
    end
  end

  # 0〜255のすべての1バイトと、先頭バイトと継続バイトの境界の組合せで、判定がRubyと一致する(境界の網羅)。
  def test_every_single_byte_and_boundary_pair_is_decided_like_ruby
    pairs = [192, 193, 194, 223, 224, 237, 239, 240, 244, 245].product([0, 127, 128, 159, 160, 191, 192])
    cases = (0..255).map { |byte| [byte] } + pairs
    body = cases.map { |bytes| "  total = total + #{BytesBuiltinsValues.decode(*bytes)}\n" }.join
    text = "#{BytesBuiltinsPrograms::DECODE}def main: Int\n  total = 0\n#{body}  total\nend\n"
    expected = cases.sum { |bytes| BytesBuiltinsPrograms.decoded(bytes) }
    all_three(text).each { |result| assert_equal expected, result.value }
  end
end

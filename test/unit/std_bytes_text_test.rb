# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"
require "std_bytes_text_programs"
require "std_text_decode_programs"
require "std_text_position_programs"

# Issue #54: Std::Bytes と Std::Text(Luma製)。根拠: ADR 0057 決定2・3、ADR 0063、設計書3節(Spanはバイト位置、
# 表示は1始まりの行・Unicodeスカラー値単位の列)。参照評価器とVMの値・trapが一致することを検査する。
class StdBytesTextTest < Minitest::Test
  include StdlibPrograms

  P = StdBytesTextPrograms

  def self.slug(name) = name.gsub(/\W+/, "_")

  TABLES = { "bytes" => P::BYTES, "decode" => StdTextDecodePrograms::DECODE,
             "position" => StdTextPositionPrograms::POSITION, "parse_int" => StdTextPositionPrograms::PARSE_INT }.freeze

  TABLES.each do |group, table|
    table.each do |name, (text, expected)|
      define_method("test_#{group}_#{slug(name)}") do
        ref, vm = run_both_with_host(text)
        [ref, vm].each do |outcome|
          refute outcome.result.trapped?, name
          assert_equal expected, outcome.result.value, name
        end
      end
    end
  end

  P::TRAPS.each do |name, (text, code)|
    define_method("test_trap_#{slug(name)}") do
      ref, vm = run_both_with_host(text)
      assert ref.result.trapped?, name
      assert_equal code, ref.result.trap.code, name
      assert_equal ref.result.trap, vm.result.trap, name
    end
  end

  # 位置変換の差分テスト: C0(RubyのLexerが使う SourceFile#location)と、全バイト位置で一致する。
  # 文字の途中の位置は C0 では定義されない(scrubされる)ので、Lumaは "none"(None)を返す。
  PIECES = ["a", "z", "\n", "\r\n", "é", "ß", "あ", "世", "😀", "\u{10FFFF}", "\u07FF", "\u0800", " "].freeze

  def random_texts(seed, count)
    rng = Random.new(seed)
    Array.new(count) { Array.new(rng.rand(0..10)) { PIECES.sample(random: rng) }.join }
  end

  LOCATION_LOOP = <<~LUMA
    i = 0
    b = TEXT
    while i <= Std::Bytes.length(b)
      case Std::Text.line_column(b, i)
      in Some(p)
        puts("\#{p.line}:\#{p.column}")
      in None
        puts("none")
      end
      i = i + 1
    end
    0
  LUMA

  def location_program(text)
    "require \"std/io\"\n#{P.main(LOCATION_LOOP.sub('TEXT', P.utf8(text)))}"
  end

  def c0_expected(text)
    source = Luma::SourceFile.new(path: "t", text: text)
    boundaries = text.each_char.with_object([0]) { |c, acc| acc << (acc.last + c.bytesize) }
    (0..text.bytesize).map do |i|
      next "none" unless boundaries.include?(i)

      loc = source.location(i)
      "#{loc.line}:#{loc.column}"
    end
  end

  def test_line_column_agrees_with_the_c0_source_file_on_seeded_random_text
    (random_texts(54, 24) + ["", "\n", "\r\n\r\n", "あ\nい\r\nう"]).each do |text|
      ref, vm = run_both_with_host(location_program(text))
      expected = c0_expected(text).map { |l| "#{l}\n" }.join
      assert_equal expected, ref.stdout, text.inspect
      assert_equal expected, vm.stdout, text.inspect
    end
  end

  # decode_scalar の差分テスト: 固定seedのランダムなバイト列で、Rubyの valid_encoding? と復号結果が一致する。
  # Rubyが返す期待値: 先頭から最長の正しい接頭辞の最初の1文字(value*10+width)。無ければ -1。
  def ruby_decode(bytes)
    (1..bytes.size).each do |n|
      str = bytes.first(n).pack("C*").force_encoding(Encoding::UTF_8)
      return (str[0].ord * 10) + str[0].bytesize if str.valid_encoding?
    end
    -1
  end

  def test_decode_scalar_agrees_with_ruby_on_seeded_random_bytes
    rng = Random.new(54)
    leads = [0x41, 0x7F, 0x80, 0xBF, 0xC0, 0xC2, 0xDF, 0xE0, 0xE1, 0xED, 0xEF, 0xF0, 0xF1, 0xF4, 0xF5, 0xFF]
    conts = [0x00, 0x80, 0x8F, 0x90, 0x9F, 0xA0, 0xBF, 0xC0]
    40.times do
      bytes = [leads.sample(random: rng)] + Array.new(rng.rand(0..3)) { conts.sample(random: rng) }
      expected = ruby_decode(bytes)
      ref, vm = run_both_with_host(P.main("dec(#{P.bytes(*bytes)}, 0)"))
      assert_equal [expected, expected], [ref.result.value, vm.result.value], bytes.inspect
    end
  end

  def test_require_std_bytes_and_text_load_from_the_standard_root
    ref, vm = run_both_with_host(P.main("Std::Bytes.length(to_bytes(\"x\"))"))
    assert_equal [1, 1], [ref.result.value, vm.result.value]
  end
end

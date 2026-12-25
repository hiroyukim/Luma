# frozen_string_literal: true

require "std_bytes_text_programs"

# Issue #54 の decode_scalar のプログラム集(ADR 0057 決定2、ADR 0063)。
module StdTextDecodePrograms
  P = StdBytesTextPrograms

  # 決定2: decode_scalar(値と幅。不正な列は拒否)。value*10+width、拒否は -1。
  def self.dec(str_or_bytes, pos = 0)
    bytes = str_or_bytes.is_a?(String) ? str_or_bytes.bytes : str_or_bytes
    P.main("dec(#{P.bytes(*bytes)}, #{pos})")
  end

  DECODE = {
    "ascii" => [dec("a"), (97 * 10) + 1],
    "U+007F (last 1-byte)" => [dec("\u007F"), (0x7F * 10) + 1],
    "U+0080 (first 2-byte)" => [dec("\u0080"), (0x80 * 10) + 2],
    "U+00E9" => [dec("é"), (0xE9 * 10) + 2],
    "U+07FF (last 2-byte)" => [dec("\u07FF"), (0x7FF * 10) + 2],
    "U+0800 (first 3-byte)" => [dec("\u0800"), (0x800 * 10) + 3],
    "U+3042" => [dec("あ"), (0x3042 * 10) + 3],
    "U+FFFF (last 3-byte)" => [dec("\uFFFF"), (0xFFFF * 10) + 3],
    "U+D7FF (before surrogates)" => [dec("\uD7FF"), (0xD7FF * 10) + 3],
    "U+E000 (after surrogates)" => [dec("\uE000"), (0xE000 * 10) + 3],
    "U+10000 (first 4-byte)" => [dec("\u{10000}"), (0x10000 * 10) + 4],
    "U+1F600" => [dec("😀"), (0x1F600 * 10) + 4],
    "U+10FFFF (last scalar)" => [dec("\u{10FFFF}"), (0x10FFFF * 10) + 4],
    "decodes at a position" => [dec("aあb", 1), (0x3042 * 10) + 3],
    "decodes after multibyte" => [dec("aあb", 4), (98 * 10) + 1],
    "reads only its own scalar (trailing bytes ignored)" => [dec([0xC3, 0xA9, 0xFF]), (0xE9 * 10) + 2],
    "rejects overlong 2-byte (C0 AF)" => [dec([0xC0, 0xAF]), -1],
    "rejects overlong 2-byte (C1 BF)" => [dec([0xC1, 0xBF]), -1],
    "rejects overlong 3-byte (E0 80 80)" => [dec([0xE0, 0x80, 0x80]), -1],
    "rejects overlong 3-byte (E0 9F BF)" => [dec([0xE0, 0x9F, 0xBF]), -1],
    "rejects overlong 4-byte (F0 80 80 80)" => [dec([0xF0, 0x80, 0x80, 0x80]), -1],
    "rejects overlong 4-byte (F0 8F BF BF)" => [dec([0xF0, 0x8F, 0xBF, 0xBF]), -1],
    "rejects surrogate U+D800 (ED A0 80)" => [dec([0xED, 0xA0, 0x80]), -1],
    "rejects surrogate U+DFFF (ED BF BF)" => [dec([0xED, 0xBF, 0xBF]), -1],
    "rejects above U+10FFFF (F4 90 80 80)" => [dec([0xF4, 0x90, 0x80, 0x80]), -1],
    "rejects F5 lead" => [dec([0xF5, 0x80, 0x80, 0x80]), -1],
    "rejects FF" => [dec([0xFF]), -1],
    "rejects a lone continuation byte" => [dec([0x80]), -1],
    "rejects a truncated 2-byte" => [dec([0xC3]), -1],
    "rejects a truncated 3-byte" => [dec([0xE3, 0x81]), -1],
    "rejects a truncated 4-byte" => [dec([0xF0, 0x9F, 0x98]), -1],
    "rejects a bad continuation" => [dec([0xE3, 0x41, 0x82]), -1],
    "rejects a bad last continuation" => [dec([0xF0, 0x9F, 0x98, 0x41]), -1],
    "rejects position at the length" => [dec("a", 1), -1],
    "rejects a negative position" => [dec("a", -1), -1],
    "rejects position beyond the length" => [dec("a", 5), -1],
    "rejects any position of an empty value" => [P.main("dec(empty(), 0)"), -1]
  }.freeze
end

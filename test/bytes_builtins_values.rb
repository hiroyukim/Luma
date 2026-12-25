# frozen_string_literal: true

require "bytes_builtins_programs"

# Issue #53 の値のプログラム集: 名前 => [ソース, 期待する値]。期待値はADR 0057の規則から手で導いた(実装の出力ではない)。
module BytesBuiltinsValues
  P = BytesBuiltinsPrograms
  D = P::DECODE

  def self.decode(*bytes) = "decode(bytes_from_array([#{bytes.join(', ')}]))"

  GET = {
    "get returns a byte" => [P.main('bytes_get(to_bytes("abc"), 1)'), 98],
    "get first and last" => [P.main("b = to_bytes(\"abc\")\n(bytes_get(b, 0) * 1000) + bytes_get(b, 2)"), 97_099],
    "get of a multibyte string is a UTF-8 byte" => [
      P.main("b = to_bytes(\"あ\")\n(bytes_get(b, 0) * 1000000) + (bytes_get(b, 1) * 1000) + bytes_get(b, 2)"),
      227_129_130
    ],
    "get covers 0 and 255" => [
      P.main("b = bytes_from_array([255, 0])\n(bytes_get(b, 0) * 1000) + bytes_get(b, 1)"), 255_000
    ]
  }.freeze

  SLICE = {
    "slice copies start and length" => [
      P.main("s = bytes_slice(to_bytes(\"hello\"), 1, 3)\n(byte_length(s) * 1000) + bytes_get(s, 0)"), 3101
    ],
    "slice of length zero at the end is allowed" => [
      P.main("b = to_bytes(\"abc\")\nbyte_length(bytes_slice(b, 3, 0)) + byte_length(bytes_slice(b, 0, 0))"), 0
    ],
    "slice of the whole value" => [
      P.main("b = to_bytes(\"abc\")\ns = bytes_slice(b, 0, 3)\n(byte_length(s) * 1000) + bytes_get(s, 2)"), 3099
    ],
    "slice of an empty value" => ["#{P::EMPTY}#{P.main('byte_length(bytes_slice(empty(), 0, 0))')}", 0],
    "slice is independent of the source (bytes are immutable)" => [
      P.main("b = to_bytes(\"abc\")\ns = bytes_slice(b, 1, 2)\n" \
             "(byte_length(b) * 100) + (byte_length(s) * 10) + bytes_get(b, 0)"),
      417
    ]
  }.freeze

  BUILD = {
    "concat joins left then right" => [
      P.main("c = bytes_concat(to_bytes(\"ab\"), to_bytes(\"cde\"))\n" \
             "(byte_length(c) * 1000) + (bytes_get(c, 1) * 10) + bytes_get(c, 2) - bytes_get(c, 4)"), 5978
    ],
    "concat with an empty value" => [
      P::EMPTY + P.main("b = to_bytes(\"xy\")\n(byte_length(bytes_concat(empty(), b)) * 10) + " \
                        "byte_length(bytes_concat(b, empty()))"),
      22
    ],
    "from_array of an empty array" => ["#{P::EMPTY}#{P.main('byte_length(empty())')}", 0],
    "from_array round trips through byte_array" => [
      P.main("ys = byte_array(bytes_from_array([7, 0, 255, 128]))\n" \
             "(ys[0] * 1000) + ys[2] + ys[3] + ys.len() + ys[1]"), 7387
    ],
    "from_array of a byte string built in a loop" => [
      P.main("xs: Array[Int] = []\ni = 0\nwhile i < 10\n  xs.push(i * 25)\n  i = i + 1\nend\n" \
             "b = bytes_from_array(xs)\n(byte_length(b) * 1000) + bytes_get(b, 9)"), 10_225
    ]
  }.freeze

  DECODING = {
    "decode of ASCII" => ["#{D}#{P.main('decode(to_bytes("abc"))')}", 3003],
    "decode of an empty value is Some" => ["#{P::EMPTY}#{D}#{P.main('decode(empty())')}", 0],
    "decode of multibyte text counts scalars, not bytes" => ["#{D}#{P.main('decode(to_bytes("世界!"))')}", 3007],
    "decode of an emoji (4 bytes)" => ["#{D}#{P.main('decode(to_bytes("😀"))')}", 1004],
    "decode accepts the boundary scalars" => [
      "#{D}#{P.main([decode(127), decode(194, 128), decode(237, 159, 191), decode(238, 128, 128),
                     decode(244, 143, 191, 191)].join(' + '))}", 1001 + 1002 + 1003 + 1003 + 1004
    ],
    "decode of a valid slice of valid text, and of a cut-through character" => [
      D + P.main("b = to_bytes(\"aあ\")\n(decode(bytes_slice(b, 0, 4)) * 10) + decode(bytes_slice(b, 0, 2))"), 20_039
    ],
    "decode result keeps the text" => [
      P.main("case string_from_utf8(bytes_concat(to_bytes(\"ab\"), to_bytes(\"い\")))\n" \
             "in Some(s)\n  bytesize(s)\nin None\n  0\nend"),
      5
    ]
  }.freeze

  REJECTED = {
    "decode rejects an overlong encoding of NUL" => decode(192, 128),
    "decode rejects an overlong 3-byte encoding" => decode(224, 128, 175),
    "decode rejects an overlong 4-byte encoding" => decode(240, 128, 128, 175),
    "decode rejects a surrogate (U+D800)" => decode(237, 160, 128),
    "decode rejects the last surrogate (U+DFFF)" => decode(237, 191, 191),
    "decode rejects a value above U+10FFFF" => decode(244, 144, 128, 128),
    "decode rejects a lone continuation byte" => decode(128),
    "decode rejects the byte 0xFF" => decode(255),
    "decode rejects a truncated sequence" => decode(227, 129),
    "decode rejects a truncated sequence after ASCII" => decode(97, 227)
  }.transform_values { |expression| ["#{D}#{P.main(expression)}", -1] }.freeze

  VALUES = [GET, SLICE, BUILD, DECODING, REJECTED].reduce({}, :merge).freeze
end

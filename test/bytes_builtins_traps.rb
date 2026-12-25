# frozen_string_literal: true

require "bytes_builtins_programs"

# Issue #53 のtrapのプログラム集: 名前 => [ソース, 期待するcode, 診断のSpanが指すソース片]。
# 位置・長さの範囲外は LUMA-R006、バイトの範囲違反は LUMA-R007(ADR 0062)。Spanは呼出し式全体。
module BytesBuiltinsTraps
  P = BytesBuiltinsPrograms
  HUGE = "100000000000000000000"

  # call は trap する呼出し式、wrap は結果を Int にする包み(%s が call)、prelude は前置の関数。
  def self.trap(call, code, wrap: "%s", prelude: "")
    ["#{prelude}#{P.main(format(wrap, call))}", code, call]
  end

  LEN = "byte_length(%s)"
  ABC = 'to_bytes("abc")'

  GET = {
    "get at the length" => trap('bytes_get(to_bytes("ab"), 2)', "LUMA-R006"),
    "get at a negative position" => trap('bytes_get(to_bytes("ab"), -1)', "LUMA-R006"),
    "get on an empty value" => trap("bytes_get(empty(), 0)", "LUMA-R006", prelude: P::EMPTY),
    "get at a position beyond machine integers" => trap("bytes_get(to_bytes(\"a\"), #{HUGE})", "LUMA-R006")
  }.freeze

  SLICE = {
    "slice with a negative start" => trap("bytes_slice(#{ABC}, -1, 1)", "LUMA-R006", wrap: LEN),
    "slice with a negative length" => trap("bytes_slice(#{ABC}, 1, -1)", "LUMA-R006", wrap: LEN),
    "slice past the end" => trap("bytes_slice(#{ABC}, 1, 3)", "LUMA-R006", wrap: LEN),
    "slice starting beyond the end even with length zero" => trap("bytes_slice(#{ABC}, 4, 0)", "LUMA-R006", wrap: LEN),
    "slice whose start plus length overflows machine integers" =>
      trap("bytes_slice(#{ABC}, 1, #{HUGE})", "LUMA-R006", wrap: LEN)
  }.freeze

  FROM_ARRAY = {
    "from_array with 256" => trap("bytes_from_array([1, 256])", "LUMA-R007", wrap: LEN),
    "from_array with a negative element" => trap("bytes_from_array([0, -1, 2])", "LUMA-R007", wrap: LEN),
    "from_array with a huge element" => trap("bytes_from_array([#{HUGE}])", "LUMA-R007", wrap: LEN)
  }.freeze

  # 引数は左から右に評価してから範囲を検査する。引数の中のtrapが先に起きる。
  ORDER = {
    "trap in the position argument comes before the range check" =>
      [P.main('bytes_get(to_bytes("a"), 1 / 0)'), "LUMA-R001", "1 / 0"],
    "trap in the first argument comes before the later arguments" =>
      [P.main("byte_length(bytes_slice(#{ABC}, 1 / 0, 99))"), "LUMA-R001", "1 / 0"]
  }.freeze

  TRAPS = [GET, SLICE, FROM_ARRAY, ORDER].reduce({}, :merge).freeze
end

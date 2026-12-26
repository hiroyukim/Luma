# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "sh2_json_helpers"

# Issue #63(SH2): compiler/json.lm(コンパイラ内部用の最小JSON整形器)を、C0の JSON.pretty_generate とバイト一致で検査する。
# 根拠: Issue #63 の受け入れ条件1〜3、docs/spec/self_hosting.md 3節(キー順の固定)・7節(SH2)、ADR 0075(暫定)。
# 期待値はC0側の JSON.pretty_generate。空の配列・オブジェクトの書式は json のバージョンで違う(ADR 0075)ので、
# 旧形式(Ruby 3.2 同梱の json 2.6.x、`ruby --disable-gems` のC0の実際の出力)は別プロセスで、
# 新形式(json 2.10 以降。bundle exec で入る 3.x)はこのプロセスの JSON で作り、それぞれ Luma 側の形式指定と比べる。
class SH2JsonTest < Minitest::Test
  include LumaTestHelper
  include SH2JsonHelpers

  def assert_matches_c0(values)
    assert_equal c0_legacy(values), run_luma_pretty(values, "legacy"), "legacy"
    assert_equal c0_compact(values), run_luma_pretty(values, "compact"), "compact"
    # ADR 0078 決定1: 既定(引数なしの pretty)は新形式(compact_empty = true)。旧形式は既定にしない。
    assert_equal c0_compact(values), run_luma_pretty(values, "default"), "default"
  end

  def test_c0_json_version_assumption
    # ADR 0075: 新形式の期待値は bundle exec の json(2.10 以降)。前提が崩れたら、テストの前提が変わったと分かるようにする。
    assert_equal "[]", JSON.pretty_generate([])
    assert_equal "{}", JSON.pretty_generate({})
    assert_equal "[\n\n]", c0_legacy([[]]).chomp
  end

  # 受け入れ条件1: スカラー(null・真偽・整数・任意精度)
  def test_scalars
    assert_matches_c0([nil, true, false, 0, 7, -1, -1_234_567_890, 12_345_678_901_234_567_890, -(10**30)])
  end

  # 受け入れ条件1: 空配列・空オブジェクト(単独と入れ子の中)
  def test_empty_containers
    assert_matches_c0([[], {}, [[]], [{}], { "a" => [] }, { "a" => {} }, [[], [], {}], { "x" => { "y" => [] } }])
  end

  # 受け入れ条件1: 文字列のエスケープ・非ASCII・制御文字(\" \\ 改行 U+0000 など)
  def test_string_escapes
    strings = ["", "plain", "\"", "\\", "\\\"", "a\nb", "\r\n", "\t", "\b\f", "\u0000", "\u0001\u001f", "\u0007\u000b",
               "\u007f", "/", "é", "日本語", "😀", "a\u2028b\u2029", "\u{10FFFF}", "\u{FFFD}", "\u0000\"\\\n日本😀"]
    assert_matches_c0(strings)
    assert_matches_c0([strings])
  end

  # 受け入れ条件2: キー順は挿入順(辞書順でも走査順でもない)。キーにもエスケープが掛かる。
  def test_object_key_order_is_insertion_order
    assert_matches_c0([{ "z" => 1, "a" => 2, "m" => [3], "b" => { "y" => nil, "x" => true } },
                       { "日本" => 1, "\n" => 2, "\"q\"" => 3, "" => 4 }])
  end

  # 境界: 深い入れ子
  def test_deep_nesting
    deep_array = (1..60).inject([]) { |acc, _| [acc] }
    deep_object = (1..60).inject(1) { |acc, i| { "k#{i}" => acc, "e" => [] } }
    mixed = (1..40).inject("x") { |acc, i| i.odd? ? [acc, i] : { "n" => acc } }
    assert_matches_c0([deep_array, deep_object, mixed])
  end

  # 受け入れ条件1: 固定seedで作る入れ子データ(トークン列・AST風の形を含む)
  def test_seeded_random_nested_values
    rng = Random.new(20_261_226)
    values = Array.new(25) { random_value(rng, 4) }
    assert_matches_c0(values)
  end

  # 受け入れ条件3: 末尾の改行は puts の1つだけ(pretty 自体は改行で終わらない)。C0 の stdout.puts と同じ。
  def test_trailing_newline_is_single_line_feed
    out = run_luma_pretty([[1], "x"], "compact")
    assert_equal "[\n  1\n]\n\"x\"\n".b, out
  end

  # ADR 0078 決定1: 既定は `[]`・`{}`。
  def test_default_is_compact_empty
    assert_equal "{\n  \"a\": [],\n  \"b\": {}\n}\n".b, run_luma_pretty([{ "a" => [], "b" => {} }], "default")
    assert_equal "[]\n".b, run_luma_pretty([[]], "default")
  end

  # 書式の固定例(ADR 0075): 2空白の字下げ、`"key": value`、旧形式と新形式の空コンテナ。
  def test_documented_forms
    assert_equal "{\n  \"a\": [\n    1\n  ],\n  \"b\": {}\n}\n".b,
                 run_luma_pretty([{ "a" => [1], "b" => {} }], "compact")
    assert_equal "{\n  \"a\": [\n    1\n  ],\n  \"b\": {\n  }\n}\n".b,
                 run_luma_pretty([{ "a" => [1], "b" => {} }], "legacy")
    assert_equal "[\n\n]\n".b, run_luma_pretty([[]], "legacy")
  end

  def random_value(rng, depth)
    kind = rng.rand(depth.zero? ? 5 : 7)
    case kind
    when 0 then nil
    when 1 then rng.rand(2).zero?
    when 2 then rng.rand(-(10**25)..(10**25))
    when 3, 4 then random_string(rng)
    when 5 then Array.new(rng.rand(0..4)) { random_value(rng, depth - 1) }
    else Array.new(rng.rand(0..4)) do |i|
           ["k#{rng.rand(100)}_#{i}#{random_string(rng)}", random_value(rng, depth - 1)]
         end.to_h
    end
  end

  def random_string(rng)
    pool = ["a", "Z", " ", "\"", "\\", "\n", "\t", "\u0000", "\u001f", "é", "日", "😀", "/", "\u007f", "\r"]
    Array.new(rng.rand(0..6)) { pool[rng.rand(pool.size)] }.join
  end
end

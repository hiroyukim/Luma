# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "json"
require "open3"
require "tmpdir"

# Issue #72(SH2、ADR 0078 決定1): C0 の JSON 出力を json gem に頼らない自前整形にし、空コンテナの書式を固定する。
# 根拠: docs/adr/0078 決定1、docs/spec/self_hosting.md 3節(決定的な出力)・7節(SH2)。
class JsonWriterTest < Minitest::Test
  include LumaTestHelper

  W = ->(v) { Luma::JsonWriter.pretty(v) }

  SAME_BYTES_SCRIPT = <<~'RUBY'
    require "luma/json_writer"
    abort "JsonWriter が json を読み込んだ" if defined?(JSON)
    rng = Random.new(20_261_226)
    pool = ["a", "\"", "\\", "\n", "\u0000", "é", "日", "😀"]
    gen = lambda do |d|
      case rng.rand(d.zero? ? 4 : 6)
      when 0 then nil
      when 1 then rng.rand(-10**20..10**20)
      when 2, 3 then Array.new(rng.rand(0..4)) { pool[rng.rand(pool.size)] }.join
      when 4 then Array.new(rng.rand(0..3)) { gen.call(d - 1) }
      else Array.new(rng.rand(0..3)) { |i| ["k#{i}", gen.call(d - 1)] }.to_h
      end
    end
    vals = [[], {}, [[]], { "a" => [], "b" => {} }] + Array.new(30) { gen.call(4) }
    vals.each { |v| puts Luma::JsonWriter.pretty(v) }
  RUBY

  # 受け入れ条件1: 空の配列は `[]`、空のオブジェクトは `{}`(入れ子でも同じ)。
  def test_empty_containers_are_compact
    assert_equal "[]", W.call([])
    assert_equal "{}", W.call({})
    assert_equal "{\n  \"a\": [],\n  \"b\": {}\n}", W.call({ a: [], b: {} })
    assert_equal "[\n  [],\n  {},\n  [\n    []\n  ]\n]", W.call([[], {}, [[]]])
  end

  # 受け入れ条件1: ほかは JSON.pretty_generate と同じ(2スペース、`"key": value`、1行に1要素)。
  def test_non_empty_forms
    assert_equal "{\n  \"a\": [\n    1,\n    \"x\"\n  ],\n  \"k\": null,\n  \"t\": true\n}",
                 W.call({ "a" => [1, "x"], k: nil, t: true })
    assert_equal "-12345678901234567890", W.call(-12_345_678_901_234_567_890)
  end

  # 受け入れ条件3: 文字列のエスケープは既存の出力(JSON.generate)と同じ。
  def test_string_escapes_match_json_generate
    strings = ["", "\"", "\\", "a\nb", "\r\n", "\t", "\b\f", "\u0000", "\u0001\u001f", "\u007f", "/", "é", "日本語",
               "😀", "a\u2028b\u2029", "\u{10FFFF}", "\u0000\"\\\n日本😀", "</script>"]
    strings.each { |s| assert_equal JSON.generate(s), W.call(s), s.inspect }
    assert_equal "\"\\u001f\\u0000\"", W.call("\u001f\u0000")
  end

  # 受け入れ条件1・3: 空を含まない固定seedの入れ子データは JSON.pretty_generate と一致。空を含むものは、空だけ新書式に直した形と一致。
  def test_seeded_nested_values_match_pretty_generate
    rng = Random.new(20_261_226)
    25.times do
      v = random_value(rng, 4, allow_empty: false)
      assert_equal JSON.pretty_generate(v), W.call(v)
    end
    25.times do
      v = random_value(rng, 4, allow_empty: true)
      # json 3.x は空を [] / {} にするので、このプロセス(bundle exec 側)の pretty_generate と一致する。
      assert_equal JSON.pretty_generate(v), W.call(v) if JSON::VERSION.to_i >= 3
    end
  end

  # 不正なUTF-8は成功を装わず拒否する(JSON.generate も例外)。
  def test_invalid_utf8_is_rejected
    assert_raises(ArgumentError) { W.call("\xff".dup.force_encoding("UTF-8")) }
  end

  # 未対応の型(Float・Symbol値など)は拒否する。
  def test_unsupported_value_is_rejected
    assert_raises(ArgumentError) { W.call(1.5) }
  end

  # 受け入れ条件2: --disable-gems(json 2.6.3)と bundle exec(json 3.x)で、同じバイト列。
  def test_same_bytes_under_both_json_versions
    script = SAME_BYTES_SCRIPT
    plain = capture_ruby(["--disable-gems"], script)
    gem3 = capture_ruby([], script, bundler: true)
    version, = Open3.capture2("bundle", "exec", RbConfig.ruby, "-rjson", "-e", "print JSON::VERSION", chdir: ROOT)
    assert_operator version.to_i, :>=, 3, "bundle exec 側の json が 3.x でない"
    assert_equal plain, gem3
    refute_empty plain
    assert_includes plain, "[]\n"
  end

  # 受け入れ条件1・2: CLI の ast --json と tokens --json は、空コンテナを含む入力で、空が `[]`/`{}`(旧形式 `[\n\n]` を出さない)。
  def test_cli_json_has_compact_empty_containers
    Dir.mktmpdir do |dir|
      path = File.join(dir, "e.lm")
      File.write(path, "def f(): Int\n  1\nend\n")
      out, err, code = run_luma("ast", path, "--json")
      assert_equal "", err
      assert_equal 0, code
      assert_includes out, "\"children\": []"
      refute_match(/\[\n\s*\n/, out)
      assert_equal "#{Luma::JsonWriter.pretty(JSON.parse(out, symbolize_names: false))}\n", out
    end
  end

  def capture_ruby(args, script, bundler: false)
    lib = File.join(ROOT, "lib")
    cmd = bundler ? ["bundle", "exec", RbConfig.ruby] : [RbConfig.ruby, *args]
    out, err, st = Open3.capture3(*cmd, "-I#{lib}", "-e", script, chdir: ROOT)
    assert_equal "", err
    assert st.success?
    out.b
  end

  def random_value(rng, depth, allow_empty:)
    min = allow_empty ? 0 : 1
    case rng.rand(depth.zero? ? 5 : 7)
    when 0 then nil
    when 1 then rng.rand(2).zero?
    when 2 then rng.rand(-(10**25)..(10**25))
    when 3, 4 then ["a", "é", "日", "\n", "\"", "\u0000"].sample(random: rng)
    when 5 then Array.new(rng.rand(min..3)) { random_value(rng, depth - 1, allow_empty: allow_empty) }
    else Array.new(rng.rand(min..3)) { |i| ["k#{i}", random_value(rng, depth - 1, allow_empty: allow_empty)] }.to_h
    end
  end
end

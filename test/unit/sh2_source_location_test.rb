# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "sh2_helpers"

# Issue #62(SH2): Luma製の Source・Span・位置計算を、C0(lib/luma/source.rb)と差分比較する。
# 根拠: docs/spec/self_hosting.md 7節(SH2: Spanは UTF-8 バイト位置で一致)、CLAUDE.md 6節(Span=バイト位置の半開区間、
# 表示は1始まりの行・Unicodeスカラー値単位の列)、Issue #62 の受け入れ条件3。
class SH2SourceLocationTest < Minitest::Test
  include SH2Helpers

  # 位置の観察結果を「オフセット 行 列」または「オフセット none」の行にそろえる(C0は範囲外で ArgumentError)。
  def c0_lines(text, offsets)
    src = Luma::SourceFile.new(path: "x.lm", text: text)
    offsets.map do |off|
      loc = src.location(off)
      "#{off} #{loc.line} #{loc.column}"
    rescue ArgumentError
      "#{off} none"
    end
  end

  def luma_lines(text, offsets)
    with_probe_project do |dir|
      path = File.join(dir, "in.txt")
      File.binwrite(path, text)
      out, err, code = run_probe(dir, "loc", path, *offsets.map(&:to_s))
      assert_equal ["", 0], [err, code]
      out.force_encoding(Encoding::UTF_8).lines.map(&:chomp)
    end
  end

  def assert_matches_c0(text, label)
    offsets = (-1..(text.bytesize + 1)).to_a
    assert_equal c0_lines(text, offsets), luma_lines(text, offsets), label
  end

  # 受け入れ条件3: 日本語・絵文字・CRLF・改行なし末尾・空入力でC0と一致(全オフセット、範囲外を含む)。
  def test_matches_c0_on_spec_inputs
    {
      "empty input" => "",
      "ascii one line without newline" => "abc",
      "LF terminated" => "a\n",
      "blank lines" => "\n\nx",
      "CRLF" => "a\r\nb\r\n",
      "CR alone stays in the line" => "a\rb\nc",
      "japanese" => "あいう\nえお",
      "2-byte, 3-byte, 4-byte scalars" => "é\nあ\n😀x",
      "emoji then CRLF and no trailing newline" => "😀\r\n😀😀",
      "last line without newline after multibyte" => "ab\nあいう"
    }.each { |label, text| assert_matches_c0(text, label) }
  end

  # 仕様の期待値を直接固定する(C0との一致だけに頼らない)。受け入れ条件3、CLAUDE.md 6節。
  def test_explicit_expected_positions
    assert_equal ["0 1 1", "3 1 2", "6 1 3"], luma_lines("あい", [0, 3, 6])
    assert_equal ["3 2 1", "2 1 3", "1 1 2"], luma_lines("a\r\nb", [3, 2, 1])
    assert_equal ["4 1 2", "5 2 1"], luma_lines("😀\nz", [4, 5])
    assert_equal ["0 1 1"], luma_lines("", [0])
    assert_equal ["1 none", "-1 none"], luma_lines("", [1, -1])
  end

  # 位置が文字の途中・不正なUTF-8でも、C0(scrubして数える)と一致する。固定seedのランダム入力。
  def test_matches_c0_on_random_byte_strings
    rng = Random.new(62)
    valid = ["a", "b", "\n", "\r\n", "あ", "é", "😀"].map(&:b)
    pool = valid + ["\xFF".b, "\xE3\x81".b, "\xF0\x90\x80".b, "\xC0".b, "\x80".b]
    12.times do |i|
      text = Array.new(rng.rand(0..12)) { pool[rng.rand(pool.size)] }.join.b
      assert_matches_c0(text, "random ##{i} #{text.inspect}")
    end
  end

  # Span は半開区間のバイト位置。length と slice(C0の SourceFile#slice)と一致する。
  def test_span_length_and_slice_match_c0
    text = "ab\nあいう"
    src = Luma::SourceFile.new(path: "x.lm", text: text)
    [[0, 0], [0, 2], [3, 6], [3, 12], [2, 3]].each do |from, to|
      span = Luma::Span.new(source_id: 0, start_byte: from, end_byte: to)
      with_probe_project do |dir|
        path = File.join(dir, "in.txt")
        File.binwrite(path, text)
        out, err, code = run_probe(dir, "slice", path, from.to_s, to.to_s)
        assert_equal ["", 0], [err, code]
        assert_equal "#{src.slice(span)}|#{span.length}\n".b, out, "span [#{from}, #{to})"
      end
    end
  end
end

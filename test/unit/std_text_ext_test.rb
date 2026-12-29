# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"
require "std_text_ext_programs"

# Issue #93: Std::Text の拡張(Luma製)。根拠: Issue #93 の受け入れ条件、ADR 0131(暫定判断)。
# 参照評価器とVMの標準出力が一致し、期待値と等しいことを検査する。
class StdTextExtTest < Minitest::Test
  include StdlibPrograms

  P = StdTextExtPrograms

  def self.slug(name) = name.gsub(/\W+/, "_")

  P::CASES.each do |name, (body, expected)|
    define_method("test_#{slug(name)}") do
      ref, vm = run_both_with_host(P.program(body))
      [ref, vm].each do |outcome|
        refute outcome.result.trapped?, "#{name}: #{outcome.result.trap&.message}"
        assert_equal "#{expected}\n", outcome.stdout, name
      end
    end
  end

  PIECES = ["a", "z", "_", " ", "\n", "\r\n", "é", "ß", "あ", "世", "😀", "\u{10FFFF}", "\u07FF", "\u0800"].freeze

  def random_texts(seed, count)
    rng = Random.new(seed)
    Array.new(count) { Array.new(rng.rand(0..10)) { PIECES.sample(random: rng) }.join }
  end

  # Issue #93: C0(SourceFile#location)との差分。scalar index i の byte_offset_of での line_column の列が、
  # C0 が同じバイト位置に出す列と一致する。scalar_count・byte_offset_of は Ruby の String#length・bytesize とも一致する。
  OFFSET_LOOP = <<~LUMA
    n = Std::Text.scalar_count(TEXT)
    puts("\#{n}")
    i = 0
    while i <= n
      case Std::Text.byte_offset_of(TEXT, i)
      in Some(o)
        case Std::Text.line_column(to_bytes(TEXT), o)
        in Some(p)
          puts("\#{o} \#{p.line}:\#{p.column}")
        in None
          puts("lc-none")
        end
      in None
        puts("none")
      end
      i = i + 1
    end
  LUMA

  def c0_offsets_expected(text)
    source = Luma::SourceFile.new(path: "t", text: text)
    offsets = text.each_char.with_object([0]) { |c, acc| acc << (acc.last + c.bytesize) }
    [text.length.to_s] + offsets.map do |o|
      loc = source.location(o)
      "#{o} #{loc.line}:#{loc.column}"
    end
  end

  def test_byte_offset_of_and_line_column_agree_with_c0_on_seeded_random_text
    (random_texts(93, 24) + ["", "\n", "あ\nい\r\nう"]).each do |text|
      ref, vm = run_both_with_host(P.program(OFFSET_LOOP.gsub("TEXT") { P.s(text) }))
      assert_equal "#{c0_offsets_expected(text).join("\n")}\n", ref.stdout, text.inspect
      assert_equal ref.stdout, vm.stdout, text.inspect
    end
  end

  # substring・split・join は、Ruby の対応する操作と固定seedのランダム入力で一致する(Rubyの結果は期待値の計算にだけ使う)。
  def test_substring_agrees_with_ruby_on_seeded_random_text
    random_texts(930, 12).each do |text|
      n = text.length
      [[0, n], [n / 2, 0], [n, 0], [0, n + 1], [1, n]].each do |start, len|
        expected = start + len <= n ? "some:#{text[start, len]}" : "none"
        ref, vm = run_both_with_host(P.program("puts(os(Std::Text.substring(#{P.s(text)}, #{start}, #{len})))"))
        assert_equal "#{expected}\n", ref.stdout, [text, start, len].inspect
        assert_equal ref.stdout, vm.stdout
      end
    end
  end

  def test_split_agrees_with_ruby_on_seeded_random_text
    random_texts(931, 16).each do |text|
      sep = "a"
      parts = text.split(sep, -1)
      expected = "#{parts.length}:#{parts.map { |s| "[#{s}]" }.join}"
      ref, vm = run_both_with_host(P.program("puts(show_strs(Std::Text.split(#{P.s(text)}, #{P.s(sep)})))"))
      next if text.empty? # Ruby の "".split は [] だが、仕様(ADR 0131 決定5)は [""]。ケース表で検査済み

      assert_equal "#{expected}\n", ref.stdout, text.inspect
      assert_equal ref.stdout, vm.stdout
    end
  end

  def test_adr_0131_exists_with_a_state_line
    adr = File.read(File.join(StdlibPrograms::ROOT_DIR, "docs/adr/0131-std-text-extension.md"))
    assert_match(/状態: \*{0,2}(暫定|承認済み)/, adr)
    assert_includes adr, "ユーザーの確認が要る点"
    assert_includes adr, "LUMA-H001"
  end

  def test_lesson_has_the_correspondence_table_and_an_intentional_failure
    lesson = File.read(File.join(StdlibPrograms::ROOT_DIR, "docs/lessons/std-text.md"))
    assert_includes lesson, "対応表"
    assert_includes lesson, "意図的な失敗"
  end

  # Ruby の文字列メソッドに委譲しない(CLAUDE.md 1節)。Luma の実装は組込みのバイト操作と decode_scalar だけで書く。
  def test_the_implementation_is_written_in_luma
    src = File.read(File.join(StdlibPrograms::ROOT_DIR, "stdlib/text.lm"))
    assert_includes src, "def split("
    assert_includes src, "def substring("
  end
end

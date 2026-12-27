# frozen_string_literal: true

require "test_helper"
require_relative "../../docs/research/regexp_proto/regexp_proto"

# Issue #85(R1): 研究用プロトタイプ(docs/research/regexp_proto/)の検査。本体(lib/ compiler/ stdlib/)には入れない。
# 根拠: 設計書 v0.8 12節 R1 受け入れ条件(案)の(1)基準実装との差分 (2)ReDoS型入力の命令数 (3)UTF-8境界 (4)構文エラーのcodeと位置
#       (5)非対応構文の明示。docs/research/regexp-experiment-plan.md。
class ResearchRegexpProtoTest < Minitest::Test
  P = LumaResearch::RegexpProto
  ROOT = File.expand_path("../..", __dir__)

  def pike(pattern, text) = P.pike_search(P.compile(pattern), text.codepoints)
  def ref(pattern, text) = P.backtrack_search(P.compile(pattern), text.codepoints)

  # --- 定義どおりの結果(leftmost-first、捕捉グループ) 12節 R1 (1)
  EXAMPLES = [
    ["a|ab", "ab", [0, 1]],
    ["a(b|c)*d", "xabcbd", [1, 6, 4, 5]],
    ["(a*)(b|abc)", "abc", [0, 2, 0, 1, 1, 2]],
    ["a+?", "aaa", [0, 1]],
    ["a+", "baaa", [1, 4]],
    ["", "xyz", [0, 0]],
    ["(a)|b", "b", [0, 1, nil, nil]],
    ["[a-c]+", "xxabcabd", [2, 7]],
    ["[^a-c]+", "abxyc", [2, 4]],
    ["a?b", "ab", [0, 2]],
    ["x*", "", [0, 0]],
    ["(?:ab)+", "ababa", [0, 4]],
    ["a.c", "xabcx", [1, 4]],
    ["b", "aaa", nil]
  ].freeze

  EXAMPLES.each_with_index do |(pattern, text, expected), i|
    define_method(:"test_example_#{i}_#{pattern.hash.abs}") do
      [pike(pattern, text), ref(pattern, text)].each do |(caps, _steps)|
        expected.nil? ? assert_nil(caps) : assert_equal(expected, caps, "#{pattern.inspect} on #{text.inspect}")
      end
    end
  end

  # --- UTF-8(文字=Unicodeスカラー値単位) 12節 R1 (3)
  def test_unicode_positions_are_in_scalar_values
    assert_equal [1, 3], pike("[あ-い]+", "xあいx").first
    assert_equal [1, 2], pike(".", "\nあ").first # 改行は . に一致しない
  end

  def test_empty_input_and_no_match
    assert_nil pike("a", "").first
    assert_equal [0, 0], pike("a*", "").first
  end

  # --- 構文エラーは安定したcodeと位置 12節 R1 (4)、(5)
  def test_syntax_errors_have_code_and_position
    e = assert_raises(P::SyntaxError) { P.compile("a(b") }
    assert_equal :unmatched_open_paren, e.code
    assert_equal 1, e.position
    e = assert_raises(P::SyntaxError) { P.compile("ab)") }
    assert_equal :unmatched_close_paren, e.code
    assert_equal 2, e.position
    e = assert_raises(P::SyntaxError) { P.compile("*a") }
    assert_equal :missing_repeat_argument, e.code
    assert_equal 0, e.position
  end

  def test_unsupported_syntax_is_rejected_not_ignored
    e = assert_raises(P::SyntaxError) { P.compile("(a)\\1") }
    assert_equal :unsupported_backreference, e.code
    assert_equal 3, e.position
    e = assert_raises(P::SyntaxError) { P.compile("a(?=b)") }
    assert_equal :unsupported_lookaround, e.code
    assert_equal 1, e.position
  end

  # --- 差分テスト(固定seed) 12節 R1 (1)
  def test_differential_random_pike_equals_reference
    gen = P::Generator.new(seed: 20_261_227)
    checked = 0
    400.times do
      pattern = gen.pattern
      prog = P.compile(pattern)
      3.times do
        text = gen.text
        assert_equal [P.backtrack_search(prog, text.codepoints).first], [P.pike_search(prog, text.codepoints).first],
                     "pattern=#{pattern.inspect} text=#{text.inspect}"
        checked += 1
      end
    end
    assert_equal 1200, checked
  end

  def test_generator_is_deterministic
    a = P::Generator.new(seed: 7)
    b = P::Generator.new(seed: 7)
    assert_equal(Array.new(20) { a.pattern }, Array.new(20) { b.pattern })
  end
end

# ReDoS型入力と禁止事項の検査。
class ResearchRegexpProtoRedosTest < Minitest::Test
  P = LumaResearch::RegexpProto
  ROOT = File.expand_path("../..", __dir__)

  # --- ReDoS型入力: 命令数(決定的な指標) 12節 R1 (2)
  def steps(engine, pattern, len)
    prog = P.compile(pattern)
    text = ("a" * len).codepoints
    r = engine == :pike ? P.pike_search(prog, text) : P.backtrack_search(prog, text, budget: 50_000_000)
    r.last
  end

  def test_backtracking_blows_up_on_nested_plus
    s10 = steps(:ref, "(a+)+b", 10)
    s16 = steps(:ref, "(a+)+b", 16)
    assert_operator s16, :>, s10 * 20 # 少なくとも指数的(2^6=64倍に近い)
  end

  def test_pike_is_linear_on_nested_plus
    s100 = steps(:pike, "(a+)+b", 100)
    s200 = steps(:pike, "(a+)+b", 200)
    s400 = steps(:pike, "(a+)+b", 400)
    assert_operator s200.fdiv(s100), :<=, 4.5 # 入力が不一致の全開始位置を試すので、線形〜2乗の範囲。指数ではない
    assert_operator s400.fdiv(s200), :<=, 4.5
    assert_operator s400, :<, 1_000_000
  end

  def test_pike_step_count_bounded_by_prog_size_times_input
    prog = P.compile("(a|aa)*c")
    n = 300
    steps = P.pike_search(prog, ("a" * n).codepoints).last
    # 1開始位置あたり高々 |prog| * (n+1) 回の命令実行。開始位置はn+1個
    assert_operator steps, :<=, prog.size * (n + 1) * (n + 1)
  end

  def test_backtrack_budget_exceeded_is_reported
    prog = P.compile("(a+)+b")
    assert_raises(P::BudgetExceeded) { P.backtrack_search(prog, ("a" * 30).codepoints, budget: 10_000) }
  end

  # --- 禁止事項の静的検査: RubyのRegexpへ委譲しない
  def test_prototype_source_does_not_delegate_to_ruby_regexp
    src = File.read(File.join(ROOT, "docs/research/regexp_proto/regexp_proto.rb"))
    code = src.lines.reject { |l| l.strip.start_with?("#") }.join
    forbidden = ["Regexp.", "Regexp::", "::Regexp", "=~", ".match", ".scan(", ".gsub", ".sub(", "StringScanner", "Gem"]
    forbidden.each do |tok|
      refute_includes code, tok, "#{tok} を使ってはならない"
    end
  end
end

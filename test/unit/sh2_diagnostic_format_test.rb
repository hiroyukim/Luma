# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "sh2_helpers"

# Issue #62(SH2): Luma製の Diagnostic#format を C0(lib/luma/diagnostic.rb)と差分比較する。
# 根拠: Issue #62 の受け入れ条件4(`path:line:col: error[CODE]: message` と notes)、docs/diagnostics.md、CLAUDE.md 6節。
class SH2DiagnosticFormatTest < Minitest::Test
  include SH2Helpers

  def c0_format(text, code:, message:, span:, notes: [], severity: :error) # rubocop:disable Metrics/ParameterLists -- 診断の全項目
    src = Luma::SourceFile.new(path: "in.txt", text: text)
    primary = span && Luma::Span.new(source_id: 0, start_byte: span[0], end_byte: span[1])
    Luma::Diagnostic.new(code: code, severity: severity, message: message, primary_span: primary,
                         notes: notes).format(src)
  rescue ArgumentError
    "unlocatable"
  end

  def luma_format(text, code:, message:, span:, notes: [], severity: :error) # rubocop:disable Metrics/ParameterLists -- 同上
    with_probe_project do |dir|
      Dir.chdir(dir) do
        File.binwrite("in.txt", text)
        mode = severity == :warning ? "warn" : "diag"
        out, err, code_ = run_probe(dir, mode, "in.txt", code, message, (span || [-1, -1])[0].to_s,
                                    (span || [-1, -1])[1].to_s, *notes)
        assert_equal ["", 0], [err, code_]
        out.force_encoding(Encoding::UTF_8).chomp
      end
    end
  end

  def assert_same_as_c0(text, **kwargs)
    assert_equal c0_format(text, **kwargs), luma_format(text, **kwargs), kwargs.inspect
  end

  # 受け入れ条件4: 位置つき診断の整形(1行目・2行目、日本語・CRLFで列がスカラー値単位)。
  def test_located_diagnostics_match_c0
    assert_same_as_c0("abc\n", code: "LUMA-L001", message: "unexpected character", span: [1, 2])
    assert_same_as_c0("ab\ncd\n", code: "LUMA-P001", message: "expected end", span: [4, 5])
    assert_same_as_c0("あいう\nえお", code: "LUMA-L002", message: "日本語の message", span: [3, 6])
    assert_same_as_c0("a\r\nb", code: "LUMA-L001", message: "m", span: [3, 4])
    assert_same_as_c0("", code: "LUMA-L001", message: "at end of empty", span: [0, 0])
  end

  # 位置の無い診断は `severity[CODE]: message`(パスも行も付けない)。
  def test_diagnostic_without_span_matches_c0
    assert_same_as_c0("x", code: "LUMA-C001", message: "argument 1 after '--' is not valid UTF-8", span: nil)
  end

  # notes は1件ごとに改行と2スペースの `note:`。0件・複数件。
  def test_notes_match_c0
    assert_same_as_c0("abc", code: "LUMA-R001", message: "m", span: [0, 1], notes: %w[first 二つ目])
    assert_same_as_c0("abc", code: "LUMA-R001", message: "m", span: nil, notes: ["only note"])
    assert_equal "in.txt:1:1: error[LUMA-R001]: m\n  note: a\n  note: b",
                 luma_format("abc", code: "LUMA-R001", message: "m", span: [0, 1], notes: %w[a b])
  end

  # severity は文字列で出る(error / warning)。
  def test_warning_severity_matches_c0
    assert_same_as_c0("abc", code: "LUMA-T900", message: "w", span: [2, 3], severity: :warning)
  end

  # 範囲外のSpanはC0では ArgumentError(実装バグ)。Luma側は成功を装わず None を返し、probe が "unlocatable" と出す。
  def test_out_of_range_span_is_not_formatted
    assert_equal "unlocatable", luma_format("abc", code: "X", message: "m", span: [9, 10])
    assert_equal "unlocatable", c0_format("abc", code: "X", message: "m", span: [9, 10])
  end
end

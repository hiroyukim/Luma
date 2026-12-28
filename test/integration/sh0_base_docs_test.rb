# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"

# Issue #60(SH0): bootstrap/ の手順、compiler/、docs/selfhost/status.md。
# 根拠: docs/spec/self_hosting.md 2節(世代)、4節(status.md)、7節 SH0、ADR 0065・0068。
class SH0BaseDocsTest < Minitest::Test
  ROOT = LumaTestHelper::ROOT

  def read(path) = File.read(File.join(ROOT, path), encoding: Encoding::UTF_8)

  # 7節 SH0: compiler/ と bootstrap/ ディレクトリを作る。
  def test_directories_exist
    assert File.directory?(File.join(ROOT, "compiler"))
    assert File.directory?(File.join(ROOT, "bootstrap"))
  end

  # 2節: C0→C1→C2→C3 の手順。まだ存在しない段階は「未実装」と明記する。
  def test_bootstrap_readme_lists_generations_and_marks_unimplemented
    text = read("bootstrap/README.md")
    %w[C0 C1 C2 C3].each { |gen| assert_match(/^##+ .*#{gen}/, text, "section for #{gen}") }
    sections = text.split(/^(?=## )/)
    %w[C1 C2 C3].each do |gen|
      section = sections.find { |s| s.start_with?("## #{gen}") || s =~ /\A##+ .*#{gen}/ }
      assert section, gen
      assert_includes section, "未実装", "#{gen} must be marked 未実装"
    end
    assert_includes text, "固定点"
    assert_includes text, "compiler/main.lm"
  end

  # CLAUDE.md 第3節: 存在しないコマンドを成功と書かない。compiler/main.lm は Issue #62(SH2)で入口だけ作られた。
  # 実在するので「存在しない」とは書かず、中身(Lexer以降)が未実装であることと、tokens/ast が未対応表示であることを書く。
  def test_bootstrap_readme_describes_c1_entry_honestly
    assert File.exist?(File.join(ROOT, "compiler/main.lm"))
    readme = read("bootstrap/README.md")
    refute_match(%r{compiler/main\.lm[^\n]*まだ存在しない}, readme)
    assert_match(/Lexer[^\n]*未実装/, readme)
    assert_match(/未対応と表示/, readme)
  end

  # 4節: C0の機能(モジュール)単位の表。Lexer だけが移植済み(Issue #65。差分テストで一致、制約を理由に記録)、Parser は前半だけ
  # 部分的に移植(Issue #66。下の別のテスト)で、残りは未移植、理由つき。Verifier は Issue #81(ADR 0108)で全部を移したので、
  # この表から外し、下の「移植済みの行」のテストで差分テストの根拠と制約を検査する。
  C0_MODULES = %w[Resolver Loader TypeChecker Compiler Serializer VM Heap Evaluator HIR MIR
                  Host].freeze

  def status_rows
    rows = read("docs/selfhost/status.md").lines.grep(/\A\|/).map { |l| l.split("|").map(&:strip).reject(&:empty?) }
    rows.reject { |r| r.first =~ /\A(機能|-+)/ }
  end

  def test_status_table_covers_c0_modules_all_unported_with_reasons
    C0_MODULES.each do |name|
      row = status_rows.find { |r| r.first.include?(name) }
      assert row, "status.md has no row for #{name}"
      assert_includes row[1], "未移植", name
      refute_includes row[1], "移植済み", name
      assert_operator row[2].to_s.length, :>, 0, "reason for #{name}"
    end
  end

  # 4節: Parser は前半・後半とも移植した(Issue #66、ADR 0083・0084)。「移植済み」は差分テストで一致したときだけなので、行は差分テストの
  # 根拠と制約(VM の呼出し深さによる入れ子の上限、型パラメータ境界 #73 が未対応)を理由に持つ。
  def test_status_table_marks_the_parser_as_ported_with_the_differential_evidence_and_constraints
    row = status_rows.find { |r| r.first.start_with?("Parser") }
    assert_includes row[1], "移植済み"
    refute_includes row[1], "部分的"
    %w[差分テスト 制約 struct case #73 LUMA-R002].each { |word| assert_includes row[2], word }
  end

  # 4節: 「移植済み」は差分テストで一致したときだけ。SH2 完了(Issue #67)で、フロントエンド(Lexer・Parser・診断・Span)の行が移植済みになった。
  # どの行も一致の根拠(差分テスト)を持ち、Lexer と Parser の行は制約も持つ。それ以外(SH3 以降)の行は移植済みと言わない。
  # ただし Verifier は、Issue #81(ADR 0108)で C0 の命令66個・全部の表・型を移し、差分テストで一致したので、移植済み(制約つき)。
  def test_status_table_marks_only_the_front_end_and_the_verifier_as_ported_with_their_evidence
    ported = %w[Lexer Parser 診断 Span Verifier]
    ported.each do |name|
      row = status_rows.find { |r| r.first.start_with?(name) }
      assert row, name
      assert_includes row[1], "移植済み", name
      assert_includes row[2], "差分テスト", name
      assert_includes row[2], "制約", name if %w[Lexer Parser Verifier].include?(name)
    end
    status_rows.reject { |r| ported.any? { |name| r.first.start_with?(name) } }.each do |other|
      refute_match(/\A移植済み/, other[1].to_s, other.first)
    end
  end

  # 4節・7節: C0の `.lbc` 決定性とexecの非読込みは、C0側の前提として記録する。
  def test_status_mentions_spec_and_ruby_parts_that_stay
    text = read("docs/selfhost/status.md")
    assert_includes text, "docs/spec/self_hosting.md"
    assert_includes text, "Ruby製のまま"
  end

  # 教材・README・診断一覧・ADR。
  def test_lesson_adr_and_readme_updated
    assert_includes read("docs/lessons/sh0-bootstrap.md"), "固定点"
    assert_includes read("docs/adr/0068-sh0-base-impl.md"), "暫定"
    assert_includes read("README.md"), "ADR 0068"
  end
end

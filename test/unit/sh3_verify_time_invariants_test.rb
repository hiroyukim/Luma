# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "diff_harness"
require "diff_sh3_verify_inputs"
require "diff_sh3_verify_full_inputs"
require "diff_sh3_verify_mutations"
require "diff_sh3_verify_full_mutations"

# Issue #105 の追加範囲(Verifier の差分・変異テストの短縮。ADR 0118): 時間を縮めても、検出力(入力・命令・code・変異の登録簿)が
# 減らないことを固定する。件数は短縮の前(main 037a80a)の値。増えるのはよいが、減らしてはいけない(下限)。
# 根拠: Issue #105 の範囲の追加(入力・命令・V001〜V018・B002〜B004・変異の全件検出を保つ)、docs/test-time.md、CLAUDE.md 4節。
class SH3VerifyTimeInvariantsTest < Minitest::Test
  F = DiffSh3VerifyFullInputs
  V = DiffSh3VerifyInputs
  FM = DiffSh3VerifyFullMutations
  VM = DiffSh3VerifyMutations
  ROOT = File.expand_path("../..", __dir__)

  # 入力の件数と、名前の一意性(名前の重複は、片方の入力を黙って消す)。
  def test_input_corpora_keep_their_sizes_and_unique_names
    assert_operator F.corpus.size, :>=, 524
    assert_operator V.corpus.size, :>=, 117
    assert_equal F.corpus.size, F.corpus.map(&:name).uniq.size
    assert_equal V.corpus.size, V.corpus.map(&:name).uniq.size
  end

  # 命令の網羅(C0 の Verifier が知る命令すべて)。診断の code(V001〜V018・B002〜B004。V006 は .lbc では起きない)は次のテスト。
  def test_corpora_keep_opcode_coverage
    all = F.corpus + V.corpus
    ops = all.flat_map do |c|
      Luma::Bytecode::Serializer.decode(c.text)[0].instructions.map(&:opcode)
    rescue Luma::CompileError
      []
    end.uniq
    assert_empty Luma::Bytecode::Verifier::Structure::SHAPES.keys - ops
    assert_operator Luma::Bytecode::Verifier::Structure::SHAPES.size, :>=, 70
  end

  def test_corpora_keep_diagnostic_code_coverage
    codes = (F.corpus + V.corpus).filter_map(&:code).uniq
    (1..18).reject { |n| n == 6 }.each { |n| assert_includes codes, format("LUMA-V%03d", n) }
    %w[LUMA-B002 LUMA-B003 LUMA-B004].each { |c| assert_includes codes, c }
  end

  # 変異の登録簿(C1 側・C0 側)の件数。全件が検出されること自体は、変異ごとのテストが検査する。
  def test_mutation_catalogs_keep_their_sizes_and_reference_existing_inputs
    assert_operator FM::LIST.size, :>=, 73
    assert_operator FM::C0_LIST.size, :>=, 44
    assert_operator VM::LIST.size, :>=, 38
    assert_operator VM::C0_LIST.size, :>=, 10
    known = (F.corpus + V.corpus).map(&:name)
    assert_empty (FM.input_names + VM.input_names) - known
    assert_operator FM.input_names.size, :>=, 116
    assert_operator VM.input_names.size, :>=, 41
  end

  # 常駐の C1 は YJIT で動かす(ADR 0118 決定1)。VM の命令の繰り返しが主なので、YJIT で約3割縮む。使えない構成では何もしない。
  def test_c1_worker_enables_yjit_when_available
    text = File.read(File.join(ROOT, "test/c1_worker.rb"), encoding: Encoding::UTF_8)
    assert_match(/RubyVM::YJIT\.enable if defined\?\(RubyVM::YJIT\)/, text)
  end

  # ADR 0118 は、状態(暫定、ユーザー承認待ち / 承認済み)のどちらでも通る。
  def test_adr_0118_exists_with_a_known_state
    text = File.read(Dir.glob(File.join(ROOT, "docs/adr/0118-*.md")).fetch(0), encoding: Encoding::UTF_8)
    assert_match(/状態: (暫定|承認済み|自動承認済み)/, text)
  end
end

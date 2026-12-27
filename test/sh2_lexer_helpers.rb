# frozen_string_literal: true

require "test_helper"
require "diff_harness"
require "diff_lexer_inputs"
require "tmpdir"

# Issue #65(SH2)のテストで共有する補助。C1(compiler/main.lm の .lbc)を1回だけ作り、別プロセスで tokens を動かす。
module SH2LexerHelpers
  H = DiffHarness
  D = DiffLexerInputs
  COMPILER = File.join(LumaTestHelper::ROOT, "compiler")

  def self.included(base)
    base.extend(ClassMethods)
  end

  # テストクラスごとにビルドする(クラスをまたぐ共有状態にしない)。
  module ClassMethods
    def lbc = H::Memo.fetch([:lbc, self]) { H::C1Build.build(COMPILER, File.join(Dir.mktmpdir, "c1.lbc")) }
  end

  def c1_runner = H::Runners.c1(self.class.lbc)

  # テストクラスをまたいで、同じ入力(パスと内容)の C0 は1回だけ走らせる(Issue #84、ADR 0090)。
  def c0_runner = H::Runners.shared_c0

  # テキストを一時ファイルへ書いて C1 の結果 [stdout, stderr, 終了コード] を得る。診断に出るパスは in.lm にそろえる。
  def c1_on(text, *mode)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "in.lm")
      File.binwrite(path, text)
      out, err, code = c1_runner.call(mode.empty? ? ["tokens"] : mode, path)
      [out, err.gsub(path, "in.lm"), code]
    end
  end

  def types_of(out) = out.lines.map { |l| l.split.first }
end

# frozen_string_literal: true

# Issue #64: 差分テストの起動。`ruby -Itest test/diff_main.rb short|full|mutate`。Rake はこれを呼ぶだけ(処理の実体は diff_harness.rb)。
# 全件一致のときだけ終了コード0。未対応・不一致・読込み失敗・0件は1。
require "diff_harness"

H = DiffHarness
COMPILER = File.join(H::ROOT, "compiler")

def build_c1(dir = COMPILER) = H::C1Build.build(dir, File.join(Dir.mktmpdir("luma-c1"), "c1.lbc"))

def run_corpus(inputs, lbc, base: H::Runners.c0, modes: H::MODES)
  H.compare(inputs, c0: base, c1: H::Runners.c1(lbc), modes: modes)
end

# 変異テスト(Issue #65・#66): C1 の Lexer・Parser へ誤りを入れ、差分テストの不一致が増えることを確かめる。C0 の結果は変異で
# 変わらないので覚えて使い回す。コーパスと形態は変異の対象ごと: Lexer は tokens 系と ast 系の4形態、Parser は ast 系の2形態
# (Parser の変異は tokens の出力に出ない。ADR 0083)。
def suites(base)
  {
    lexer: [H::Corpus.mutation(root: H::ROOT), H::MODES],
    parser: [H::Corpus.parser_mutation(root: H::ROOT), H::AST_MODES],
    parser_back: [H::Corpus.parser_mutation(root: H::ROOT, back: true), H::AST_MODES]
  }.transform_values do |corpus, modes|
    { corpus: corpus, modes: modes, baseline: run_corpus(corpus, build_c1, base: base, modes: modes) }
  end
end

def mutate
  base = H::Runners.memoize(H::Runners.c0)
  suites = suites(base)
  suites.each { |name, s| puts "基準(#{name}): #{s[:baseline]}" }
  if H::Mutation::CATALOG.empty?
    warn "変異が登録されていない。未実施で、成功にしない。"
    return 1
  end
  missed = H::Mutation::CATALOG.reject { |m| mutation_detected?(m, suites[m.suite], base) }
  missed.each { |m| warn "未検出: #{m.name}" }
  missed.empty? && suites.values.all? { |s| s[:baseline].ok? } ? 0 : 1
end

def mutation_detected?(mutation, suite, base)
  Dir.mktmpdir("luma-mutant") do |dir|
    mutation.apply(COMPILER, dir)
    mutated = run_corpus(suite[:corpus], build_c1(dir), base: base, modes: suite[:modes])
    detected = H::Mutation.detected?(baseline: suite[:baseline], mutated: mutated)
    puts "変異 #{mutation.name}: #{detected ? '検出' : '未検出'}"
    detected
  end
end

kind = ARGV.first
case kind
when "short", "full"
  corpus = kind == "short" ? H::Corpus.short(root: H::ROOT) : H::Corpus.full(root: H::ROOT)
  report = run_corpus(corpus, build_c1)
  puts report
  exit(report.ok? ? 0 : 1)
when "mutate" then exit(mutate)
else
  warn "usage: ruby -Itest test/diff_main.rb short|full|mutate"
  exit 2
end

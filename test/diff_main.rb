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

# 変異テスト(Issue #65): Lexer の誤りを入れ、tokens・tokens --json の差分が増えることを確かめる。Parser(#66 以降)が入るまで、
# 比べる形態は tokens 系だけ(ast は未対応のままで、基準が全件一致にならない)。C0 の結果は変異で変わらないので覚えて使い回す。
def mutate
  corpus = H::Corpus.mutation(root: H::ROOT)
  base = H::Runners.memoize(H::Runners.c0)
  baseline = run_corpus(corpus, build_c1, base: base, modes: H::TOKEN_MODES)
  puts "基準: #{baseline}"
  if H::Mutation::CATALOG.empty?
    warn "変異が登録されていない。未実施で、成功にしない。"
    return 1
  end
  missed = H::Mutation::CATALOG.reject { |m| mutation_detected?(m, corpus, baseline, base) }
  missed.each { |m| warn "未検出: #{m.name}" }
  missed.empty? && baseline.ok? ? 0 : 1
end

def mutation_detected?(mutation, corpus, baseline, base)
  Dir.mktmpdir("luma-mutant") do |dir|
    mutation.apply(COMPILER, dir)
    mutated = run_corpus(corpus, build_c1(dir), base: base, modes: H::TOKEN_MODES)
    detected = H::Mutation.detected?(baseline: baseline, mutated: mutated)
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

# frozen_string_literal: true

# Issue #64: 差分テストの起動。`ruby -Itest test/diff_main.rb short|full|mutate`。Rake はこれを呼ぶだけ(処理の実体は diff_harness.rb)。
# 全件一致のときだけ終了コード0。未対応・不一致・読込み失敗・0件は1。
require "diff_harness"

H = DiffHarness
COMPILER = File.join(H::ROOT, "compiler")

def build_c1(dir = COMPILER) = H::C1Build.build(dir, File.join(Dir.mktmpdir("luma-c1"), "c1.lbc"))

def run_corpus(inputs, lbc) = H.compare(inputs, c0: H::Runners.c0, c1: H::Runners.c1(lbc))

def mutate
  corpus = H::Corpus.short(root: H::ROOT)
  baseline = run_corpus(corpus, build_c1)
  puts "基準: #{baseline}"
  if H::Mutation::CATALOG.empty?
    warn "変異が登録されていない(C1にLexer・Parserが入ってから、H::Mutation::CATALOG へ足す)。未実施で、成功にしない。"
    return 1
  end
  missed = H::Mutation::CATALOG.reject { |m| mutation_detected?(m, corpus, baseline) }
  missed.each { |m| warn "未検出: #{m.name}" }
  missed.empty? && baseline.ok? ? 0 : 1
end

def mutation_detected?(mutation, corpus, baseline)
  Dir.mktmpdir("luma-mutant") do |dir|
    mutation.apply(COMPILER, dir)
    mutated = run_corpus(corpus, build_c1(dir))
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

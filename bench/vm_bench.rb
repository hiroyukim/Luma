# frozen_string_literal: true

# 使い方: ruby --disable-gems -Ilib bench/vm_bench.rb [--runs N] [--yjit] [--json]
# VM の実行だけを、同じプロセスの中で測る開発道具(起動・コンパイルの時間を含めない。Issue #90、ADR 0125)。
# bench/workloads と bench/vm_workloads の固定ワークロードを、バイトコードに直してから VM.run を runs 回測り、
# 最小の秒数と、1秒あたりの命令数(命令数は --trace の行数と同じ。別の1回で数える)を出す。
# 言語本体は、通常の入口(require "luma")で読む。
require "luma"
require "optparse"
require "json"

options = { runs: 5 }
OptionParser.new do |o|
  o.on("--runs N", Integer) { |v| options[:runs] = v }
  o.on("--json") { options[:json] = true }
  o.on("--only NAME") { |v| options[:only] = v } # ワークロードのファイル名(例: fib.lm)だけを測る
end.parse!

# 命令数を数えるための、trace の代わりの出力先(行数だけを数える)。
class LineCounter
  attr_reader :lines

  def initialize = @lines = 0

  def puts(_line) = @lines += 1
end

def compile(path)
  text = File.read(path)
  source = Luma::SourceFile.new(path: File.basename(path), text: text)
  loader = Luma::Loader.new(file_system: Luma::Host::FileSystem.new)
  ast = loader.load(source).program
  typed = Luma::TypeChecker.new.check(ast)
  Luma::Compiler.new.compile(typed)
end

root = File.expand_path("..", __dir__)
files = Dir[File.join(root, "bench", "workloads", "*.lm")] + Dir[File.join(root, "bench", "vm_workloads", "*.lm")]
files = files.select { |f| File.basename(f) == options[:only] } if options[:only]
results = files.sort.to_h do |path|
  program = compile(path)
  counter = LineCounter.new
  Luma::VM.new(trace: counter).run(program)
  samples = Array.new(options[:runs]) do
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Luma::VM.new.run(program)
    Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
  end
  best = samples.min
  [File.basename(path), { "seconds" => best, "instructions" => counter.lines, "ips" => (counter.lines / best).round }]
end

if options[:json]
  puts JSON.pretty_generate(results)
else
  results.each do |name, r|
    puts format("%-18s %8.4fs  %9d instr  %9d instr/s", name, r["seconds"], r["instructions"], r["ips"])
  end
end

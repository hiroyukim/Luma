# frozen_string_literal: true

# Issue #104: C1(Luma製コンパイラ)の `build` が、入力の大きさ(読むファイルの数)に対して、時間・メモリ・命令数・確保量を
# どう使うかを測る(診断と回帰の道具。結果は docs/selfhost/c1-scale.md)。
# 使い方: ruby bench/c1_scale.rb [--files 6,15,34] [--c1 PATH.lbc] [--json OUT] [--by-function] [--compare-c0]
# 測り方: C1 の .lbc を C0 の VM で、1回の `build` ごとに新しい VM・Heap で動かす(プロセス内)。段階の境界は、段階の入口の関数の呼出し
# (bench/c1_scale/probe.rb)。メモリ上限は呼出し側が `ulimit -v` で付ける(測定中は他の重い処理を並列で走らせない)。
# 開発道具なので lib/ には入れない。
require "optparse"
require "json"
require "tmpdir"
require "fileutils"
require "stringio"
$LOAD_PATH.unshift(File.expand_path("../lib", __dir__))
require "luma"
require_relative "c1_scale/probe"
require_relative "c1_scale/closure"

module C1Scale
  DEFAULT_FILES = [3, 6, 10, 14, 18, 22, 26, 30, 34].freeze
  Entry = Struct.new(:name, :path, :files, :requires)

  # 測定の1回分。入口 entry を C1 の build で動かして、行(Hash)を返す。
  class Runner
    def initialize(program:, scratch:, closure:, options:)
      @program = program
      @scratch = scratch
      @closure = closure
      @options = options
    end

    def run(entry)
      write_entry(entry)
      out = File.join(@scratch, "out.lbc")
      vm, heap, stderr, start, finish = execute(entry, out)
      row = summarize(entry, vm, heap, [start, finish], out)
      row[:stderr] = stderr.string[0, 200]
      row[:identical_to_c0] = same_as_c0?(entry, out) if @options[:compare] && File.exist?(out)
      row[:top_functions] = top_functions(vm) if @options[:by_function]
      FileUtils.rm_f(out)
      row
    end

    private

    def write_entry(entry)
      return if entry.name == "main"

      requires = entry.requires.map { |name| %(require "#{name}") }.join("\n")
      File.write(entry.path, "#{requires}\nrequire \"std/error\"\ndef main: Result[Unit, Error]\n  Ok(())\nend\n")
    end

    def execute(entry, out)
      GC.start
      heap = Luma::Heap.new
      stderr = StringIO.new
      args = ["build", entry.path, "-o", out]
      fds = Luma::Host::Fds.new(stdout: StringIO.new, stderr: stderr, args: args)
      vm = Class.new(Luma::VM) { include Probe }.new(heap: heap, fds: fds)
      vm.probe_start(by_module: @options[:by_module], by_function: @options[:by_function])
      start = vm.snapshot
      vm.run(@program)
      [vm, heap, stderr, start, vm.snapshot]
    end

    def summarize(entry, machine, heap, bounds, out_path)
      start, finish = bounds
      stages = stage_table(machine.marks + [[:end, finish]])
      { entry: entry.name, files: entry.files, **sizes(entry, out_path), **heap_numbers(heap), stages: stages,
        instructions: finish[:instructions] - start[:instructions], seconds: (finish[:time] - start[:time]).round(2),
        rss_peak_mb: stages.values.map { |stage| stage[:rss_peak_mb] }.max, **vm_numbers(machine) }
    end

    def sizes(entry, out_path)
      { source_bytes: @closure.bytes(entry.requires) + File.size?(entry.path).to_i, out_bytes: File.size?(out_path) }
    end

    def vm_numbers(machine)
      { peak_stack: machine.peak_stack, peak_frames: machine.peak_frames,
        by_module: machine.by_module.sort_by { |_, count| -count }.first(12).to_h }
    end

    def heap_numbers(heap)
      { allocations: heap.stats.allocations, collections: heap.stats.collections, gc_scanned: heap.stats.scanned,
        peak_live_objects: heap.stats.cycles.map(&:before).max || 0, final_live_objects: heap.size }
    end

    def stage_table(marks)
      stages = {}
      marks.each_cons(2) do |(name, from), (_, upto)|
        stage = (stages[name] ||= Hash.new(0))
        %i[instructions allocations collections time].each { |key| stage[key] += upto[key] - from[key] }
        stage.merge!(live_after: upto[:live_objects], rss_after_mb: upto[:rss_kb] / 1024,
                     rss_peak_mb: upto[:hwm_kb] / 1024)
      end
      stages
    end

    def top_functions(machine)
      grouped = machine.by_function.group_by { |(stage, _), _| stage }
      grouped.transform_values do |list|
        list.sort_by { |_, count| -count }.first(8).map { |(_, name), count| [name, count] }
      end
    end

    def same_as_c0?(entry, out)
      c0_out = File.join(@scratch, "c0.lbc")
      Luma::CLI.new(["build", entry.path, "-o", c0_out], stdout: StringIO.new, stderr: StringIO.new).run
      File.binread(c0_out) == File.binread(out)
    ensure
      FileUtils.rm_f(c0_out)
    end
  end

  # 目標のファイル数に最も近い閉包を持つモジュールを入口にする(34 以上は compiler/main.lm の木全体)。
  def self.pick_entries(wanted, closure, scratch)
    candidates = Dir.glob("compiler/*.lm").map { |f| File.basename(f, ".lm") }.reject { |name| name == "main" }
    counted = candidates.map { |name| [name, closure.files([name]).length + 1] }
    wanted.map { |n| entry_for(n, counted, closure, scratch) }.uniq(&:name)
  end

  def self.entry_for(wanted, counted, closure, scratch)
    if wanted >= 34
      return Entry.new("main", File.join(scratch, "cc", "main.lm"), closure.files(["cli"]).length + 1, ["cli"])
    end

    name, count = counted.min_by { |candidate, size| [(size - wanted).abs, candidate] }
    Entry.new(name, File.join(scratch, "cc", "entry_#{name}.lm"), count, [name])
  end

  def self.report(results)
    header = %w[entry files bytes instructions allocs gcs peak_live sec rssMB]
    puts format("%-10s %5s %9s %13s %11s %5s %10s %8s %7s", *header)
    results.each do |row|
      puts format("%-10s %5d %9d %13d %11d %5d %10d %8.1f %7d",
                  *row.values_at(:entry, :files, :source_bytes, :instructions, :allocations, :collections,
                                 :peak_live_objects, :seconds, :rss_peak_mb))
    end
  end

  def self.parse(argv)
    options = { by_module: true }
    OptionParser.new do |o|
      o.on("--files LIST") { |v| options[:files] = v.split(",").map(&:to_i) }
      o.on("--c1 PATH") { |v| options[:c1] = v }
      o.on("--json OUT") { |v| options[:json] = v }
      o.on("--no-by-module") { options[:by_module] = false }
      o.on("--by-function", "段階ごとの、命令数の多い関数(自分自身の命令だけ)も出す") { options[:by_function] = true }
      o.on("--compare-c0", "C1 の .lbc を、C0 の build と(バイト単位で)比べる") { options[:compare] = true }
    end.parse!(argv)
    options
  end

  def self.prepare(options, scratch)
    FileUtils.mkdir_p(File.join(scratch, "cc"))
    FileUtils.cp(Dir.glob("compiler/*.lm"), File.join(scratch, "cc"))
    c1 = options[:c1] || File.join(scratch, "c1.lbc")
    unless options[:c1]
      status = Luma::CLI.new(["build", "compiler/main.lm", "-o", c1], stdout: StringIO.new, stderr: StringIO.new).run
      abort "C1 のビルドに失敗" unless status.zero?
    end
    program, = Luma::Bytecode::Serializer.decode(File.read(c1))
    Luma::Bytecode::Verifier.new.verify(program)
    program
  end

  def self.measure(options, scratch)
    closure = Closure.new(File.join(scratch, "cc"), File.expand_path("stdlib"))
    runner = Runner.new(program: prepare(options, scratch), scratch: scratch, closure: closure, options: options)
    pick_entries(options[:files] || DEFAULT_FILES, closure, scratch).map do |entry|
      runner.run(entry).tap { |row| warn row.except(:stages, :by_module, :top_functions).inspect }
    end
  end

  def self.main(argv)
    options = parse(argv)
    Dir.chdir(File.expand_path("..", __dir__))
    scratch = Dir.mktmpdir("luma-104-")
    at_exit { FileUtils.remove_entry(scratch) if File.directory?(scratch) }
    results = measure(options, scratch)
    File.write(options[:json], JSON.pretty_generate(results)) if options[:json]
    report(results)
  end
end

C1Scale.main(ARGV) if $PROGRAM_NAME == __FILE__

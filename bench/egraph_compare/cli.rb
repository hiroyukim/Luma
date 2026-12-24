# frozen_string_literal: true

require "optparse"

module EGraphCompare
  module_function

  def option_parser(options)
    OptionParser.new do |o|
      o.on("--max-nodes N", Integer) { |v| options[:limits][:max_nodes] = v }
      o.on("--max-iterations N", Integer) { |v| options[:limits][:max_iterations] = v }
      o.on("--max-time-ms N", Integer) { |v| options[:limits][:max_time_ns] = v * 1_000_000 }
      o.on("--time") { options[:time] = true }
      o.on("--runs N", Integer) { |v| options[:runs] = v }
      o.on("--warmup N", Integer) { |v| options[:warmup] = v }
    end
  end

  def parse_options(argv)
    options = { limits: {}, runs: 21, warmup: 3, time: false }
    paths = option_parser(options).parse(argv)
    raise OptionParser::InvalidArgument, "FILE is required" unless paths.size == 1

    defaults = EG::Pass::DEFAULT_LIMITS
    given = { max_nodes: defaults.max_nodes, max_iterations: defaults.max_iterations,
              max_time_ns: defaults.max_time_ns }.merge(options[:limits])
    options.merge(path: paths.first, limits: EG::Limits.new(**given))
  end

  def main(argv, stdout: $stdout, stderr: $stderr)
    options = parse_options(argv)
    text = File.read(options[:path])
    stdout.puts(format_report(analyze(text, limits: options[:limits])))
    stdout.puts(options[:time] ? format_timing(Timing.measure(text, runs: options[:runs], warmup: options[:warmup],
                                                                    limits: options[:limits])) : NOT_MEASURED)
    0
  rescue OptionParser::ParseError, ArgumentError, SystemCallError => e
    stderr.puts("egraph_compare: #{e.message}")
    1
  rescue Luma::CompileError => e
    stderr.puts(e.diagnostic.format(Luma::SourceFile.new(path: options[:path], text: text)))
    2
  end

  NOT_MEASURED = "実行時間: 未計測(--time で計測する。この表から速度の優劣は主張しない)"
end

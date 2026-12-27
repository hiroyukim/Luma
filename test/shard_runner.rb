# frozen_string_literal: true

require "etc"
require "open3"
require "rbconfig"

# Issue #84(開発基盤、ADR 0090): test/run.rb がテストファイルを別Rubyプロセスへ分けて走らせる(独立プロセス・独立状態)。
# 分けても、実行するファイルの集合・出力の順序(分割順)・集計・失敗の扱いは変わらない。標準ライブラリだけ(Open3・Etc)。
# 子は `LUMA_TEST_FILES`(改行区切り)のファイルだけを、ふつうの run.rb と同じ手順(固定seed・読込失敗は非0)で走らせる。
module ShardRunner # rubocop:disable Metrics/ModuleLength -- 分割・実行・集計・表示を1か所に置く
  SUMMARY = /^(\d+) runs, (\d+) assertions, (\d+) failures, (\d+) errors, (\d+) skips/

  # 重くて単独で走らせるファイル(名前順の分割では先頭に並べ、並列度いっぱいで始める)。順序の目安だけで、集合は変えない。
  HEAVY = %w[sh2_parser_corpus_test sh2_lexer_mutation_test sh2_parser_mutation_test sh2_lexer_corpus_test
             sh2_parser_expectations_test sh2_completion_test diff_short_cli_test lbc_cli_test sh2_main_cli_test
             sh2_lexer_cli_test sh2_parser_back_half_test].freeze

  # files: 子が走らせたファイル、status: 終了コード、output: 標準出力と標準エラー、summary: 集計行(無ければ nil)。
  Outcome = Struct.new(:files, :status, :output, :summary, :seconds, keyword_init: true)
  Total = Struct.new(:counts, :passed, keyword_init: true)

  module_function

  # 並列度。既定は機体のコア数。LUMA_TEST_JOBS(正の整数)で上書きする。1なら分けない(従来どおり1プロセス)。
  def jobs(env = ENV)
    raw = env["LUMA_TEST_JOBS"]
    return [Etc.nprocessors, 1].max if raw.nil?
    raise ArgumentError, "LUMA_TEST_JOBS は正の整数: #{raw.inspect}" unless raw.match?(/\A[1-9]\d*\z/)

    raw.to_i
  end

  def test_files(root) = Dir.glob("test/**/*_test.rb", base: root).sort.map { |f| File.join(root, f) }

  # 重いファイルは単独(名前順)、残りは名前順に同じ大きさのかたまりへ。かたまりの数は jobs の3倍まで(起動費用と偏りの折り合い)。
  # 同じ入力は同じ分割になる(入力の並びに依らない)。
  # 別のテストファイルを require するファイルは、そのファイルと同じ子へ入れる(別々の子だと、同じテストが2回走る)。
  def chunks(files, jobs)
    sorted = files.sort
    return [] if sorted.empty?
    return [sorted] if jobs <= 1

    heavy, light = dependency_groups(sorted).partition { |g| heavy_rank(g) }
    heavy.sort_by { |g| heavy_rank(g) } + slice_evenly(light, jobs * 3).map(&:flatten)
  end

  # 重いファイルを含むかたまりの順位(含まなければ nil)。
  def heavy_rank(group) = group.filter_map { |f| HEAVY.index(File.basename(f, ".rb")) }.min

  REQUIRED_TEST = /^\s*require(?:_relative)?\s+"([^"]*_test)"/

  # 名前順の並びを保ったまま、require で結ばれたテストファイルを1つのかたまり(配列)にする。
  def dependency_groups(sorted)
    by_base = sorted.to_h { |f| [File.basename(f, ".rb"), f] }
    group_of = sorted.to_h { |f| [f, [f]] }
    sorted.each do |f|
      required_tests(f).filter_map { |name| by_base[name] }.each { |target| merge_groups(group_of, f, target) }
    end
    group_of.values.uniq(&:object_id).sort_by(&:first)
  end

  def merge_groups(group_of, first, second)
    return if group_of[first].equal?(group_of[second])

    merged = (group_of[first] + group_of[second]).sort
    merged.each { |m| group_of[m] = merged }
  end

  # ファイルが require するテストファイルの名前(拡張子なし)。読めないファイルは無いものとして扱う。
  def required_tests(file)
    return [] unless File.file?(file)

    File.read(file, encoding: "UTF-8").scan(REQUIRED_TEST).flatten.map { |name| File.basename(name) }
  end

  def slice_evenly(list, parts)
    return [] if list.empty?

    parts = [parts, list.size].min
    size, extra = list.size.divmod(parts)
    start = 0
    Array.new(parts) do |i|
      len = size + (i < extra ? 1 : 0)
      list[start, len].tap { start += len }
    end
  end

  def parse_summary(output)
    m = output.match(SUMMARY)
    return nil unless m

    %i[runs assertions failures errors skips].zip(m.captures.map(&:to_i)).to_h
  end

  # command: 子のコマンド(配列)。env: 子へ足す環境変数。chdir: 子の作業ディレクトリ。結果は chunks の順(完了順ではない)。
  def run(files, jobs:, command:, env: {}, chdir: Dir.pwd)
    queue = Queue.new
    chunk_list = chunks(files, jobs)
    chunk_list.each_index { |i| queue << i }
    outcomes = Array.new(chunk_list.size)
    workers = Array.new([jobs, chunk_list.size].min) do
      Thread.new do
        loop do
          i = begin
            queue.pop(true)
          rescue ThreadError
            break
          end
          outcomes[i] = run_child(chunk_list[i], command, env, chdir)
        end
      end
    end
    workers.each(&:join)
    outcomes
  end

  def run_child(chunk, command, env, chdir)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    output, status = Open3.capture2e(env.merge("LUMA_TEST_FILES" => chunk.join("\n")), *command, chdir: chdir)
    seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
    Outcome.new(files: chunk, status: status.exitstatus || 1, output: output, summary: parse_summary(output),
                seconds: seconds)
  end

  # 全体の合否: 全ての子が0で終わり、集計行があり、失敗・エラーが0で、実行数が1件以上のときだけ合格。
  def aggregate(outcomes)
    keys = %i[runs assertions failures errors skips]
    counts = keys.to_h { |k| [k, outcomes.sum { |o| o.summary ? o.summary[k] : 0 }] }
    Total.new(counts: counts, passed: !outcomes.empty? && outcomes.all? { |o| ok?(o) } && counts[:runs].positive?)
  end

  # 表示。失敗した子(非0・集計行なし・失敗あり)は、ファイル名と全出力を、分割順に。成功した子の出力は verbose のときだけ。
  def report(outcomes, verbose:)
    parts = outcomes.filter_map do |o|
      next unless verbose || !ok?(o)

      names = o.files.map { |f| File.basename(f) }.join(" ")
      "== #{names} (exit #{o.status}, #{format('%.1f', o.seconds || 0)}s)\n#{o.output}"
    end
    total = aggregate(outcomes).counts
    parts << "#{total[:runs]} runs, #{total[:assertions]} assertions, #{total[:failures]} failures, " \
             "#{total[:errors]} errors, #{total[:skips]} skips"
    "#{parts.join("\n")}\n"
  end

  # 成功した子。-n(名前の絞り込み)で、その子のファイルに該当が無いと Minitest は非0で終わる(「Nothing ran for filter」)。
  # 実行数0・失敗0でこの表示があるときだけ、成功とみなす(全体の0件は aggregate が失敗にする)。
  def ok?(outcome)
    summary = outcome.summary
    return false unless summary && summary[:failures].zero? && summary[:errors].zero?

    outcome.status.zero? || (summary[:runs].zero? && outcome.output.include?(NOTHING_RAN))
  end

  NOTHING_RAN = "Nothing ran for filter"
end

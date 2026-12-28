# frozen_string_literal: true

require "open3"
require "etc"
require "digest/sha2"
require "rbconfig"
require "tmpdir"
require "fileutils"
require_relative "diff_lexer_inputs"
require_relative "diff_lexer_mutations"
require_relative "diff_parser_inputs"
require_relative "diff_parser_mutations"
require_relative "diff_mutation_hints"

# Issue #64(SH2): C0(Ruby製)とC1(Luma製、compiler/main.lm)の観察結果を比べる差分テストの基盤。
# 根拠: docs/spec/self_hosting.md 7節(SH2)・8節(差分テスト・変異テスト)、ADR 0076。
# テスト専用の道具なので test/ に置く(bin/・lib/・compiler/ は読み込まない側)。実行器は呼出し可能オブジェクトで、
# テストでは偽のコマンド出力に差し替える。
module DiffHarness
  ROOT = File.expand_path("..", __dir__)

  # 比べる4形態(受け入れ条件2)。build/run の比較は SH3(範囲外)。
  MODES = [["tokens"], ["tokens", "--json"], ["ast"], ["ast", "--json"]].freeze

  # Parser の変異は tokens の出力に出ない(トークン列は Lexer だけで決まる)ので、変異テストでは ast 系の2形態だけを比べる(ADR 0083)。
  AST_MODES = [["ast"], ["ast", "--json"]].freeze

  # 実行器が結果を得られない(C1が作れない、結果の形が違う等)。差分ではなく、比較できなかったこと。
  class LoadFailure < StandardError; end

  # scope: :out は「C1 の Parser がまだ移植していない構文を含む」入力。C1 は未対応と明示して非0で終わってよい(ADR 0083)。
  # Parser 後半(ADR 0084)で移植が揃ったので、今の入力は全て :in。nil と :in は範囲内で、C0 と完全に一致しなければならない。
  Input = Struct.new(:name, :path, :kind, :scope, keyword_init: true)

  Result = Struct.new(:input, :mode, :status, :fields, :detail, keyword_init: true)

  # 入力コーパス。順序は固定(種別ごとに並べ、種別内は名前順)。
  module Corpus # rubocop:disable Metrics/ModuleLength -- 入力の種類ごとの組み立てを1か所に置く
    SEED = 42
    SHORT_EXAMPLES = %w[examples/arithmetic.lm examples/functions.lm examples/strings.lm examples/enums.lm
                        examples/lines/main.lm].freeze

    # 意図的な字句エラー(L)・構文エラー(P)と、多バイト文字を含む入力。診断のcode・位置・文言を比べる。
    ERROR_SOURCES = {
      "unexpected_char" => "def main: Int\n  x = 1 @ 2\n  x\nend\n",
      "unterminated_string" => "def main: Int\n  s = \"abc\n  0\nend\n",
      "syntax_paren" => "def main: Int\n  x = (1 + \n  x\nend\n",
      "multibyte_unexpected" => "# 日本語のコメント\ndef main: Int\n  s = \"あ\" @ 1\n  0\nend\n",
      "crlf_unexpected" => "def main: Int\r\n  y = 2 @ 3\r\n  y\r\nend\r\n"
    }.freeze

    # C1 の Parser が「未対応」と明示する構文(範囲外)の、字句の単位の見分け方(文字列・コメントの中は除く)。Parser 後半(Issue #66 後半、
    # ADR 0084)で struct・enum・case・do ブロック等がすべて移植されたので、今は範囲外の構文は無く、何にも一致しない正規表現にしている
    # (仕組み自体は、将来 C0 に構文が増えて C1 が追いつくまでの間のために残す。#73 の境界構文など)。範囲外の構文が C1 に現れたら、
    # ここへ字句のパターンを足す。足し忘れた入力は「未対応」として不合格になる(寛容な方向にはずれない)。
    OUT_OF_SCOPE = /(?!)/

    module_function

    def error_sources = ERROR_SOURCES.to_a

    # 文字列リテラルとコメントを取り除いた本文に、範囲外の構文があるか。
    def scope_of(text)
      code = text.b.gsub(/"(?:\\.|[^"\\\n])*"/n, '""').gsub(/#[^\n]*/n, "")
      OUT_OF_SCOPE.match?(code) ? :out : :in
    end

    # 固定seedで生成する、C0が受理する入力(整数式・文字列・関数)。同じseedなら同じ文字列。
    def generate(seed:, count:)
      rng = Random.new(seed)
      Array.new(count) { |i| generated_program(rng, i) }
    end

    def generated_program(rng, index)
      body = Array.new(3) { |j| "  v#{j} = #{expr(rng, 3)}" }
      body << "  s#{index} = \"#{%w[abc あいう a\\nb x y].sample(random: rng)}\""
      fn = "def f#{index}(a: Int, b: Int): Int\n  a #{%w[+ - *].sample(random: rng)} b\nend\n"
      "#{fn}\ndef main: Int\n#{body.join("\n")}\n  v0\nend\n"
    end

    def expr(rng, depth)
      return rng.rand(0..99).to_s if depth.zero? || rng.rand(3).zero?

      l = expr(rng, depth - 1)
      r = expr(rng, depth - 1)
      op = %w[+ - * / %].sample(random: rng)
      rng.rand(4).zero? ? "(#{l} #{op} #{r})" : "#{l} #{op} #{r}"
    end

    # Lexer の差分テスト用(Issue #65): examples 全件、test のLumaソース全件、生成入力、診断入力、Lexer の境界入力。
    # Parser(Issue #66)が入ったので、同じ入力の ast・ast --json も比べる(Lexer の境界入力は、多くが構文エラーの入力になる)。
    def lexer(root:)
      examples = Dir.glob("examples/**/*.lm", base: root).sort
      build(root, examples, sources: nil, generated: 10, errors: ERROR_SOURCES.keys, edges: DiffLexerInputs::SOURCES)
    end

    # Parser の差分テスト用(Issue #66): examples 全件、生成入力、診断入力、Parser の境界入力と範囲外の入力。
    def parser(root:)
      examples = Dir.glob("examples/**/*.lm", base: root).sort
      build(root, examples, sources: nil, generated: 10, errors: ERROR_SOURCES.keys,
                            parser: DiffParserInputs::SOURCES, unsupported: DiffParserInputs::UNSUPPORTED)
    end

    # Parser のコーパスのうち、Lexer のコーパスと同じ入力(同じ名前・同じ内容。examples・生成入力・診断入力)。Lexer のコーパスは、
    # これらを tokens 系を含む全4形態で比べるので、Parser のコーパスでは tokens 系を重ねて比べない(Issue #84、ADR 0090)。
    def shared_with_lexer(parser_inputs, lexer_inputs)
      lexer_text = lexer_inputs.to_h { |i| [i.name, File.binread(i.path)] }
      parser_inputs.select { |i| lexer_text[i.name] == File.binread(i.path) }
    end

    # Parser のコーパスで比べる形態。Lexer と共有する入力は ast 系の2形態、Parser にしか無い入力(境界入力など)は4形態。
    def parser_modes(input, shared)
      shared.any? { |s| s.name == input.name } ? AST_MODES : MODES
    end

    # 変異テスト用(Issue #65): 短縮の examples と、Lexer の各経路を通る境界入力だけ(変異ごとに C1 を作り直すので小さく保つ)。
    def mutation(root:)
      edges = DiffLexerInputs::SOURCES.slice(*DiffLexerMutations::EDGES)
      build(root, SHORT_EXAMPLES, sources: 0, generated: 0, errors: [], edges: edges)
    end

    # Parser の変異テスト用(Issue #66): Parser の各経路を通る境界入力(DiffParserInputs::MUTATION)と短縮の examples。
    # back: true は後半の変異(ADR 0084)用で、後半の構文を通る境界入力(BACK_MUTATION)だけ(変異ごとに C1 を作り直すので小さく保つ)。
    def parser_mutation(root:, back: false)
      parser = DiffParserInputs::SOURCES.slice(*(back ? DiffParserInputs::BACK_MUTATION : DiffParserInputs::MUTATION))
      build(root, back ? [] : SHORT_EXAMPLES.first(3), sources: 0, generated: 0, errors: [], parser: parser)
    end

    def short(root:) = build(root, SHORT_EXAMPLES, sources: 1, generated: 3, errors: ERROR_SOURCES.keys.first(4))

    def full(root:)
      examples = Dir.glob("examples/**/*.lm", base: root).sort
      build(root, examples, sources: nil, generated: 30, errors: ERROR_SOURCES.keys,
                            parser: DiffParserInputs::SOURCES, unsupported: DiffParserInputs::UNSUPPORTED) +
        SelfSources.of(root, SelfSources::SMALL + SelfSources::FULL)
    end

    # plan: sources(test のLumaソースの上限。nil は全件)、generated(生成数)、errors(診断入力の名前)、edges(Lexer の境界入力)、
    # parser(Parser の境界入力)、unsupported(Parser の範囲外の入力)。
    def build(root, examples, **plan)
      out = examples.map { |n| with_scope(Input.new(name: n, path: File.join(root, n), kind: :example)) }
      out += test_sources(root, plan.fetch(:sources))
      extra = plan.slice(:edges, :parser, :unsupported)
      out + materialize(generated(plan.fetch(:generated)), plan.fetch(:errors), extra)
    end

    def test_sources(root, limit)
      names = Dir.glob("test/**/*.lm", base: root).sort
      names = names.first(limit) if limit
      names.map { |n| with_scope(Input.new(name: n, path: File.join(root, n), kind: :test_source)) }
    end

    def with_scope(input)
      input.scope = scope_of(File.binread(input.path))
      input
    end

    def generated(count) = generate(seed: SEED, count: count).each_with_index.to_a

    # 生成・エラー入力は一時ディレクトリへ書く(プロセス終了時に消す)。名前は固定で、パスは実行ごとに変わる。
    def materialize(generated, errors, extra = {})
      dir = Dir.mktmpdir("luma-diff")
      at_exit { FileUtils.remove_entry(dir) if File.directory?(dir) }
      gen = generated.map do |text, i|
        name = "generated/seed#{SEED}-#{i.to_s.rjust(2, '0')}.lm"
        write(dir, Input.new(name: name, kind: :generated), text)
      end
      err = errors.map do |n|
        write(dir, Input.new(name: "error/#{n}.lm", kind: :error), ERROR_SOURCES.fetch(n))
      end
      gen + err + extra_inputs(dir, extra)
    end

    # Lexer の境界入力、Parser の境界入力、Parser の範囲外の入力(名前は固定、種別で区別)。
    def extra_inputs(dir, extra)
      groups = { edges: ["lexer", :lexer_edge], parser: ["parser", :parser_edge],
                 unsupported: ["parser/unsupported", :parser_unsupported] }
      inputs = groups.flat_map do |key, (prefix, kind)|
        extra.fetch(key, {}).map { |n, text| write(dir, Input.new(name: "#{prefix}/#{n}.lm", kind: kind), text) }
      end
      # Parser の境界入力は範囲内と宣言する(キーワードを含む構文エラー入力もあるので、本文から決めない)。
      inputs.each { |input| input.scope = :in if input.kind == :parser_edge }
    end

    def write(dir, input, text)
      input.path = File.join(dir, input.name.tr("/", "_"))
      File.binwrite(input.path, text)
      input.scope = scope_of(text)
      input
    end
  end

  # Luma 自身のソース(Issue #67)。小さい方(stdlib・bench)は通常テストに、compiler/(C1 自身。約4000行。parser.lm だけで C1 の ast が約35秒、
  # ast --json が約85秒)は完全版(full)だけ。通常テストの時間を伸ばさない。examples・境界入力は Corpus.parser が比べるので重ねない。
  module SelfSources
    SMALL = %w[stdlib/*.lm bench/**/*.lm].freeze
    FULL = %w[compiler/*.lm].freeze

    module_function

    # SH2 完了判定用: test・stdlib・bench の .lm。
    def sh2_complete(root:) = Corpus.test_sources(root, nil) + of(root, SMALL)

    def of(root, globs)
      names = globs.flat_map { |g| Dir.glob(g, base: root) }.sort
      names.map { |n| Corpus.with_scope(Input.new(name: n, path: File.join(root, n), kind: :self_source)) }
    end
  end

  # 比較結果の集計。ok? は、1件以上あり、全件が「一致」か「範囲外(C1が未対応と明示して非0)」で、一致が1件以上のときだけ真
  # (範囲内の未対応・読込み失敗・0件は合格にしない)。
  class Report
    STATUSES = %i[match mismatch unsupported load_failure out_of_scope].freeze
    attr_reader :results

    def initialize(results) = @results = results

    def count(status) = @results.count { |r| r.status == status }

    def ok? = !@results.empty? && count(:match).positive? && count(:match) + count(:out_of_scope) == @results.size

    def to_s
      summary = STATUSES.map { |s| "#{label(s)} #{count(s)}" }.join("、")
      lines = ["差分テスト: #{@results.size}件(#{summary})"]
      lines << "比較が0件で、合格にしない" if @results.empty?
      @results.reject { |r| %i[match out_of_scope].include?(r.status) }.each { |r| lines << describe(r) }
      "#{lines.join("\n")}\n"
    end

    private

    def label(status)
      { match: "一致", mismatch: "不一致", unsupported: "未対応", load_failure: "読込み失敗",
        out_of_scope: "範囲外" }.fetch(status)
    end

    def describe(result)
      head = "  [#{label(result.status)}] #{result.input.name} #{result.mode.join(' ')}"
      tail = result.fields.empty? ? "" : " 違い: #{result.fields.join(', ')}"
      note = result.detail && " (#{result.detail})"
      "#{head}#{tail}#{note}"
    end
  end

  # 並列に走らせる別プロセスの数(Issue #84、ADR 0090)。既定は機体のコア数。環境変数 LUMA_DIFF_JOBS(正の整数)で上書きできる。
  # 出力の順序・内容・集計は並列度に依存しない(結果は入力の順序のまま)。不正な値は、黙って既定に戻さず拒否する。
  def self.default_jobs(env = ENV)
    raw = env["LUMA_DIFF_JOBS"]
    return [Etc.nprocessors, 1].max if raw.nil?
    raise ArgumentError, "LUMA_DIFF_JOBS は正の整数: #{raw.inspect}" unless raw.match?(/\A[1-9]\d*\z/)

    raw.to_i
  end

  JOBS = default_jobs

  # 子プロセスの同時数の上限。テストクラスが並列に走っても(それぞれが複数スレッドで比べても)、機体の負荷は JOBS で止まる。
  class Slots
    def initialize(size)
      raise ArgumentError, "スロット数は1以上: #{size}" unless size.is_a?(Integer) && size >= 1

      @free = size
      @lock = Mutex.new
      @cond = ConditionVariable.new
    end

    def run
      acquire
      begin
        yield
      ensure
        release
      end
    end

    private

    def acquire
      @lock.synchronize do
        @cond.wait(@lock) while @free.zero?
        @free -= 1
      end
    end

    def release
      @lock.synchronize do
        @free += 1
        @cond.signal
      end
    end
  end

  # 別プロセスをまたぐスロット(flock のロックファイル)。run.rb が分けたテストの子どうしでも、子プロセスの同時数を JOBS に抑える
  # (子ごとの上限だと、重い子が少ない並列度で長く残る)。ロックはプロセスの終了で自動的に解放される。
  class FileSlots
    def initialize(dir, size)
      raise ArgumentError, "スロット数は1以上: #{size}" unless size.is_a?(Integer) && size >= 1

      FileUtils.mkdir_p(dir)
      @paths = Array.new(size) { |i| File.join(dir, "slot-#{i}") }
    end

    def run
      file = acquire
      begin
        yield
      ensure
        file.close # 閉じるとロックも外れる
      end
    end

    private

    # 空きが無いときは待つ。待ち時間は 0.01 秒から 0.05 秒まで伸ばす(待つスレッドが多いと、全スロットを開いて調べる回数が
    # 全体の CPU を食うため。Issue #87)。1回の実行は 0.1 秒以上なので、待ちの伸びは実行時間に比べて小さい。
    def acquire
      wait = 0.01
      loop do
        @paths.each do |path|
          file = File.new(path, File::RDWR | File::CREAT, 0o600)
          return file if file.flock(File::LOCK_EX | File::LOCK_NB)

          file.close
        end
        sleep(wait)
        wait = [wait * 1.5, 0.05].min
      end
    end
  end

  # プロセス全体で共有するスロット(Runners が使う)。LUMA_SLOT_DIR があれば、別プロセスをまたぐスロット(run.rb が親で作る)。
  PROCESS_SLOTS = ENV["LUMA_SLOT_DIR"] ? FileSlots.new(ENV.fetch("LUMA_SLOT_DIR"), JOBS) : Slots.new(JOBS)

  # 並列に走るテストクラスが共有する状態を、キーごとに1回だけ計算する。失敗(例外)は覚えない。
  module Memo
    Entry = Struct.new(:lock, :done, :value)
    TABLE_LOCK = Mutex.new
    @table = {}

    module_function

    def fetch(key)
      entry = TABLE_LOCK.synchronize { @table[key] ||= Entry.new(Mutex.new, false, nil) }
      entry.lock.synchronize do
        unless entry.done
          entry.value = yield
          entry.done = true
        end
        entry.value
      end
    end
  end

  UNSUPPORTED = /未対応/
  CANNOT_READ = /\Aluma: cannot read /

  # C0・C1 は世代の名前(spec 2節)で、短くても意味が明確なので、引数名の長さの検査を外す。
  # rubocop:disable Naming/MethodParameterName
  module_function

  # inputs × modes を c0・c1 の実行器で比べる。実行器は call(mode_args, path) -> [stdout, stderr, exit_code]。
  # modes は形態の配列、または入力から形態の配列を返す呼出し可能オブジェクト(入力ごとに比べる形態を変えるとき)。
  # stop_on_mismatch: 不一致が1件出たら、残りの比較を始めない(変異の検出は「不一致が出た」で決まるため。検出の定義は変わらない)。
  # 打ち切った報告には、比べなかった組は入らない。不一致が無ければ何も省かない。既定は打ち切らない。
  def compare(inputs, c0:, c1:, modes: MODES, jobs: JOBS, stop_on_mismatch: false) # rubocop:disable Metrics/ParameterLists
    pairs = inputs.flat_map do |input|
      (modes.respond_to?(:call) ? modes.call(input) : modes).map { |mode| [input, mode] }
    end
    stop = stop_on_mismatch ? ->(result) { result.status == :mismatch } : nil
    Report.new(parallel_map(pairs, jobs, stop: stop) { |input, mode| compare_one(input, mode, c0, c1) }.compact)
  end

  # 別プロセスの起動が支配的なので、スレッドで並べて待つ(CPU並列ではなく、子プロセスの待ち時間の重なり。子プロセスの同時数は
  # PROCESS_SLOTS が止める)。結果の順序は入力の順序のまま(固定)。例外は最初の1件を呼び出し元へ返す。
  # stop が真を返した結果が出たら、新しい項目を始めない(始めなかった項目の結果は nil)。
  def parallel_map(items, jobs = JOBS, stop: nil, &block)
    results = Array.new(items.size)
    queue = Queue.new
    items.each_index { |i| queue << i }
    stopped = false
    workers = Array.new([jobs, items.size].min) do
      Thread.new do
        until stopped
          i = begin
            queue.pop(true)
          rescue ThreadError
            break
          end
          results[i] = block.call(*items[i])
          stopped = true if stop&.call(results[i])
        end
      end
    end
    workers.each(&:join)
    results
  end

  def compare_one(input, mode, c0, c1)
    first = run(c0, mode, input.path)
    second = run(c1, mode, input.path)
    classify(input, mode, first, second)
  rescue LoadFailure => e
    Result.new(input: input, mode: mode, status: :load_failure, fields: [], detail: e.message)
  end

  def run(runner, mode, path)
    out = runner.call(mode, path)
    valid = out.is_a?(Array) && out.size == 3 && out[0].is_a?(String) && out[1].is_a?(String) && out[2].is_a?(Integer)
    raise LoadFailure, "実行器の結果が [stdout, stderr, 終了コード] の形ではない" unless valid

    out
  end

  def classify(input, mode, c0, c1)
    result = lambda do |status, fields = [], detail = nil|
      Result.new(input: input, mode: mode, status: status, fields: fields, detail: detail)
    end
    return result.call(:load_failure, [], "入力を読めない") if [c0, c1].any? { |r| r[1].match?(CANNOT_READ) }
    return classify_unsupported(input, c1, result) if c1[1].match?(UNSUPPORTED) && !c0[1].match?(UNSUPPORTED)

    fields = %i[stdout stderr exit_code].each_with_index.reject { |_f, i| c0[i] == c1[i] }.map(&:first)
    fields.empty? ? result.call(:match) : result.call(:mismatch, fields)
  end

  # C1 が未対応と表示したとき。範囲外の入力で、stdout が空で終了コードが非0(成功を装っていない)なら「範囲外」。
  # 範囲外の入力でも、成功を装った(stdout があるか終了コード0)なら不一致。範囲内の入力なら「未対応」(不合格)。
  def classify_unsupported(input, c1, result)
    return result.call(:unsupported, [], "C1が未対応と表示") unless input.scope == :out
    return result.call(:out_of_scope, [], "範囲外の構文を未対応と明示") if c1[0].empty? && c1[2] != 0

    result.call(:mismatch, %i[stdout exit_code], "未対応と表示しながら成功を装っている")
  end

  # rubocop:enable Naming/MethodParameterName

  # 変異テスト(8節)。C1のソースのコピーへ、わざと誤りを入れる。元のファイルは変えない。
  class Mutation
    class Stale < StandardError; end

    attr_reader :name, :file, :from, :to

    def initialize(name:, file:, from:, to:)
      @name = name
      @file = file
      @from = from
      @to = to
    end

    # src_dir の *.lm を dest_dir へ写し、file の from を to に1回だけ置換する。対象が無ければ Stale。
    def apply(src_dir, dest_dir)
      Dir.glob("*.lm", base: src_dir).each { |f| FileUtils.cp(File.join(src_dir, f), File.join(dest_dir, f)) }
      target = File.join(dest_dir, file)
      raise Stale, "#{name}: #{file} がありません" unless File.file?(target)

      text = File.read(target)
      raise Stale, "#{name}: #{file} に #{from.inspect} がありません(ソースが変わった)" unless text.include?(from)

      File.write(target, text.sub(from) { to })
    end

    # 基準が全件一致で、変異後に「不一致」が増えたときだけ検出。未対応・読込み失敗では検出とみなさない。
    def self.detected?(baseline:, mutated:)
      baseline.ok? && mutated.count(:mismatch) > baseline.count(:mismatch)
    end

    # 検出の結果。stage は、手がかりの入力だけで検出できた(:hinted)か、全入力へ広げた(:full)か。
    Detection = Struct.new(:report, :detected, :stage, keyword_init: true)

    # 変異の検出(Issue #84、ADR 0090)。検出の定義(基準が全件一致で、変異後に不一致が増えた)は変えない。変異の名前ごとの「手がかりの入力」
    # (DiffMutationHints。全入力で比べて不一致が出た入力)だけを先に比べ、検出できればそこで終える。検出できなければ(手がかりが無い・
    # 古い)、全入力へ広げて比べる。したがって手がかりが古くても、検出の強さは落ちない(遅くなるだけ)。
    # rubocop:disable Naming/MethodParameterName,Metrics/ParameterLists,Style/DirectiveScope
    def self.detect(corpus, hints, baseline:, c0:, c1:, modes:, jobs: JOBS)
      hinted = corpus.select { |input| hints.include?(input.name) }
      unless hinted.empty?
        first = DiffHarness.compare(hinted, c0: c0, c1: c1, modes: modes, jobs: jobs, stop_on_mismatch: true)
        hit = detected?(baseline: baseline, mutated: first)
        return Detection.new(report: first, detected: true, stage: :hinted) if hit
      end
      full = DiffHarness.compare(corpus, c0: c0, c1: c1, modes: modes, jobs: jobs, stop_on_mismatch: true)
      Detection.new(report: full, detected: detected?(baseline: baseline, mutated: full), stage: :full)
    end
    # rubocop:enable Naming/MethodParameterName,Metrics/ParameterLists,Style/DirectiveScope

    # 登録済みの変異(Lexer 分は Issue #65、Parser 分は Issue #66。docs/lessons/sh2-diff-test.md)。
    # 空のままでは `rake diff:mutate` は成功しない。target は、どのコーパス・形態で検出を確かめるか(:lexer か :parser)。
    CATALOG = (DiffLexerMutations::LIST.map { |attrs| new(**attrs) } +
               DiffParserMutations::ALL.map { |attrs| new(**attrs) }).freeze

    # どのコーパス・形態で検出を確かめるか(:lexer・:parser・:parser_back。分け方は DiffParserMutations.suite_of)。
    def suite = DiffParserMutations.suite_of(name, file)
  end

  # 実行器。別Rubyプロセス(--disable-gems)で bin/luma を呼ぶ。
  module Runners
    module_function

    def ruby_cmd = [RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", File.join(ROOT, "bin/luma")]

    # 同じ入力・形態の結果を覚える(C0 は変異で変わらないので、変異ごとに走らせ直さない)。スレッドから呼ばれるので排他し、同じ組を
    # 同時に頼まれても1回だけ走らせる(Issue #84)。
    def memoize(runner)
      owner = Object.new # 呼出しごとに別の表にする(実行器が違えば結果も違う)
      lambda do |mode, path|
        Memo.fetch([:runner, owner, mode, path]) { runner.call(mode, path) }
      end
    end

    # 入力のパスと内容が同じなら、C0 の結果は同じ(決定的)。テストクラスをまたいで、同じ examples の C0 を1回だけ走らせる。
    def shared_c0
      base = c0
      lambda do |mode, path|
        content = File.file?(path) ? Digest::SHA256.file(path).hexdigest : nil
        content ? Memo.fetch([:shared_c0, mode, path, content]) { base.call(mode, path) } : base.call(mode, path)
      end
    end

    def c0
      lambda do |mode, path|
        out, err, status = PROCESS_SLOTS.run do
          Open3.capture3(*ruby_cmd, mode.first, path, *mode.drop(1), chdir: ROOT)
        end
        [out, err, status.exitstatus]
      end
    end

    # C1 の実行器。常駐の C1(C1Pool)で動かす(Issue #87)。workers: 同時に動かす常駐の上限(省略時は LUMA_C1_WORKERS または 6。
    # 0 なら常駐させず、毎回 `luma exec` の別プロセス)。
    def c1(lbc, workers: C1Pool.default_workers)
      lambda do |mode, path|
        raise LoadFailure, "C1の .lbc がありません: #{lbc}" unless File.file?(lbc)

        C1Pool.shared(lbc, size: workers).capture([mode.first, path, *mode.drop(1)])
      end
    end
  end

  # 常駐の C1(Issue #87)。`luma exec <c1.lbc> -- 引数...` は、1回ごとに .lbc(約7MB)の読込みと検証に約0.6秒かかる。差分テストは
  # C1 を数千回動かすので、test/c1_worker.rb を常駐させ、読込みと検証を最初の1回にする。結果([stdout, stderr, 終了コード])は
  # 本物の exec と同じ(実行ごとに VM・Heap を作り直す。C1PoolTest が同じであることを検査する)。常駐を起こせない・要求の途中で
  # 落ちたときは、その要求を本物の exec でやり直す(診断も実装バグの表示も、従来のまま)。同時に動かす数は、プロセスをまたぐ
  # スロット(PROCESS_SLOTS)が止める。
  class C1Pool # rubocop:disable Metrics/ClassLength -- 常駐の起動・要求・後始末を1か所に置く
    WORKER = File.join(ROOT, "test/c1_worker.rb")
    Worker = Struct.new(:stdin, :stdout, :wait, :pid, :drain)
    @shared = {}
    @shared_lock = Mutex.new

    # 常駐を持つ .lbc の数の上限。変異ごとに .lbc が違うので、使い終えた(動いていない)古いものから終わらせる(メモリを溜めない)。
    MAX_POOLS = 8

    class << self
      # 同じ .lbc(パスと大きさ・更新時刻が同じ)には1つの常駐を共有する。
      def shared(lbc, size: default_workers)
        key = [lbc, File.size(lbc), File.mtime(lbc).to_r, size]
        evicted = []
        pool = @shared_lock.synchronize do
          @shared[key] ||= new(lbc, size: size).tap { evicted = evict_idle(key) }
        end
        evicted.each(&:close)
        pool
      end

      def default_workers
        raw = ENV.fetch("LUMA_C1_WORKERS", nil)
        return 6 if raw.nil?
        raise ArgumentError, "LUMA_C1_WORKERS は0以上の整数: #{raw.inspect}" unless raw.match?(/\A\d+\z/)

        raw.to_i
      end

      def close_all
        pools = @shared_lock.synchronize { @shared.values.tap { @shared.clear } }
        pools.each(&:close)
      end

      # 上限を超えた分を、動いていない古いものから外す(@shared_lock の中で呼ぶ。閉じるのは呼出し側が外でする)。
      def evict_idle(keep)
        victims = @shared.keys.reject { |k| k == keep }.select { |k| @shared[k].idle? }
        victims.first([@shared.size - MAX_POOLS, 0].max).map { |k| @shared.delete(k) }
      end

      # 使い終わった .lbc の常駐を終わらせる(変異ごとに .lbc が違うので、溜めない)。
      def release(lbc)
        pools = @shared_lock.synchronize { @shared.keys.select { |k| k.first == lbc }.map { |k| @shared.delete(k) } }
        pools.each(&:close)
      end
    end

    # 終了時に常駐を終わらせる。Minitest の実行(at_exit)より後に走るよう、after_run にも登録する(どちらも何度呼んでも安全)。
    at_exit { close_all }
    Minitest.after_run { close_all } if defined?(Minitest)

    attr_reader :lbc

    def initialize(lbc, size:, slots: PROCESS_SLOTS)
      raise ArgumentError, "常駐の数は0以上: #{size}" unless size.is_a?(Integer) && size >= 0

      @lbc = lbc
      @size = size
      @slots = slots
      @lock = Mutex.new
      @cond = ConditionVariable.new
      @idle = []
      @workers = []
      @starting = 0
      @busy = 0
      @unavailable = size.zero? # 起動に失敗したら、以後は本物の exec だけ
    end

    # args: `exec <lbc> --` の後ろの引数。戻り値は [stdout, stderr, 終了コード]。
    def capture(args)
      @lock.synchronize { @busy += 1 }
      @slots.run { ask_worker(args) || real_exec(args) }
    ensure
      @lock.synchronize { @busy -= 1 }
    end

    # 要求を処理している最中でない(終わらせても、誰も待たされない)。
    def idle? = @lock.synchronize { @busy.zero? }

    def worker_count = @lock.synchronize { @workers.size }

    def worker_pids = @lock.synchronize { @workers.map(&:pid) }

    def close
      workers = @lock.synchronize do
        @unavailable = true
        @idle.clear
        @workers.dup.tap { @workers.clear }
      end
      workers.each { |w| stop(w) }
      @lock.synchronize { @cond.broadcast }
    end

    private

    def real_exec(args)
      out, err, status = Open3.capture3(*Runners.ruby_cmd, "exec", @lbc, "--", *args, chdir: ROOT)
      [out, err, status.exitstatus]
    end

    def ask_worker(args)
      worker = take_worker
      return nil unless worker

      reply = converse(worker, args)
      if reply
        give_back(worker)
      else
        discard(worker)
      end
      reply
    end

    def converse(worker, args)
      worker.stdin.puts("#{args.size} #{args.map { |a| [a.b].pack('m0') }.join(' ')}")
      parts = worker.stdout.gets&.chomp&.split(/ /, 4) # 空の出力も1つの欄なので、空白の連なりを1つにまとめる split(" ") は使わない
      return nil unless parts && parts[0] == "ok"

      [decode(parts[2]), decode(parts[3]), parts[1].to_i]
    rescue SystemCallError, IOError
      nil
    end

    # Open3.capture3 と同じく、出力は標準の外部エンコーディングの文字列にする(中身は同じバイト列)。
    def decode(text) = text.to_s.unpack1("m").force_encoding(Encoding.default_external)

    def take_worker
      @lock.synchronize do
        loop do
          return nil if @unavailable
          return @idle.pop unless @idle.empty?

          if @workers.size + @starting < @size
            @starting += 1
            break
          end
          @cond.wait(@lock)
        end
      end
      start_worker
    end

    def start_worker
      worker = spawn_worker
      @lock.synchronize do
        @starting -= 1
        if worker
          @workers << worker
        else
          @unavailable = true # .lbc を読めない・検証に通らない: 以後は本物の exec が診断を出す
          @cond.broadcast
        end
      end
      worker
    end

    def spawn_worker
      cmd = [RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", WORKER, @lbc]
      stdin, stdout, stderr, wait = Open3.popen3(*cmd, chdir: ROOT)
      worker = Worker.new(stdin, stdout, wait, wait.pid, Thread.new { stderr.read })
      return worker if stdout.gets&.chomp == "ready"

      stop(worker)
      nil
    rescue SystemCallError, IOError
      nil
    end

    def give_back(worker)
      @lock.synchronize do
        @idle << worker
        @cond.signal
      end
    end

    def discard(worker)
      @lock.synchronize do
        @workers.delete(worker)
        @cond.broadcast
      end
      stop(worker)
    end

    # 標準入力を閉じると常駐は終わる。終わらなければ強制終了する(孤児を残さない)。
    def stop(worker)
      worker.stdin.close unless worker.stdin.closed?
      Process.kill("KILL", worker.pid) unless worker.wait.join(5)
      worker.wait.join
      worker.stdout.close unless worker.stdout.closed?
      worker.drain.join
    rescue SystemCallError, IOError
      nil
    end
  end

  # 常駐の C0 ビルダ(Issue #105、ADR 0116)。変異ごとの C1 のビルド(`luma build compiler/main.lm`。約1.75秒)の、ruby の起動・lib の
  # 読込み・変えていないファイルの構文解析を、使い回す。ビルドそのものは本物の `Luma::CLI` なので、結果([stdout, stderr, 終了コード]と
  # .lbc のバイト列)は `luma build` と同じ(C0BuildPoolTest)。常駐を起こせない・要求の途中で落ちたときは、その要求を本物の
  # `luma build` でやり直す。同時に動かす数は、プロセスをまたぐスロット(PROCESS_SLOTS)が止める。
  class C0BuildPool # rubocop:disable Metrics/ClassLength -- 常駐の起動・要求・後始末を1か所に置く(C1Pool と同じ形)
    WORKER = File.join(ROOT, "test/c0_build_worker.rb")
    Worker = Struct.new(:stdin, :stdout, :wait, :pid, :drain)
    @shared = nil
    @shared_lock = Mutex.new

    class << self
      def shared = @shared_lock.synchronize { @shared ||= new(size: default_workers) }

      # 常駐1つが約150〜300MB(構文解析の表を含む)。既定は、JOBS を4で頭打ちにする(テストファイルを分けた子プロセスごとに持つので、機体全体の常駐の数を抑える)。0で常駐を使わない。
      def default_workers
        raw = ENV.fetch("LUMA_C0_WORKERS", nil)
        return [JOBS, 4].min if raw.nil?
        raise ArgumentError, "LUMA_C0_WORKERS は0以上の整数: #{raw.inspect}" unless raw.match?(/\A\d+\z/)

        raw.to_i
      end

      def close_all
        pool = @shared_lock.synchronize { @shared.tap { @shared = nil } }
        pool&.close
      end
    end

    at_exit { close_all }
    Minitest.after_run { close_all } if defined?(Minitest)

    def initialize(size:, slots: PROCESS_SLOTS)
      raise ArgumentError, "常駐の数は0以上: #{size}" unless size.is_a?(Integer) && size >= 0

      @size = size
      @slots = slots
      @lock = Mutex.new
      @cond = ConditionVariable.new
      @idle = []
      @workers = []
      @starting = 0
      @unavailable = size.zero?
    end

    # main: ビルドする入口の .lm、out: .lbc の出力先。戻り値は [stdout, stderr, 終了コード]。
    def build(main, out)
      @slots.run { ask_worker(main, out) || real_build(main, out) }
    end

    def worker_pids = @lock.synchronize { @workers.map(&:pid) }

    def close
      workers = @lock.synchronize do
        @unavailable = true
        @idle.clear
        @workers.dup.tap { @workers.clear }
      end
      workers.each { |w| stop(w) }
      @lock.synchronize { @cond.broadcast }
    end

    private

    def real_build(main, out)
      o, e, status = Open3.capture3(*Runners.ruby_cmd, "build", main, "-o", out, chdir: ROOT)
      [o, e, status.exitstatus]
    end

    def ask_worker(main, out)
      worker = take_worker
      return nil unless worker

      reply = converse(worker, main, out)
      reply ? give_back(worker) : discard(worker)
      reply
    end

    def converse(worker, main, out)
      worker.stdin.puts([main, out].map { |a| [a.b].pack("m0") }.join(" "))
      parts = worker.stdout.gets&.chomp&.split(/ /, 4)
      return nil unless parts && parts[0] == "ok"

      [decode(parts[2]), decode(parts[3]), parts[1].to_i]
    rescue SystemCallError, IOError
      nil
    end

    def decode(text) = text.to_s.unpack1("m").force_encoding(Encoding.default_external)

    def take_worker
      @lock.synchronize do
        loop do
          return nil if @unavailable
          return @idle.pop unless @idle.empty?

          if @workers.size + @starting < @size
            @starting += 1
            break
          end
          @cond.wait(@lock)
        end
      end
      start_worker
    end

    def start_worker
      worker = spawn_worker
      @lock.synchronize do
        @starting -= 1
        if worker
          @workers << worker
        else
          @unavailable = true
          @cond.broadcast
        end
      end
      worker
    end

    def spawn_worker
      cmd = [RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", WORKER]
      stdin, stdout, stderr, wait = Open3.popen3(*cmd, chdir: ROOT)
      worker = Worker.new(stdin, stdout, wait, wait.pid, Thread.new { stderr.read })
      return worker if stdout.gets&.chomp == "ready"

      stop(worker)
      nil
    rescue SystemCallError, IOError
      nil
    end

    def give_back(worker)
      @lock.synchronize do
        @idle << worker
        @cond.signal
      end
    end

    def discard(worker)
      @lock.synchronize do
        @workers.delete(worker)
        @cond.broadcast
      end
      stop(worker)
    end

    # 標準入力を閉じると常駐は終わる。終わらなければ強制終了する(孤児を残さない)。
    def stop(worker)
      worker.stdin.close unless worker.stdin.closed?
      Process.kill("KILL", worker.pid) unless worker.wait.join(5)
      worker.wait.join
      worker.stdout.close unless worker.stdout.closed?
      worker.drain.join
    rescue SystemCallError, IOError
      nil
    end
  end

  # 同じソース(*.lm の名前と内容)の C1 は、決定的に同じ .lbc になる(ADR 0068)ので、プロセス内で1回だけ作る。
  # 作る処理は builder(dir, out_path) -> out_path。失敗(例外)は覚えない。出力先ごとにファイルへ書き出す。
  class BuildCache
    def initialize(builder)
      @builder = builder
    end

    def build(dir, out_path)
      bytes = Memo.fetch([:build, self, digest(dir)]) do
        @builder.call(dir, out_path)
        File.binread(out_path)
      end
      File.binwrite(out_path, bytes) unless File.file?(out_path) && File.binread(out_path) == bytes
      out_path
    end

    private

    def digest(dir)
      sha = Digest::SHA256.new
      Dir.glob("**/*.lm", base: dir).sort.each { |f| sha << f << "\0" << File.binread(File.join(dir, f)) << "\0" }
      sha.hexdigest
    end
  end

  # 差分テストの一時ディレクトリ。作ったものを覚え、cleanup(または at_exit)で消す。例外・exit での終了でも残さない(Issue #88)。
  # 並列の評価スレッドから積むので、スレッド安全な Queue。
  module Scratch
    DIRS = Queue.new
    at_exit { cleanup }

    module_function

    def dir(prefix)
      Dir.mktmpdir(prefix).tap { |d| DIRS << d }
    end

    # C1 の .lbc(約7MB)の置き場所。終了時に消える一時ディレクトリの中の c1.lbc。
    def lbc_path = File.join(dir("luma-c1"), "c1.lbc")

    def cleanup
      FileUtils.rm_rf(DIRS.pop) until DIRS.empty?
    end
  end

  # compiler/ の main.lm から C1 の .lbc を作る(C0で build)。同じソースは1回だけ作る(BuildCache)。
  module C1Build
    module_function

    def build(dir, out_path) = CACHE.build(dir, out_path)

    def build_uncached(dir, out_path)
      _o, err, code = C0BuildPool.shared.build(File.join(dir, "main.lm"), out_path)
      raise LoadFailure, "C1のビルドに失敗: #{err}" unless code.zero?

      out_path
    end

    CACHE = BuildCache.new(method(:build_uncached))
  end
end

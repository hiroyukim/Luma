# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"

# Issue #64(SH2): C0(Ruby製)とC1(Luma製、compiler/main.lm)の観察結果を比べる差分テストの基盤。
# 根拠: docs/spec/self_hosting.md 7節(SH2)・8節(差分テスト・変異テスト)、ADR 0076。
# テスト専用の道具なので test/ に置く(bin/・lib/・compiler/ は読み込まない側)。実行器は呼出し可能オブジェクトで、
# テストでは偽のコマンド出力に差し替える。
module DiffHarness
  ROOT = File.expand_path("..", __dir__)

  # 比べる4形態(受け入れ条件2)。build/run の比較は SH3(範囲外)。
  MODES = [["tokens"], ["tokens", "--json"], ["ast"], ["ast", "--json"]].freeze

  # 実行器が結果を得られない(C1が作れない、結果の形が違う等)。差分ではなく、比較できなかったこと。
  class LoadFailure < StandardError; end

  Input = Struct.new(:name, :path, :kind, keyword_init: true)

  Result = Struct.new(:input, :mode, :status, :fields, :detail, keyword_init: true)

  # 入力コーパス。順序は固定(種別ごとに並べ、種別内は名前順)。
  module Corpus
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

    module_function

    def error_sources = ERROR_SOURCES.to_a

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

    def short(root:) = build(root, SHORT_EXAMPLES, sources: 1, generated: 3, errors: ERROR_SOURCES.keys.first(4))

    def full(root:)
      examples = Dir.glob("examples/**/*.lm", base: root).sort
      build(root, examples, sources: nil, generated: 30, errors: ERROR_SOURCES.keys)
    end

    def build(root, examples, sources:, generated:, errors:)
      out = examples.map { |n| Input.new(name: n, path: File.join(root, n), kind: :example) }
      out += test_sources(root, sources)
      out + materialize(generated(generated), errors)
    end

    def test_sources(root, limit)
      names = Dir.glob("test/**/*.lm", base: root).sort
      names = names.first(limit) if limit
      names.map { |n| Input.new(name: n, path: File.join(root, n), kind: :test_source) }
    end

    def generated(count) = generate(seed: SEED, count: count).each_with_index.to_a

    # 生成・エラー入力は一時ディレクトリへ書く(プロセス終了時に消す)。名前は固定で、パスは実行ごとに変わる。
    def materialize(generated, errors)
      dir = Dir.mktmpdir("luma-diff")
      at_exit { FileUtils.remove_entry(dir) if File.directory?(dir) }
      gen = generated.map do |text, i|
        name = "generated/seed#{SEED}-#{i.to_s.rjust(2, '0')}.lm"
        write(dir, Input.new(name: name, kind: :generated), text)
      end
      err = errors.map do |n|
        write(dir, Input.new(name: "error/#{n}.lm", kind: :error), ERROR_SOURCES.fetch(n))
      end
      gen + err
    end

    def write(dir, input, text)
      input.path = File.join(dir, input.name.tr("/", "_"))
      File.binwrite(input.path, text)
      input
    end
  end

  # 比較結果の集計。ok? は、1件以上あり、全件が一致のときだけ真(未対応・読込み失敗・0件は合格にしない)。
  class Report
    STATUSES = %i[match mismatch unsupported load_failure].freeze
    attr_reader :results

    def initialize(results) = @results = results

    def count(status) = @results.count { |r| r.status == status }

    def ok? = !@results.empty? && count(:match) == @results.size

    def to_s
      summary = STATUSES.map { |s| "#{label(s)} #{count(s)}" }.join("、")
      lines = ["差分テスト: #{@results.size}件(#{summary})"]
      lines << "比較が0件で、合格にしない" if @results.empty?
      @results.reject { |r| r.status == :match }.each { |r| lines << describe(r) }
      "#{lines.join("\n")}\n"
    end

    private

    def label(status)
      { match: "一致", mismatch: "不一致", unsupported: "未対応", load_failure: "読込み失敗" }.fetch(status)
    end

    def describe(result)
      head = "  [#{label(result.status)}] #{result.input.name} #{result.mode.join(' ')}"
      tail = result.fields.empty? ? "" : " 違い: #{result.fields.join(', ')}"
      note = result.detail && " (#{result.detail})"
      "#{head}#{tail}#{note}"
    end
  end

  UNSUPPORTED = /未対応/
  CANNOT_READ = /\Aluma: cannot read /

  # C0・C1 は世代の名前(spec 2節)で、短くても意味が明確なので、引数名の長さの検査を外す。
  # rubocop:disable Naming/MethodParameterName
  module_function

  # inputs × modes を c0・c1 の実行器で比べる。実行器は call(mode_args, path) -> [stdout, stderr, exit_code]。
  def compare(inputs, c0:, c1:, modes: MODES)
    results = inputs.flat_map { |input| modes.map { |mode| compare_one(input, mode, c0, c1) } }
    Report.new(results)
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
    return result.call(:unsupported, [], "C1が未対応と表示") if c1[1].match?(UNSUPPORTED) && !c0[1].match?(UNSUPPORTED)

    fields = %i[stdout stderr exit_code].each_with_index.reject { |_f, i| c0[i] == c1[i] }.map(&:first)
    fields.empty? ? result.call(:match) : result.call(:mismatch, fields)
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

    # 登録済みの変異。C1にLexer・Parserが入ったら、そのソースへの変異をここへ足す(docs/lessons/sh2-diff-test.md)。
    # 今は C1 に Lexer・Parser が無いので空。空のままでは `rake diff:mutate` は成功しない。
    CATALOG = [].freeze
  end

  # 実行器。別Rubyプロセス(--disable-gems)で bin/luma を呼ぶ。
  module Runners
    module_function

    def ruby_cmd = [RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}", File.join(ROOT, "bin/luma")]

    def c0
      lambda do |mode, path|
        out, err, status = Open3.capture3(*ruby_cmd, mode.first, path, *mode.drop(1), chdir: ROOT)
        [out, err, status.exitstatus]
      end
    end

    def c1(lbc)
      lambda do |mode, path|
        raise LoadFailure, "C1の .lbc がありません: #{lbc}" unless File.file?(lbc)

        out, err, status = Open3.capture3(*ruby_cmd, "exec", lbc, "--", mode.first, path, *mode.drop(1), chdir: ROOT)
        [out, err, status.exitstatus]
      end
    end
  end

  # compiler/ の main.lm から C1 の .lbc を作る(C0で build)。
  module C1Build
    module_function

    def build(dir, out_path)
      cmd = [*Runners.ruby_cmd, "build", File.join(dir, "main.lm"), "-o", out_path]
      _o, err, status = Open3.capture3(*cmd, chdir: ROOT)
      raise LoadFailure, "C1のビルドに失敗: #{err}" unless status.success?

      out_path
    end
  end
end

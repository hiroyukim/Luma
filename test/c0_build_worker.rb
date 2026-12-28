# frozen_string_literal: true

# Issue #105(変異ごとの C0 ビルドの短縮): 常駐の C0 ビルダ。`ruby --disable-gems -Ilib test/c0_build_worker.rb` で起動し、標準入力の
# 1行1要求で `luma build <main.lm> -o <out.lbc>` の結果を返す。変異ごとの C1 のビルドは、compiler/ の約36ファイルのうち1つだけが
# 違うので、(1) ruby の起動と lib の読込みを1回にし、(2) 変えていないファイルの構文解析(Lexer+Parser。約0.5秒)を使い回す。
# 型検査・コード生成・直列化は、変異で結果が変わるので毎回行う。ビルドそのものは本物の `Luma::CLI` の `build` を動かすので、
# .lbc のバイト列・診断・終了コードは `luma build` と同じ(C0BuildPoolTest が検査する)。
# テスト専用の道具(DiffHarness::C0BuildPool が使う)。bin/・lib/・compiler/ は読み込まれる側で、ここから変えない。
#
# 通信: 値は Base64(改行なし)。起動直後に "ready"。要求: "<main.lm> <out.lbc>"(各 Base64)  応答: "ok <終了コード> <stdout> <stderr>"。
# 想定外の例外は "crash" を返して終わる(呼出し側が本物の `luma build` でやり直すので、実装バグの表示は変わらない)。
require "luma"
require "stringio"

# Loader#parse(private)の結果を、ファイルの [id, path, 本文] ごとに覚える。AST は不変で、同じ本文・id・path からは同じ AST になる。
# 構文エラー(CompileError)は覚えない(毎回同じ診断を出す)。表が大きくなりすぎないよう(約100件。1件は1ファイルの AST)、使われていない古いものから捨てる。
module CachedParse
  LIMIT = 100
  TABLE = {} # rubocop:disable Style/MutableConstant -- このプロセスの中だけの表

  private

  def parse(source)
    key = [source.id, source.path, source.text]
    return TABLE[key] = TABLE.delete(key) if TABLE.key?(key) # 使った順に並べ直す(毎回使う変えていないファイルは残り、変異のファイルが古くなる)

    program = super
    TABLE.shift while TABLE.size >= LIMIT
    TABLE[key] = program
  end
end
Luma::Loader.prepend(CachedParse)

# 長く生きるプロセスなので、繰り返される構文解析・型検査・直列化の処理を YJIT で速くする(使えない構成では何もしない)。
RubyVM::YJIT.enable if defined?(RubyVM::YJIT) && RubyVM::YJIT.respond_to?(:enable)

def decode_arg(text) = text.unpack1("m").force_encoding(Encoding::UTF_8)
def encode(text) = [text].pack("m0")

def serve(line)
  main, out = line.chomp.split(/ /, 2).map { |a| decode_arg(a) }
  stdout = String.new
  stderr = String.new
  code = Luma::CLI.new(["build", main, "-o", out], stdout: StringIO.new(stdout), stderr: StringIO.new(stderr),
                                                   stdin: StringIO.new("")).run
  "ok #{code} #{encode(stdout)} #{encode(stderr)}"
end

$stdout.binmode
$stdin.binmode
$stdout.sync = true
puts "ready"
while (line = $stdin.gets)
  begin
    puts serve(line)
  rescue Exception # rubocop:disable Lint/RescueException -- 想定外の失敗は、呼出し側が本物の `luma build` でやり直す
    puts "crash"
    exit 0
  end
end

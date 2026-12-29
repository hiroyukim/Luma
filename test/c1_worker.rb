# frozen_string_literal: true

# Issue #87(テスト時間の追加の短縮): 常駐の C1 実行器。`ruby --disable-gems -Ilib test/c1_worker.rb <c1.lbc>` で起動し、標準入力の
# 1行1要求で `luma exec <c1.lbc> -- <引数...>` の結果を返す。.lbc の読込みと検証は最初の1回だけ(1回あたり約0.6秒)。
# 実行そのもの(VM・Heap・Host::Fds)は要求ごとに新しく作るので、実行どうしで状態を共有しない。
# テスト専用の道具(DiffHarness::C1Pool が使う)。bin/・lib/・compiler/ は読み込まれる側で、ここから変えない。
#
# 通信(標準入出力。C1 自身の stdout・stderr は StringIO へ取り、ここへは出さない)。値は Base64(改行なし)を空白で区切る。
#   起動直後: 読込み・検証に成功したら "ready"、失敗したら "failed" を1行出して終わる(失敗の診断は、呼出し側が本物の exec で得る)。
#   要求: "<引数の数> <引数1> ... <引数N>"   応答: "ok <終了コード> <stdout> <stderr>"
#   実装の例外(想定外)は "crash" を返して終わる。呼出し側はその要求を本物の exec でやり直すので、実装バグの表示は変わらない。
require "luma"
require "stringio"

# 長く生きるプロセスで、VM の命令の繰り返し(Luma 製の C1 の実行)を YJIT で速くする(Issue #105、ADR 0118。使えない構成では何もしない)。
# 実行結果は変えない。lib/ の挙動も変えない。
RubyVM::YJIT.enable if defined?(RubyVM::YJIT) && RubyVM::YJIT.respond_to?(:enable)

# 検証済みの .lbc を使い回す CLI。`with_lbc` の読込み・検証を、最初の1回だけにする(2回目からは検証済みの同じ program を使う)。
# program は実行で書き換えられない(VM は読むだけ)。検証に失敗した .lbc は、このクラスを通らず本物の経路で報告される。
class CachedLbcCLI < Luma::CLI
  LOADED = {} # rubocop:disable Style/MutableConstant -- 検証済みの [program, source] を覚える表(このプロセスの中だけ)

  # 起動時に1回だけ、読込みと検証をして覚える。失敗なら nil(診断は、呼出し側が本物の exec で得る)。
  def self.remember(path)
    text = File.read(path)
    program, source = Luma::Bytecode::Serializer.decode(text)
    Luma::Bytecode::Verifier.new.verify(program)
    LOADED[path] = [program, source]
  rescue SystemCallError, Luma::CompileError
    nil
  end

  private

  def with_lbc(&)
    key = @argv.first if @argv.length == 1
    cached = LOADED[key] if key
    return super unless cached

    run_cached(cached, &)
  end

  def run_cached(cached)
    program, source = cached
    yield program, source
  rescue Luma::CompileError => e
    @stderr.puts(diagnostic_text(e.diagnostic, source))
    2
  end
end

# VM#run は、実行の前にもう一度 program を検証する(約0.24秒)。この常駐では、起動時に検証した同じ program(同じオブジェクト)だけ、
# 2回目以降の検証を省く。検証は program を読むだけで書き換えず、同じ program は同じ結果になる。検証していない program は省かない
# (検証に落ちる .lbc は常駐に入らず、呼出し側が本物の exec の診断を使う。C1PoolTest)。
module VerifiedOnce
  def verify(program)
    return program if CachedLbcCLI::LOADED.each_value.any? { |loaded, _source| loaded.equal?(program) }

    super
  end
end
Luma::Bytecode::Verifier.prepend(VerifiedOnce)

def decode_args(line)
  count, *rest = line.split(/ /, -1) # 空の引数も1つの欄(split(" ") は空白の連なりを1つにまとめてしまう)
  rest.first(count.to_i).map { |arg| arg.unpack1("m").force_encoding(Encoding::UTF_8) }
end

def encode(text) = [text].pack("m0")

lbc = ARGV.fetch(0)
$stdout.binmode
$stdin.binmode
$stdout.sync = true
unless CachedLbcCLI.remember(lbc)
  puts "failed"
  exit 0
end
puts "ready"

def serve(lbc, line)
  out = String.new
  err = String.new
  code = CachedLbcCLI.new(["exec", lbc, "--", *decode_args(line.chomp)], stdout: StringIO.new(out),
                                                                         stderr: StringIO.new(err),
                                                                         stdin: StringIO.new("")).run
  "ok #{code} #{encode(out)} #{encode(err)}"
end

while (line = $stdin.gets)
  begin
    puts serve(lbc, line)
  rescue Exception # rubocop:disable Lint/RescueException -- 想定外の失敗は、呼出し側が本物の exec でやり直す
    puts "crash"
    exit 0
  end
end

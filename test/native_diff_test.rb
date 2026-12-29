# frozen_string_literal: true

require "test_helper"
require_relative "native_helpers"

# 差分テスト(ADR 0121 検証方法、N1-0 の受け入れ条件7)。同じ入力を、参照評価器(--via ast)・非最適化 VM(--via mir)・
# 最適化 VM(--via opt)・ネイティブで実行し、stdout・stderr・終了コードを比べる。入力は固定 seed の式(Int/Bool/Unit・
# 関数・if/while)。ネイティブ側の演算をわざと間違える変異が検出されることも確かめる。
class NativeDiffTest < Minitest::Test
  SEED = 20_261_229
  COUNT = 14
  LIMIT = 2**60 # 値の大きさの見積りの上限。63 ビットのあふれを起こさない入力だけを作る。

  # 小さな乱数生成器による、あふれない Int プログラムの生成(固定 seed)。
  class Generator
    def initialize(seed)
      @rng = Random.new(seed)
    end

    def program
      funcs = Array.new(@rng.rand(1..2)) { |i| function(i) }
      main = body(nil, funcs, "m")
      "#{funcs.map { |f| f[:text] }.join("\n")}\ndef main: Int\n#{main[:text]}end\n"
    end

    private

    def function(index)
      name = "f#{index}"
      inner = body(%w[a b], [], name)
      { name: name, text: "def #{name}(a: Int, b: Int): Int\n#{inner[:text]}end\n" }
    end

    # 文の並びと末尾式。変数の値の大きさを 10^5 未満に保つ(代入のたびに % 100003)。
    def body(params, funcs, _name)
      vars = params ? params.dup : []
      lines = []
      3.times { lines << assign(vars, funcs) }
      lines << while_loop(vars, funcs)
      lines << if_stmt(vars, funcs)
      lines << "  #{expr(vars, funcs, 2).first}\n"
      { text: lines.join }
    end

    def assign(vars, funcs)
      name = "v#{vars.length}"
      text = "  #{name} = (#{expr(vars, funcs, 2).first}) % 100003\n"
      vars << name
      text
    end

    def while_loop(vars, funcs)
      var = vars.sample(random: @rng) || "0"
      counter = "k#{vars.length}"
      assign_text = vars.empty? ? "" : "    #{var} = (#{expr(vars, funcs, 2).first}) % 100003\n"
      limit = @rng.rand(0..4)
      "  #{counter} = 0\n  while #{counter} < #{limit}\n#{assign_text}    #{counter} = #{counter} + 1\n  end\n"
    end

    def if_stmt(vars, funcs)
      var = vars.sample(random: @rng)
      return "" unless var

      else_value = "(#{expr(vars, funcs, 1).first}) % 100003"
      "  if #{cond(vars, funcs)}\n    #{var} = #{@rng.rand(0..50)}\n  else\n    #{var} = #{else_value}\n  end\n"
    end

    def cond(vars, funcs)
      op = %w[< <= > >= == !=].sample(random: @rng)
      "#{expr(vars, funcs, 1).first} #{op} #{expr(vars, funcs, 1).first}"
    end

    # [式の文字列, |値| の上限の見積り]。割る数は、まれに 0 になりうる式も使う(trap も比べる)。
    def expr(vars, funcs, depth)
      return leaf(vars) if depth.zero? || @rng.rand < 0.2

      left, lb = expr(vars, funcs, depth - 1)
      right, rb = expr(vars, funcs, depth - 1)
      combine(@rng.rand(7), [left, lb], [right, rb], funcs)
    end

    def combine(kind, left_part, right_part, funcs)
      left, lb = left_part
      right, rb = right_part
      case kind
      when 0 then ["(#{left} + #{right})", lb + rb]
      when 1 then ["(#{left} - #{right})", lb + rb]
      when 2 then lb * rb < LIMIT ? ["(#{left} * #{right})", lb * rb] : ["(#{left} + #{right})", lb + rb]
      when 3 then ["(#{left} / #{divisor(right)})", lb]
      when 4 then ["(#{left} % #{divisor(right)})", [lb, 9].max]
      when 5 then ["(0 - #{left})", lb]
      else call_or(left, lb, right, rb, funcs)
      end
    end

    # 割る数は、たいてい 1..9 の定数にして、ゼロ除算は2割ほどにとどめる(trap の比較も残す)。
    def divisor(expression) = @rng.rand < 0.8 ? @rng.rand(1..9).to_s : expression

    def call_or(left, lbound, right, rbound, funcs)
      return ["(#{left} + #{right})", lbound + rbound] if funcs.empty?

      ["#{funcs.sample(random: @rng)[:name]}(#{left}, #{right})", 100_003]
    end

    def leaf(vars)
      return [@rng.rand(0..99).to_s, 99] if vars.empty? || @rng.rand < 0.4

      [vars.sample(random: @rng), 100_003]
    end
  end

  def programs
    gen = Generator.new(SEED)
    fixed = [
      "def main: Int\n  6 * 7\nend\n",
      "def main: Int\n  7 / (3 - 3)\nend\n",
      "def f(n: Int): Int\n  f(n + 1)\nend\n\ndef main: Int\n  f(0)\nend\n",
      "def fact(n: Int): Int\n  if n <= 1\n    1\n  else\n    n * fact(n - 1)\n  end\nend\n\n" \
      "def main: Int\n  fact(20)\nend\n"
    ]
    fixed + Array.new(COUNT) { gen.program }
  end

  def reference_results(src)
    %w[ast mir opt].map { |via| NativeHelpers.luma_cli(["run", src, "--via", via]) }
  end

  def test_vm_paths_agree_on_generated_programs
    Dir.mktmpdir("luma-diff") do |dir|
      programs.each_with_index do |text, i|
        src = File.join(dir, "p#{i}.lm")
        File.write(src, text)
        ast, mir, opt = reference_results(src)
        assert_equal ast, mir, "ast と mir が不一致 (#{i})\n#{text}"
        assert_equal ast, opt, "ast と opt が不一致 (#{i})\n#{text}"
      end
    end
  end

  # 生成は常に行い(バイト列の検査)、実行できる環境ではネイティブの結果を3つの基準と比べる。
  def test_native_matches_reference_paths
    ran = 0
    Dir.mktmpdir("luma-diff") do |dir|
      programs.each_with_index do |text, i|
        elf, _o, err, status, src = NativeHelpers.build(dir, text, name: "p#{i}.lm")
        assert_equal [0, ""], [status, err], "生成に失敗 (#{i})\n#{text}"
        expected = reference_results(src).uniq
        assert_equal 1, expected.length, "基準どうしが不一致 (#{i})"
        NativeHelpers.when_runnable("diff #{i}") do
          ran += 1
          assert_equal expected.first, NativeHelpers.run_elf(elf), "ネイティブが不一致 (#{i})\n#{text}"
        end
      end
    end
    puts "native diff: #{ran} 件を実行(#{programs.length} 件を生成)"
  end

  # 変異: ネイティブ側の演算をわざと間違えた生成器(サブクラス)を作る。加算を減算にする、< を <= にする、など。
  # 生成バイト列は常に変わる(実行できない環境でも検出できる)。実行できる環境では、出力の差も検出する。
  def mutants
    add_as_sub = Class.new(Luma::Native::CodeGen) do
      def alu_for(operator) = operator == :add ? :sub : super
    end
    sub_as_add = Class.new(Luma::Native::CodeGen) do
      def alu_for(operator) = operator == :sub ? :add : super
    end
    lt_as_le = Class.new(Luma::Native::CodeGen) do
      def condition_for(operator) = operator == :lt ? :le : super
    end
    { add_as_sub: add_as_sub, sub_as_add: sub_as_add, lt_as_le: lt_as_le }
  end

  def test_mutations_are_detected
    text = "def main: Int\n  a = 20\n  b = 3\n  c = 0\n  if b < 3\n    c = 1\n  else\n    c = 5\n  end\n  " \
           "(a + b) * (a - b) + a / b + a % b + c\nend\n"
    Dir.mktmpdir("luma-diff") do |dir|
      src = File.join(dir, "m.lm")
      File.write(src, text)
      expected = NativeHelpers.luma_cli(["run", src])
      good = compile_bytes(src, Luma::Native::CodeGen)
      mutants.each do |name, klass|
        bad = compile_bytes(src, klass)
        refute_equal good, bad, "#{name}: 変異がバイト列に現れない"
        path = File.join(dir, "bad.elf")
        File.binwrite(path, bad, perm: 0o755)
        NativeHelpers.when_runnable("mutation #{name}") do
          refute_equal expected, NativeHelpers.run_elf(path), "#{name}: 差分テストが変異を検出できない"
        end
      end
    end
  end

  def compile_bytes(src, codegen_class)
    cli = Luma::CLI.new(["native", src, "-o", "/dev/null"], stdout: StringIO.new, stderr: StringIO.new)
    mir = cli.send(:lower_to_mir, Luma::SourceFile.new(path: src, text: File.read(src)))
    Luma::Native::Compiler.new(codegen_class: codegen_class).compile(mir, render: :message.to_proc).elf
  end
end

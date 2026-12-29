# frozen_string_literal: true

require "fileutils"
require "c1_scale_helpers"

# Issue #104: 増え方の回帰テストが動かす Luma プログラムと、その実行(C0 の VM。決定的な指標を返す)。
# scratch は呼出し側の一時ディレクトリ(終了時に消える。DiffHarness::Scratch)。
module C1ScalePrograms
  COMPILER = File.join(File.expand_path("..", __dir__), "compiler")
  M = C1ScaleHelpers

  module_function

  # compiler/ の Json 整形器で、count 個の文字列要素の配列を整形する(stdout は整形結果のバイト数)。
  def json_run(scratch, count)
    run_program(scratch, "json#{count}", json_program(count), %w[json.lm])
  end

  # compiler/bytecode.lm の定数表(Luma::Bc.add_const)へ、異なる整数定数を count 個、それぞれ2回足す(stdout は「表の長さ 最後の添字」)。
  def const_table_run(scratch, count)
    run_program(scratch, "consts#{count}", const_table_program(count),
                %w[bytecode.lm ty.lm decls.lm ast.lm span.lm strutil.lm])
  end

  # 関数を count 個並べた Luma プログラムを、C1(c1_lbc)の build で動かす。[指標, 出力の .lbc のバイト数]。
  def c1_build_run(scratch, c1_lbc, count)
    dir = File.join(scratch, "prog#{count}")
    FileUtils.mkdir_p(dir)
    src = File.join(dir, "main.lm")
    File.write(src, many_functions(count))
    out = File.join(dir, "out.lbc")
    [M.run_lbc(c1_lbc, ["build", src, "-o", out]), File.size?(out).to_i]
  end

  def run_program(scratch, name, text, libraries)
    dir = File.join(scratch, name)
    FileUtils.mkdir_p(dir)
    libraries.each { |file| FileUtils.cp(File.join(COMPILER, file), dir) }
    File.write(File.join(dir, "main.lm"), text)
    M.run_lbc(M.c0_build(File.join(dir, "main.lm"), File.join(dir, "main.lbc")), [])
  end

  def const_table_program(count)
    <<~LUMA
      require "bytecode"
      require "std/io"

      def main: Unit
        consts: Array[Const] = []
        index = Map[String, Int]()
        i = 0
        last = 0
        while i < #{count}
          last = Luma::Bc.add_const(consts, index, ConstInt(i))
          last = Luma::Bc.add_const(consts, index, ConstInt(i))
          i = i + 1
        end
        puts("\#{consts.len()} \#{last}")
        ()
      end
    LUMA
  end

  def json_program(count)
    <<~LUMA
      require "json"
      require "std/bytes"
      require "std/io"

      def main: Unit
        xs: Array[Json] = []
        i = 0
        while i < #{count}
          xs.push(JStr("element-#{'x' * 12}"))
          i = i + 1
        end
        text = Luma::Json.pretty(JArr(xs))
        puts("\#{bytesize(text)}")
        ()
      end
    LUMA
  end

  def many_functions(count)
    defs = (0...count).map do |i|
      "def f#{i}(a: Int, b: Int): Int\n  c = a + b * #{i}\n  if c > #{i}\n    c - 1\n  else\n    c + 1\n  end\nend\n"
    end
    "#{defs.join("\n")}\ndef main: Unit\n  x = f0(1, 2)\n  ()\nend\n"
  end
end

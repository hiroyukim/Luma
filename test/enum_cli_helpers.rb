# frozen_string_literal: true

require "test_helper"
require "tmpdir"

# 列挙型のCLIテスト(Issue #16)で共有するプログラムと、一時ファイルへ書いて別プロセスで実行する補助。
module EnumCLIHelpers
  include LumaTestHelper

  PROGRAM = <<~LUMA
    enum Shape
      Circle(Int)
      Rect(Int, Int)
      Empty
    end
    def area(s: Shape): Int
      case s
      in Circle(r)
        3 * r * r
      in Rect(w, h)
        w * h
      in Empty
        0
      end
    end
    def main: Int
      area(Circle(2)) + area(Rect(3, 4)) + area(Empty)
    end
  LUMA

  def run_text(text, *args)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "prog.lm")
      File.write(path, text)
      return run_luma(*args, path)
    end
  end
end

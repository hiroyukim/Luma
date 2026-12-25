# frozen_string_literal: true

# Issue #52 の Map[K, V] のプログラム集(型検査・差分・GC・.lbcのテストが共有する)。
# 根拠: ADR 0058 決定2(メソッド6個、挿入順、削除→再挿入は末尾、キーは Int/String/Bool、値は任意)、ADR 0061。
module MapPrograms
  PRELUDE = <<~LUMA
    def get_or(m: Map[Int, Int], k: Int, d: Int): Int
      case m.get(k)
      in Some(v)
        v
      in None
        d
      end
    end
    def get_s(m: Map[String, Int], k: String, d: Int): Int
      case m.get(k)
      in Some(v)
        v
      in None
        d
      end
    end
    def get_b(m: Map[Bool, Int], k: Bool, d: Int): Int
      case m.get(k)
      in Some(v)
        v
      in None
        d
      end
    end
    def b2i(b: Bool): Int
      if b
        1
      else
        0
      end
    end
    def label(n: Int): String
      "k\#{n}"
    end
  LUMA

  EXTRA = <<~LUMA
    struct Pt
      x: Int
      y: Int
    end
    struct Box
      m: Map[Int, Int]
    end
    def fill(m: Map[Int, Int], n: Int): Unit
      i = 0
      while i < n
        m.set(i, i * 3)
        i = i + 1
      end
    end
    def make(n: Int): Map[Int, Int]
      m = Map[Int, Int]()
      fill(m, n)
      m
    end
    def tick(xs: Array[Int], v: Int): Int
      xs.push(v)
      v
    end
  LUMA

  # main の本体から、実行できるソースを作る。
  def self.source(body) = "#{PRELUDE}#{EXTRA}def main: Int\n#{body.lines.map { |l| "  #{l}" }.join}end\n"

  # 名前 => ソース。trap(code・メッセージ・Spanが全経路で一致する)。Map 自体は trap を起こさない。
  TRAPS = {
    "trap in the key before the value" => "m = Map[Int, Int]()\nm.set(1 / 0, 2 / 0)\n0\n",
    "trap in the key of get" => "m = Map[Int, Int]()\nget_or(m, 1 % 0, 0)\n",
    "trap in the value of set" => "m = Map[Int, Int]()\nm.set(1, 1 / 0)\n0\n",
    "trap in the receiver before the arguments" => "make(1 / 0).len()\n"
  }.transform_values { |body| source(body) }.freeze
end

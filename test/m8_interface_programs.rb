# frozen_string_literal: true

require "interface_programs"

# Issue #42 のMIR経路(interface/impl・メソッド呼出し)で使う、値・trapのプログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0026(静的解決・`Type@Iface.method`・孤児規則)、ADR 0050。Bytesを使わないものだけ(Bytesは範囲外でH001)。
# 型を持つプログラム部品(M8InterfaceProgramsのモジュール長を抑えるために分ける)。
module M8InterfaceTypes
  COLOR = <<~LUMA
    enum Color
      Red
      Green
      Custom(Int)
    end
    interface Code
      def code: Int
      def plus(k: Int): Int
    end
    impl Code for Color
      def code: Int
        case self
        in Red
          1
        in Green
          2
        in Custom(n)
          n
        end
      end
      def plus(k: Int): Int
        self.code() + k
      end
    end
  LUMA

  # 構造体を返すメソッド・文字列と配列のフィールド・1つの型が2つのインターフェースを実装する(メソッド名は別)。
  COUNTER = <<~LUMA
    struct Counter
      n: Int
      label: String
      xs: Array[Int]
    end
    interface Step
      def advance: Counter
    end
    interface Show
      def width: Int
    end
    impl Step for Counter
      def advance: Counter
        Counter.new(n: self.n + 1, label: self.label, xs: self.xs)
      end
    end
    impl Show for Counter
      def width: Int
        bytesize(self.label) + self.xs[1]
      end
    end
  LUMA
end

module M8InterfacePrograms
  P = InterfacePrograms
  COLOR = M8InterfaceTypes::COLOR
  COUNTER = M8InterfaceTypes::COUNTER

  def self.main(body) = P.main_text(body)

  DIV = <<~LUMA
    interface Div
      def by(d: Int): Int
    end
    struct Num
      v: Int
    end
    impl Div for Num
      def by(d: Int): Int
        self.v / d
      end
    end
  LUMA

  LOOP = <<~LUMA
    interface Loop
      def down(n: Int): Int
    end
    struct Z
      v: Int
    end
    impl Loop for Z
      def down(n: Int): Int
        self.down(n + 1)
      end
    end
  LUMA

  TICK = "def tick(xs: Array[Int], v: Int): Int\n  xs.push(v)\n  v\nend\n"

  SHAPES = "#{P::SHAPE}#{P::RECT}".freeze

  # 名前 => [ソース, 期待する値]
  VALUES = {
    "struct impls with a method calling a method" => [P::PROGRAM, P::PROGRAM_VALUE],
    "enum impl with case on self" => [
      "#{COLOR}#{main("a = Custom(40)\ng = Green\nr = Red\ng.code() * 100 + a.plus(2) + r.plus(10)\n")}", 253
    ],
    "method returning a struct, chained" => [
      "#{COUNTER}#{main("c = Counter.new(n: 0, label: \"abc\", xs: [1, 2])\n" \
                        "c.advance().advance().n * 10 + c.width()\n")}", 25
    ],
    "method result in a loop" => [
      "#{SHAPES}#{main("r = Rect.new(w: 2, h: 3)\ni = 0\ns = 0\nwhile i < 5\n  s = s + r.scale(i)\n  " \
                       "i = i + 1\nend\ns\n")}", 60
    ],
    "method as an argument of a function" => [
      "#{SHAPES}def twice(n: Int): Int\n  n * 2\nend\n" \
      "#{main("twice(Rect.new(w: 1, h: 5).area()) + Rect.new(w: 2, h: 2).scale(3)\n")}", 22
    ],
    "arguments evaluate left to right after the receiver" => [
      "#{SHAPES}#{TICK}#{main("log: Array[Int] = []\nr = Rect.new(w: 3, h: 3)\n" \
                              "v = r.scale(tick(log, 1) + tick(log, 2) * 10)\n" \
                              "v * 100 + log[0] * 10 + log[1]\n")}", 18_912
    ],
    "method inside a conditional" => [
      "#{SHAPES}#{main("r = Rect.new(w: 2, h: 5)\nif r.area() > 9\n  r.scale(2)\nelse\n  0\nend\n")}", 20
    ]
  }.freeze

  # 名前 => ソース(どの経路でもtrapし、同じcode・メッセージ・Span)
  TRAPS = {
    "division by zero inside a method" => "#{DIV}#{main("Num.new(v: 7).by(0)\n")}",
    "recursion limit inside a method" => "#{LOOP}#{main("Z.new(v: 1).down(0)\n")}",
    "trap in an argument before the call" => "#{DIV}#{main("Num.new(v: 7).by(1 / 0)\n")}"
  }.freeze
end

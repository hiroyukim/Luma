# frozen_string_literal: true

require "generic_sources"

# Option/Result・最小のジェネリクス・try の差分テストで共有するプログラムと期待値(Issue #16 の2番目の単位、ADR 0019)。
module GenericPrograms
  include GenericSources

  # 定数の組立て用。`main` の本体を行の並びで渡す(M4Helpers#main_of と同じ形。定数の初期化にはインスタンスメソッドを呼べない)。
  def self.main(*lines) = "def main: Int\n#{lines.map { |l| "  #{l}\n" }.join}end\n"

  def self.case_int(subject, some_arm, none_arm, ctor: "Some", none: "None")
    "case #{subject}\nin #{ctor}(v)\n  #{some_arm}\nin #{none}\n  #{none_arm}\nend"
  end

  GENERIC_VALUES = {
    "local inference from Some" => [[GenericPrograms.main("x = Some(3)", case_int("x", "v", "0"))], 3],
    "None from declared type" => [
      [GenericPrograms.main("y: Option[Int] = None", case_int("y", "v", "9"))], 9
    ],
    "nested Option" => [
      [GenericPrograms.main("z: Option[Option[Int]] = Some(None)",
                            "case z\nin Some(inner)\n#{case_int('inner', 'v', '5')}\nin None\n  0\nend")], 5
    ],
    "Option in array" => [
      [GenericPrograms.main("xs: Array[Option[Int]] = []", "xs.push(None)", "xs.push(Some(4))",
                            case_int("xs[1]", "v", "0"))], 4
    ],
    "Option in struct field" => [
      ["struct Box\n  v: Option[Int]\nend\n",
       GenericPrograms.main("b = Box.new(v: None)", case_int("b.v", "v", "8"))], 8
    ],
    "Ok with declared error type" => [
      [GenericPrograms.main("r: Result[Int, String] = Ok(2)", "case r\nin Ok(v)\n  v\nin Err(e)\n  0\nend")], 2
    ]
  }.freeze

  PROGRAMS = {
    "option some and none" => [[OPTION_FNS, main("get(pick(true)) * 10 + get(pick(false))")], 69],
    "result ok and err" => [[RESULT_FNS, main("show(div(10, 2)) + show(div(1, 0))")], 16],
    "user generic enum with two params" => [
      [GENERIC_ENUMS, main("case Both(3, true)\nin Both(a, b)\n  if b\n    a\n  else\n    0\n  end\nend")], 3
    ],
    "recursive generic enum" => [[GENERIC_ENUMS, main("total(Cons(1, Cons(2, Cons(3, Nil))))")], 6],
    "try unwraps Ok" => [[TRY_FNS, main("value(add(2, 3))")], 5],
    "try returns the Err early" => [[TRY_FNS, main("value(add(2, 0)) + value(add(0, 5))")], -24],
    "try inside an expression with pending values" => [
      [TRY_FNS, main("value(inline(2, 3)) + value(inline(2, 0)) + value(inline(0, 1))")], 23 - 12 - 12
    ],
    "try changes the Ok type" => [
      [TRY_FNS, main("case flag(2)\nin Ok(b)\n  if b\n    1\n  else\n    0\n  end\nin Err(e)\n  9\nend")], 1
    ],
    "try stops evaluation after Err" => [
      [TRY_FNS, main("log: Array[Int] = []", "a = value(trace(log, 0))", "b = value(trace(log, 4))",
                     "log[0] * 100 + log[1] * 10 + log[2] + a + b")], 100 + 10 + 2 - 12 + 4
    ]
  }.merge(GENERIC_VALUES).transform_values { |(parts, expected)| [parts.join, expected] }.freeze
end

# frozen_string_literal: true

require "enum_programs"

# 固定seedのランダムな列挙型プログラム(Issue #34の差分テスト用)。ループは必ず終わり、除算は0で割ることがある。
module M8EnumRandom
  SHAPE = EnumPrograms::SHAPE
  AREA = EnumPrograms::AREA

  module_function

  def program(rng)
    body = Array.new(rng.rand(1..3)) { statement(rng) }.join
    head = "a = #{rng.rand(0..3)}\n  b = #{rng.rand(0..2)}\n  i = 0\n  s = #{shape(rng)}\n  t = s\n"
    "#{SHAPE}#{AREA}def main: Int\n  #{head}  while i < #{rng.rand(0..4)}\n#{body}    i = i + 1\n  end\n  " \
      "area(s) + area(t) + #{int(rng, 2)}\nend\n"
  end

  def statement(rng)
    case rng.rand(5)
    when 0 then "    s = #{shape(rng)}\n"
    when 1 then "    t = s\n"
    when 2 then "    a = area(s) + area(t)\n"
    when 3 then "    b = #{case_expression(rng)}\n"
    else "    t = #{shape(rng)}\n"
    end
  end

  # 腕の値は式(除算を含みうる)。束縛 r・w・h は腕の中だけで使う。
  def case_expression(rng)
    "case s\n    in Circle(r)\n      r\n    in Rect(w, h)\n      #{int(rng,
                                                                       1)}\n    else\n      #{rng.rand(0..3)}\n    end"
  end

  def shape(rng)
    case rng.rand(3)
    when 0 then "Circle(#{int(rng, 1)})"
    when 1 then "Rect(#{int(rng, 1)}, #{int(rng, 1)})"
    else "Empty"
    end
  end

  def int(rng, depth)
    leaves = [rng.rand(0..4).to_s, "a", "b", "i"]
    return leaves.sample(random: rng) if depth.zero? || rng.rand < 0.3

    op = %w[+ - * / %].sample(random: rng)
    "(#{int(rng, depth - 1)} #{op} #{int(rng, depth - 1)})"
  end
end

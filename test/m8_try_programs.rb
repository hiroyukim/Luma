# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 単引用符の `#{}` はLumaのソース(補間)であり、Rubyの補間ではない

# Issue #38 のMIR `try(expr)` 経路で使う、値・trapのプログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0019(try: Okは中身、Errは関数から返る。エラー型は完全一致、評価順は左から右)、ADR 0041、compiler_blueprint 3.6・12節 M8。
# ソースは行の並び(Lumaの文字列補間は単引用符で書く)。
module M8TryPrograms
  def self.src(*lines) = "#{lines.join("\n")}\n"

  def self.main(*lines) = src("def main: Int", *lines.map { |line| "  #{line}" }, "end")

  HALF = src("def half(n: Int): Result[Int, String]", "  if n % 2 == 0", "    Ok(n / 2)", "  else",
             '    Err("odd#{n}")', "  end", "end")
  # Result を Int にする。Err は 0 - (メッセージのバイト数)。
  SHOW = src("def show(r: Result[Int, String]): Int", "  case r", "  in Ok(v)", "    v", "  in Err(e)",
             "    0 - bytesize(e)", "  end", "end")
  QUARTER = src("def quarter(n: Int): Result[Int, String]", "  h = try(half(n))", "  q = try(half(h))", "  Ok(q)",
                "end")
  BASE = "#{HALF}#{SHOW}#{QUARTER}".freeze

  MIX = src("def mix(a: Int, b: Int): Result[Int, String]", "  Ok(try(half(a)) * 100 + try(half(b)))", "end")
  BIG = src("def big(n: Int): Result[Bool, String]", "  h = try(half(n))", "  Ok(h > 2)", "end")
  PICK = src("def pick(n: Int): Result[Int, String]", "  if try(half(n)) > 2", "    Ok(10)", "  else", "    Ok(20)",
             "  end", "end")
  PING = src("def ping(n: Int): Result[Unit, String]", "  if n > 0", "    Ok(())", "  else", '    Err("neg")', "  end",
             "end", "def run(n: Int): Result[Int, String]", "  try(ping(n))", "  Ok(n)", "end")
  ARRAY_MK = src("def mk(n: Int): Result[Array[Int], String]", "  if n > 0", "    Ok([n, n + 1])", "  else",
                 '    Err("empty")', "  end", "end", "def second(n: Int): Result[Int, String]", "  xs = try(mk(n))",
                 "  Ok(xs[1])", "end")
  NESTED = src("def wrap(n: Int): Result[Int, String]", "  Ok(n + 1)", "end", "def deep(n: Int): Result[Int, String]",
               "  Ok(try(wrap(try(half(n)))))", "end")
  LOOPS = src("def total(limit: Int): Result[Int, String]", "  i = 0", "  sum = 0", "  while i < limit",
              "    sum = sum + try(half(i * 2))", "    i = i + 1", "  end", "  Ok(sum)", "end",
              "def bad(limit: Int): Result[Int, String]", "  i = 0", "  sum = 0", "  while i < limit",
              "    sum = sum + try(half(i + 2))", "    i = i + 1", "  end", "  Ok(sum)", "end")
  STEP = src("def step(log: Array[Int], n: Int): Result[Int, String]", "  log.push(n)", "  if n > 2", '    Err("big")',
             "  else", "    Ok(n)", "  end", "end",
             "def run(log: Array[Int]): Result[Int, String]", "  a = try(step(log, 1))", "  b = try(step(log, 5))",
             "  c = try(step(log, 2))", "  Ok(a + b + c)", "end")
  FLAG = src("def flag(log: Array[Int], n: Int): Result[Bool, String]", "  log.push(n)", "  if n > 5", '    Err("x")',
             "  else", "    Ok(n > 2)", "  end", "end",
             "def both(log: Array[Int], n: Int): Result[Bool, String]", "  Ok(n > 0 && try(flag(log, n)))", "end",
             "def main: Int", "  log: Array[Int] = []", "  a = both(log, 0)", "  b = both(log, 3)",
             "  c = both(log, 9)",
             "  d = case c", "  in Ok(v)", "    1", "  in Err(e)", "    7", "  end", "  log.push(d)",
             "  log[0] * 100 + log[1] * 10 + log[2]", "end")
  ORDER = src("def add(a: Int, b: Int): Int", "  a * 10 + b", "end", "def f(x: Int, y: Int): Result[Int, String]",
              "  Ok(add(try(half(x)), try(half(y))))", "end")
  ARM = src("def g(o: Option[Int]): Result[Int, String]", "  case o", "  in Some(x)", "    Ok(try(half(x)))",
            "  in None",
            "    Ok(0)", "  end", "end")
  RECURSIVE = src("def count(n: Int): Result[Int, String]", "  if n == 0", '    Err("done")', "  else",
                  "    Ok(try(count(n - 1)) + 1)", "  end", "end")
  STRUCT = src("struct P", "  x: Int", "  y: Int", "end", "def mk(n: Int): Result[P, String]",
               "  Ok(P.new(x: n, y: n * 2))", "end", "def f(n: Int): Result[Int, String]", "  p = try(mk(n))",
               "  Ok(p.x + p.y)", "end")
  USER_ERR = src("enum E", "  Bad(Int)", "  Worse", "end", "def g(n: Int): Result[Int, E]", "  if n > 0", "    Ok(n)",
                 "  else", "    Err(Bad(n))", "  end", "end", "def f(n: Int): Result[String, E]", "  v = try(g(n))",
                 '  Ok("v#{v}")', "end", "def main: Int", "  case f(0 - 3)", "  in Ok(s)",
                 "    bytesize(s)", "  in Err(e)",
                 "    case e", "    in Bad(k)", "      k", "    in Worse", "      0", "    end", "  end", "end")
  AFTER_TRY = src("def f(n: Int): Result[Int, String]", "  Ok(try(half(n)) / 0)", "end")

  # 名前 => [ソース, 期待する値]
  VALUES = {
    "ok unwraps" => ["#{BASE}#{main('show(quarter(12))')}", 3],
    "err at the first try" => ["#{BASE}#{main('show(quarter(3))')}", -4],
    "err at the second try" => ["#{BASE}#{main('show(quarter(6))')}", -4],
    "pending left operand is discarded on err" => [
      "#{BASE}#{MIX}#{main('show(mix(4, 6)) * 1000 + show(mix(4, 5)) * 10 + show(mix(3, 6))')}", 203_000 - 40 - 4
    ],
    "try changes the ok type" => [
      "#{HALF}#{BIG}#{main('case big(8)', 'in Ok(b)', '  if b', '    1', '  else', '    2', '  end', 'in Err(e)',
                           '  9', 'end')}", 1
    ],
    "try in an if condition" => ["#{HALF}#{PICK}#{SHOW}#{main('show(pick(8)) + show(pick(2)) + show(pick(1))')}", 26],
    "try as a statement of unit type" => [
      "#{PING}#{SHOW}#{main('show(run(5)) * 10 + show(run(0 - 1))')}", 47
    ],
    "try with an array payload" => ["#{ARRAY_MK}#{SHOW}#{main('show(second(4)) * 10 + show(second(0))')}", 45],
    "nested try" => ["#{HALF}#{NESTED}#{SHOW}#{main('show(deep(10)) * 10 + show(deep(7))')}", 56],
    "try inside a loop returns early" => [
      "#{HALF}#{LOOPS}#{SHOW}#{main('show(total(4)) * 100 + show(bad(5))')}", 600 - 4
    ],
    "err stops later evaluation" => [
      "#{STEP}#{SHOW}#{main('log: Array[Int] = []', 'r = show(run(log))', 'log[0] * 1000 + log[1] * 100 + r + 100')}",
      1000 + 500 - 3 + 100
    ],
    "try on the right of a short circuit" => [FLAG, 397],
    "try arguments are evaluated left to right" => [
      "#{HALF}#{ORDER}#{SHOW}#{main('show(f(4, 6)) + show(f(3, 5)) + show(f(4, 5))')}", 23 - 4 - 4
    ],
    "try in a case arm" => [
      "#{HALF}#{ARM}#{SHOW}#{main('show(g(Some(8))) * 100 + show(g(Some(3))) * 10 + show(g(None))')}", 400 - 40
    ],
    "recursive try" => ["#{RECURSIVE}#{SHOW}#{main('show(count(5))')}", -4],
    "try of a struct payload" => ["#{STRUCT}#{SHOW}#{main('show(f(3))')}", 9],
    "err returns before a later trap" => ["#{BASE}#{AFTER_TRY}#{main('show(f(3))')}", -4],
    "try with a user enum error type" => [USER_ERR, -3]
  }.freeze

  TRAPS = {
    "trap in the operand" => "#{BASE}#{src('def f(n: Int): Result[Int, String]', '  Ok(try(half(n / 0)))', 'end')}" \
                             "#{main('show(f(4))')}",
    "trap after an ok try" => "#{BASE}#{AFTER_TRY}#{main('show(f(4))')}",
    "recursion limit through try" => "#{src('def f(n: Int): Result[Int, String]', '  Ok(try(f(n + 1)) + 1)', 'end')}" \
                                     "#{SHOW}#{main('show(f(0))')}"
  }.freeze

  # 固定seedの乱数プログラム。try の連鎖(段数・引数・演算を乱数で選ぶ)。
  module Random
    def self.program(rng)
      steps = Array.new(rng.rand(1..4)) { rng.rand(0..9) }
      lines = steps.each_with_index.map { |n, i| "  v#{i} = try(half(#{n} + #{rng.rand(0..3)}))" }
      sum = steps.each_index.map { |i| "v#{i}" }.join(" + ")
      chain = M8TryPrograms.src("def chain: Result[Int, String]", *lines, "  Ok(#{sum})", "end")
      "#{BASE}#{chain}#{M8TryPrograms.main('show(chain())')}"
    end
  end
end
# rubocop:enable Lint/InterpolationCheck

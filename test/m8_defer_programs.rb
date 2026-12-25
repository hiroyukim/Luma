# frozen_string_literal: true

# rubocop:disable Lint/InterpolationCheck -- 単引用符の `#{}` はLumaのソース(補間)であり、Rubyの補間ではない

# Issue #39 のMIR defer 経路で使う、プログラム集(差分テストとgc-stressが共有する)。
# 根拠: ADR 0020(deferは実行時に登録、登録時のローカルの写しを見る、関数の終了時に逆順、追加失敗は元の失敗に付加)、ADR 0048。
module M8DeferPrograms
  def self.src(*lines) = "#{lines.join("\n")}\n"

  def self.main(*lines) = src("def main: Int", *lines.map { |line| "  #{line}" }, "end")

  # ログ(1要素の配列)に「10倍して足す」。実行順がそのまま10進の桁の並びになる。
  PUSH = ->(expr) { "acc.set(0, acc[0] * 10 + #{expr})" }

  # 名前 => [プログラム, 期待する値]。値の根拠は各行のコメント。
  VALUES = {
    # 登録は 1, 2。本体は 0。実行は 2, 1 → 021。
    "reverse order" => [
      src("def work(acc: Array[Int]): Int", "  defer do", "    #{PUSH['1']}", "  end", "  defer do", "    #{PUSH['2']}",
          "  end", "  #{PUSH['0']}", "  7", "end") +
        main("acc = [0]", "r = work(acc)", "r * 1000 + acc[0]"), 7021
    ],
    # 登録時のローカルの写しを見る: x は登録時の 1。登録後に 5 へ変えても本体は 1 を見る。
    "snapshot of locals" => [
      src("def work(acc: Array[Int]): Int", "  x = 1", "  defer do", "    #{PUSH['x']}", "  end", "  x = 5", "  x",
          "end") +
        main("acc = [0]", "r = work(acc)", "r * 100 + acc[0]"), 501
    ],
    # 本体の中の代入は関数のローカルへ戻らない。
    "assignment in the body does not leak" => [
      src("def work(acc: Array[Int]): Int", "  x = 1", "  defer do", "    x = 9", "    #{PUSH['x']}", "  end", "  x",
          "end") +
        main("acc = [0]", "r = work(acc)", "r * 100 + acc[0]"), 109
    ],
    # ループで登録した3つ(i = 0, 1, 2)は、反復ごとの写しを見て、逆順(2, 1, 0)に実行される。
    "defers registered in a loop" => [
      src("def work(acc: Array[Int]): Int", "  i = 0", "  while i < 3", "    defer do", "      #{PUSH['i + 1']}",
          "    end", "    i = i + 1", "  end", "  i", "end") +
        main("acc = [0]", "r = work(acc)", "r * 1000 + acc[0]"), 3321
    ],
    # 実行されなかった defer は登録されない。
    "defer in an untaken branch is not registered" => [
      src("def work(acc: Array[Int], c: Bool): Int", "  if c", "    defer do", "      #{PUSH['1']}", "    end",
          "  end", "  defer do", "    #{PUSH['2']}", "  end", "  0", "end") +
        main("acc = [0]", "a = work(acc, false)", "b = work(acc, true)", "acc[0]"), 221
    ],
    # return(分岐)・ループの途中の return でも、登録済みのものだけが逆順に実行される。
    "return from inside a loop" => [
      src("def work(acc: Array[Int], limit: Int): Int", "  i = 0", "  while i < 10", "    defer do",
          "      #{PUSH['i + 1']}", "    end", "    if i == limit", "      return i * 10", "    end", "    i = i + 1",
          "  end", "  99", "end") +
        main("acc = [0]", "r = work(acc, 2)", "r * 1000 + acc[0]"), 20_321
    ],
    # 外側で宣言だけされた(登録時に未代入の)名前を、本体が先に代入してから読む: 登録時には読まない(写さない)。
    "body assigns an outer unassigned name before reading it" => [
      src("def work(acc: Array[Int], c: Bool): Int", "  if c", "    z = 5", "  end", "  defer do", "    z = 1",
          "    acc.set(0, z)", "  end", "  3", "end") +
        main("acc = [0]", "r = work(acc, false)", "r * 10 + acc[0]"), 31
    ],
    # 文字列・配列(ヒープ値)を写しとして持つ。後から別の文字列へ変えても、本体は登録時の文字列を見る。
    "string snapshot" => [
      src("def work(acc: Array[Int], n: Int): Int", '  s = "ab#{n}"', "  defer do", "    #{PUSH['bytesize(s)']}",
          "  end", '  s = "z"', '  t = "#{s}#{n}#{s}"', "  bytesize(t)", "end") +
        main("acc = [0]", "r = work(acc, 12)", "r * 100 + acc[0]"), 404
    ]
  }.freeze

  # 固定seedの乱数プログラム。deferの登録(定数・登録時の変数の写し・条件付き・ループ内・資源のclose・失敗する本体)、
  # 条件付きreturn、ゼロ除算を混ぜる。値・trap(notes込み)・資源のclose順が全経路で一致することを見る。
  module Random
    def self.program(rng)
      lines = Array.new(rng.rand(2..7)) { statement(rng) }.flatten
      work = M8DeferPrograms.src("def work(acc: Array[Int], a: Int, b: Int): Int", "  x = 0", *lines, "  x", "end")
      call = ["acc = [0]", "r = work(acc, #{rng.rand(0..4)}, #{rng.rand(0..2)})", "r * 100000 + acc[0]"]
      "#{work}#{M8DeferPrograms.main(*call)}"
    end

    def self.statement(rng)
      case rng.rand(0..8)
      when 0, 1 then ["  defer do", "    #{PUSH[rng.rand(1..9)]}", "  end"]
      when 2 then ["  defer do", "    #{PUSH['x + 1']}", "  end"]
      when 3 then ["  x = x + #{rng.rand(1..5)}"]
      when 4 then ["  if a > #{rng.rand(0..3)}", "    return x + #{rng.rand(0..3)}", "  end"]
      when 5 then ["  if b > 0", "    defer do", "      #{PUSH[rng.rand(1..9)]}", "    end", "  end"]
      else more(rng)
      end
    end

    def self.more(rng)
      case rng.rand(0..3)
      when 0 then ["  x = x + 100 / b"]
      when 1 then ["  h = open_resource(\"r\")", "  defer do", "    close_resource(h)", "  end"]
      when 2 then ["  defer do", "    t = 7 / b", "  end"]
      else ["  i = 0", "  while i < #{rng.rand(1..3)}", "    defer do", "      #{PUSH['i + 1']}", "    end",
            "    i = i + 1", "  end"]
      end
    end
  end
end
# rubocop:enable Lint/InterpolationCheck

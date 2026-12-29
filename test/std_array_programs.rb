# frozen_string_literal: true

# rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のケース表と Luma のソース

# Issue #95 の Std::Array(Luma製)のプログラム集。根拠: Issue #95 の受け入れ条件、ADR 0059(組込みは len・pop・push・set・添字)、
# ADR 0128(暫定判断: 非破壊=コピー、範囲外は Option の None、index_of は Int・String の具体型)。
# 値の期待は、配列の定義(挿入・削除・部分列・連結)から手で導いた。
module StdArrayPrograms
  REQUIRES = %w[io array].map { |m| "require \"std/#{m}\"\n" }.join

  PRELUDE = <<~LUMA
    def join_ints(xs: Array[Int]): String
      out = ""
      i = 0
      while i < xs.len()
        if i > 0
          out = "\#{out},"
        end
        out = "\#{out}\#{xs[i]}"
        i = i + 1
      end
      "[\#{out}]"
    end

    def join_strs(xs: Array[String]): String
      out = ""
      i = 0
      while i < xs.len()
        if i > 0
          out = "\#{out},"
        end
        out = "\#{out}\#{xs[i]}"
        i = i + 1
      end
      "[\#{out}]"
    end

    def show(o: Option[Array[Int]]): String
      case o
      in Some(a)
        join_ints(a)
      in None
        "none"
      end
    end

    def show_strs(o: Option[Array[String]]): String
      case o
      in Some(a)
        join_strs(a)
      in None
        "none"
      end
    end

    def show_idx(o: Option[Int]): String
      case o
      in Some(i)
        "some:\#{i}"
      in None
        "none"
      end
    end

    def abc: Array[Int]
      [10, 20, 30]
    end

    def none_ints: Array[Int]
      xs: Array[Int] = []
      xs
    end
  LUMA

  def self.program(body)
    "#{REQUIRES}\n#{PRELUDE}\ndef main: Unit\n#{body.lines.map { |l| "  #{l}" }.join}end\n"
  end

  # 名前 => [main の本体, 期待する標準出力]。節は Issue #95 の受け入れ条件の項目と ADR 0128 の決定番号。
  CASES = {
    # insert(決定2: 0 <= i <= len。i == len は末尾へ追加。範囲外は None)
    "insert middle" => ["puts(show(Std::Array.insert[Int](abc(), 1, 15)))", "[10,15,20,30]"],
    "insert head" => ["puts(show(Std::Array.insert[Int](abc(), 0, 5)))", "[5,10,20,30]"],
    "insert tail (i == len)" => ["puts(show(Std::Array.insert[Int](abc(), 3, 40)))", "[10,20,30,40]"],
    "insert into empty" => ["puts(show(Std::Array.insert[Int](none_ints(), 0, 7)))", "[7]"],
    "insert past end is none" => ["puts(show(Std::Array.insert[Int](abc(), 4, 1)))", "none"],
    "insert negative is none" => ["puts(show(Std::Array.insert[Int](abc(), 0 - 1, 1)))", "none"],
    "insert into empty at 1 is none" => ["puts(show(Std::Array.insert[Int](none_ints(), 1, 1)))", "none"],
    # remove_at(決定2: 0 <= i < len)
    "remove_at middle" => ["puts(show(Std::Array.remove_at[Int](abc(), 1)))", "[10,30]"],
    "remove_at head" => ["puts(show(Std::Array.remove_at[Int](abc(), 0)))", "[20,30]"],
    "remove_at last" => ["puts(show(Std::Array.remove_at[Int](abc(), 2)))", "[10,20]"],
    "remove_at == len is none" => ["puts(show(Std::Array.remove_at[Int](abc(), 3)))", "none"],
    "remove_at negative is none" => ["puts(show(Std::Array.remove_at[Int](abc(), 0 - 1)))", "none"],
    "remove_at on empty is none" => ["puts(show(Std::Array.remove_at[Int](none_ints(), 0)))", "none"],
    "remove_at only element" => ["puts(show(Std::Array.remove_at[Int]([5], 0)))", "[]"],
    # slice(決定3: start と len。0 <= start、0 <= len、start + len <= 長さ。Std::Bytes.slice と同じ)
    "slice middle" => ["puts(show(Std::Array.slice[Int](abc(), 1, 2)))", "[20,30]"],
    "slice whole" => ["puts(show(Std::Array.slice[Int](abc(), 0, 3)))", "[10,20,30]"],
    "slice zero length at end" => ["puts(show(Std::Array.slice[Int](abc(), 3, 0)))", "[]"],
    "slice zero length at head" => ["puts(show(Std::Array.slice[Int](abc(), 0, 0)))", "[]"],
    "slice too long is none" => ["puts(show(Std::Array.slice[Int](abc(), 1, 3)))", "none"],
    "slice start past end is none" => ["puts(show(Std::Array.slice[Int](abc(), 4, 0)))", "none"],
    "slice negative start is none" => ["puts(show(Std::Array.slice[Int](abc(), 0 - 1, 1)))", "none"],
    "slice negative len is none" => ["puts(show(Std::Array.slice[Int](abc(), 1, 0 - 1)))", "none"],
    "slice of empty" => ["puts(show(Std::Array.slice[Int](none_ints(), 0, 0)))", "[]"],
    # concat(決定4: 全域。新しい配列)
    "concat" => ["puts(join_ints(Std::Array.concat[Int](abc(), [1, 2])))", "[10,20,30,1,2]"],
    "concat empty left" => ["puts(join_ints(Std::Array.concat[Int](none_ints(), abc())))", "[10,20,30]"],
    "concat empty right" => ["puts(join_ints(Std::Array.concat[Int](abc(), none_ints())))", "[10,20,30]"],
    "concat both empty" => ["puts(join_ints(Std::Array.concat[Int](none_ints(), none_ints())))", "[]"],
    # index_of(決定5: 最初の位置。見つからなければ None。Int と String の具体型)
    "index_of_int first match" => ["puts(show_idx(Std::Array.index_of_int([4, 7, 7, 9], 7)))", "some:1"],
    "index_of_int last" => ["puts(show_idx(Std::Array.index_of_int([4, 7, 9], 9)))", "some:2"],
    "index_of_int missing" => ["puts(show_idx(Std::Array.index_of_int([4, 7, 9], 5)))", "none"],
    "index_of_int empty" => ["puts(show_idx(Std::Array.index_of_int(none_ints(), 5)))", "none"],
    "index_of_string" => ["puts(show_idx(Std::Array.index_of_string([\"a\", \"bc\", \"d\"], \"bc\")))", "some:1"],
    "index_of_string missing" => ["puts(show_idx(Std::Array.index_of_string([\"a\"], \"b\")))", "none"],
    # 要素型 String(決定1: ジェネリック関数。型引数は明示する)
    "String elements insert" => ["puts(show_strs(Std::Array.insert[String]([\"a\", \"c\"], 1, \"b\")))", "[a,b,c]"],
    "String elements slice" => ["puts(show_strs(Std::Array.slice[String]([\"a\", \"b\", \"c\"], 1, 1)))", "[b]"],
    "String elements remove_at" => ["puts(show_strs(Std::Array.remove_at[String]([\"a\", \"b\"], 0)))", "[b]"],
    "String elements concat" => ["puts(join_strs(Std::Array.concat[String]([\"a\"], [\"b\"])))", "[a,b]"],
    # 決定6: 非破壊(入力は変わらない。結果は別の配列)
    "insert leaves the input unchanged" => [<<~L, "[10,20,30]/[10,15,20,30]"],
      xs = abc()
      ys = Std::Array.insert[Int](xs, 1, 15)
      puts("\#{join_ints(xs)}/\#{show(ys)}")
    L
    "remove_at leaves the input unchanged" => [<<~L, "[10,20,30]/[10,30]"],
      xs = abc()
      ys = Std::Array.remove_at[Int](xs, 1)
      puts("\#{join_ints(xs)}/\#{show(ys)}")
    L
    "result is a separate array (mutating it does not touch the input)" => [<<~L, "[10,20,30]/[99,20,30]"],
      xs = abc()
      ys = Std::Array.slice[Int](xs, 0, 3)
      case ys
      in Some(a)
        a.set(0, 99)
        puts("\#{join_ints(xs)}/\#{join_ints(a)}")
      in None
        puts("none")
      end
    L
    "concat result is separate from both inputs" => [<<~L, "[1]/[2]/[99,2]"],
      a = [1]
      b = [2]
      c = Std::Array.concat[Int](a, b)
      c.set(0, 99)
      puts("\#{join_ints(a)}/\#{join_ints(b)}/\#{join_ints(c)}")
    L
    # 大きい配列(固定seed: LCG x' = (x * 1103515245 + 12345) mod 2^31、seed 42)。操作列の後の長さ・先頭・末尾・総和
    "large array (seed 42, 400 elements)" => [<<~L, nil]
      xs: Array[Int] = []
      x = 42
      n = 0
      while n < 400
        x = (x * 1103515245 + 12345) % 2147483648
        xs.push(x % 1000)
        n = n + 1
      end
      a = Std::Array.insert[Int](xs, 200, 7777)
      b = case a
          in Some(v)
            Std::Array.remove_at[Int](v, 0)
          in None
            Some(none_ints())
          end
      c = case b
          in Some(v)
            Std::Array.slice[Int](v, 100, 250)
          in None
            Some(none_ints())
          end
      case c
      in Some(v)
        total = 0
        j = 0
        while j < v.len()
          total = total + v[j]
          j = j + 1
        end
        d = Std::Array.concat[Int](v, xs)
        puts("\#{v.len()} \#{v[0]} \#{v[v.len() - 1]} \#{total} \#{d.len()} \#{show_idx(Std::Array.index_of_int(v, 7777))}")
      in None
        puts("none")
      end
    L
  }.freeze

  # 大きい配列の期待値を Ruby で、同じ LCG から作る(Luma の Int は任意精度、/ と % は非負の範囲では Ruby と同じ)。
  def self.large_expected
    x = 42
    xs = Array.new(400) { (x = ((x * 1_103_515_245) + 12_345) % 2_147_483_648) % 1000 }
    a = xs.dup.insert(200, 7777)
    v = a.drop(1).slice(100, 250)
    idx = v.index(7777)
    "#{v.length} #{v.first} #{v.last} #{v.sum} #{v.length + xs.length} #{idx ? "some:#{idx}" : 'none'}"
  end
end

# rubocop:enable Metrics/ModuleLength

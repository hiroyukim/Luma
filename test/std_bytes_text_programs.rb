# frozen_string_literal: true

# Issue #54 の Std::Bytes・Std::Text のプログラム集(ADR 0057 決定2・3、ADR 0063)。値の期待は仕様の規則から手で導いた。
module StdBytesTextPrograms
  REQUIRES = "require \"std/bytes\"\nrequire \"std/text\"\n"

  # Option[Int] を Int にする(None は -1)、復号結果を value*10+width にする(None は -1)。
  PRELUDE = <<~LUMA
    def oi(o: Option[Int]): Int
      case o
      in Some(n)
        n
      in None
        0 - 1
      end
    end

    def dec(b: Bytes, pos: Int): Int
      case Std::Text.decode_scalar(b, pos)
      in Some(d)
        (d.value * 10) + d.width
      in None
        0 - 1
      end
    end

    def lc(b: Bytes, offset: Int): Int
      case Std::Text.line_column(b, offset)
      in Some(p)
        (p.line * 1000) + p.column
      in None
        0 - 1
      end
    end

    def empty: Bytes
      xs: Array[Int] = []
      bytes_from_array(xs)
    end

    def bs(xs: Array[Int]): Bytes
      Std::Bytes.from_array(xs)
    end
  LUMA

  def self.main(body) = "#{REQUIRES}\n#{PRELUDE}\ndef main: Int\n#{"#{body}\n".lines.map { |l| "  #{l}" }.join}end\n"

  def self.arr(*bytes) = "[#{bytes.join(', ')}]"
  def self.bytes(*bytes) = "bs(#{arr(*bytes)})"
  def self.utf8(str) = str.empty? ? "empty()" : bytes(*str.bytes)

  # 名前 => [本体, 期待する値]。コメントの節は ADR 0057 の決定番号。
  BYTES = {
    # 決定2: get・slice・concat・from_array・length
    "get" => ['Std::Bytes.get(to_bytes("abc"), 1)', 98],
    "length" => ['Std::Bytes.length(to_bytes("あa"))', 4],
    "length of empty" => ["Std::Bytes.length(empty())", 0],
    "slice start and length" => ['Std::Bytes.length(Std::Bytes.slice(to_bytes("hello"), 1, 3))', 3],
    "slice content" => ['Std::Bytes.get(Std::Bytes.slice(to_bytes("hello"), 1, 3), 0)', 101],
    "concat" => ['b = Std::Bytes.concat(to_bytes("ab"), to_bytes("c"))' \
                 "\n(Std::Bytes.length(b) * 1000) + Std::Bytes.get(b, 2)", 3099],
    "from_array" => ["b = #{bytes(7, 0, 255)}\n(Std::Bytes.length(b) * 1000) + Std::Bytes.get(b, 2)", 3255],
    # 決定2: equals(== が使えないのでループで書く)
    "equals same content" => ['if Std::Bytes.equals(to_bytes("abc"), to_bytes("abc"))' \
                              "\n  1\nelse\n  0\nend", 1],
    "equals different byte" => ['if Std::Bytes.equals(to_bytes("abc"), to_bytes("abd"))' \
                                "\n  1\nelse\n  0\nend", 0],
    "equals different length" => ['if Std::Bytes.equals(to_bytes("abc"), to_bytes("ab"))' \
                                  "\n  1\nelse\n  0\nend", 0],
    "equals both empty" => ["if Std::Bytes.equals(empty(), empty())\n  1\nelse\n  0\nend", 1],
    "equals empty and non-empty" => ["if Std::Bytes.equals(empty(), #{bytes(0)})\n  1\nelse\n  0\nend", 0],
    "equals compares bytes 0 and 255" => [
      "if Std::Bytes.equals(#{bytes(0, 255)}, #{bytes(0, 255)})\n  1\nelse\n  0\nend", 1
    ],
    # 決定2: starts_with
    "starts_with yes" => ['if Std::Bytes.starts_with(to_bytes("hello"), to_bytes("he"))' \
                          "\n  1\nelse\n  0\nend", 1],
    "starts_with no" => ['if Std::Bytes.starts_with(to_bytes("hello"), to_bytes("hx"))' \
                         "\n  1\nelse\n  0\nend", 0],
    "starts_with empty prefix" => ['if Std::Bytes.starts_with(to_bytes("a"), empty())' \
                                   "\n  1\nelse\n  0\nend", 1],
    "starts_with prefix longer" => ['if Std::Bytes.starts_with(to_bytes("a"), to_bytes("ab"))' \
                                    "\n  1\nelse\n  0\nend", 0],
    "starts_with whole value" => ['if Std::Bytes.starts_with(to_bytes("ab"), to_bytes("ab"))' \
                                  "\n  1\nelse\n  0\nend", 1],
    # 決定2: index_of(Option[Int])
    "index_of first match" => ['oi(Std::Bytes.index_of(to_bytes("abcabc"), to_bytes("bc")))', 1],
    "index_of at the end" => ['oi(Std::Bytes.index_of(to_bytes("abc"), to_bytes("c")))', 2],
    "index_of not found" => ['oi(Std::Bytes.index_of(to_bytes("abc"), to_bytes("d")))', -1],
    "index_of empty needle is 0" => ['oi(Std::Bytes.index_of(to_bytes("abc"), empty()))', 0],
    "index_of empty needle in empty" => ["oi(Std::Bytes.index_of(empty(), empty()))", 0],
    "index_of needle longer" => ['oi(Std::Bytes.index_of(to_bytes("a"), to_bytes("ab")))', -1],
    "index_of overlapping prefix" => ['oi(Std::Bytes.index_of(to_bytes("aaab"), to_bytes("aab")))', 1],
    "index_of whole value" => ['oi(Std::Bytes.index_of(to_bytes("abc"), to_bytes("abc")))', 0]
  }.transform_values { |(body, expected)| [main(body), expected] }.freeze

  # 範囲外などの trap: 名前 => [ソース, code]。stdlib の中の組込みの trap が、そのまま伝わる。
  TRAPS = {
    "get out of range" => [main('Std::Bytes.get(to_bytes("ab"), 2)'), "LUMA-R006"],
    "get negative" => [main('Std::Bytes.get(to_bytes("ab"), -1)'), "LUMA-R006"],
    "slice out of range" => [main('Std::Bytes.length(Std::Bytes.slice(to_bytes("ab"), 1, 2))'), "LUMA-R006"],
    "from_array element out of range" => [main("Std::Bytes.length(#{bytes(256)})"), "LUMA-R007"],
    "from_array negative element" => [main("Std::Bytes.length(#{bytes(-1)})"), "LUMA-R007"]
  }.freeze
end

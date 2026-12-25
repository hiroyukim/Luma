# frozen_string_literal: true

# Issue #53 の Bytes / String 組込み5つのプログラム集の共通部分(型検査・差分・GC・.lbcのテストが共有する)。
# 根拠: ADR 0057 決定1(bytes_get・bytes_slice・bytes_concat・bytes_from_array・string_from_utf8)、ADR 0062。
module BytesBuiltinsPrograms
  # Some なら「文字数*1000 + バイト数」、None なら -1(入力が正しいUTF-8かどうかと中身を1つの Int にする)。
  DECODE = <<~LUMA
    def decode(b: Bytes): Int
      case string_from_utf8(b)
      in Some(s)
        (scalar_count(s) * 1000) + bytesize(s)
      in None
        0 - 1
      end
    end
  LUMA

  # 空の Bytes(`[]` は要素型を決められないので、型付きの宣言から作る)。
  EMPTY = "def empty: Bytes\n  xs: Array[Int] = []\n  bytes_from_array(xs)\nend\n"

  # 5つの命令をすべて使う .lbc 往復用のプログラム。bytes_concat(slice("あ"の3バイト), [97]) は E3 81 82 61。
  LBC_SOURCE = <<~LUMA.freeze
    #{DECODE}def main: Int
      b = bytes_concat(bytes_slice(to_bytes("xあy"), 1, 3), bytes_from_array([97]))
      decode(b) + bytes_get(b, 3)
    end
  LUMA

  def self.main(body) = "def main: Int\n#{"#{body}\n".lines.map { |line| "  #{line}" }.join}end\n"

  PIECES = [[97], [195, 169], [227, 129, 130], [240, 159, 152, 128], [237, 160, 128], [192, 175], [244, 144, 128, 128],
            [128], [255], [227, 129], [224, 128, 128], [237, 159, 191], [244, 143, 191, 191]].freeze

  # 固定seedで作る、UTF-8として正しい列(部品の連結)と正しくない列を混ぜたバイト列8個。
  def self.random_lines(seed)
    rng = Random.new(seed)
    Array.new(8) { Array.new(rng.rand(0..4)) { PIECES.sample(random: rng) }.flatten }
  end

  def self.bytes_expression(bytes) = bytes.empty? ? "empty()" : "bytes_from_array([#{bytes.join(', ')}])"

  # 各行を `decode`(Some なら文字数*1000+バイト数、None なら -1)に渡し、行の番号で重みを付けて足す。
  def self.random_program(seed)
    body = random_lines(seed).each_with_index.map do |bytes, i|
      "  total = total + (decode(#{bytes_expression(bytes)}) * #{i + 1})\n"
    end.join
    "#{EMPTY}#{DECODE}def main: Int\n  total = 0\n#{body}  total\nend\n"
  end

  # Rubyの判定(オラクル)。UTF-8として正しければ 文字数*1000+バイト数、そうでなければ -1。
  def self.decoded(bytes)
    text = bytes.pack("C*").force_encoding(Encoding::UTF_8)
    text.valid_encoding? ? (text.length * 1000) + text.bytesize : -1
  end

  def self.expected_total(seed)
    random_lines(seed).each_with_index.sum { |bytes, i| decoded(bytes) * (i + 1) }
  end
end

# frozen_string_literal: true

require "host_term_helpers"

# Issue #97(偽端末つきの結合試験基盤)のテスト側の部品。実端末・PTY に触れない。本体(lib/)には入れない。
# 根拠: Issue #97 受け入れ条件、ADR 0107、ADR 0124(仮想スクリーンの解釈範囲)。
module TermScreenHelpers
  include HostTermHelpers

  # エスケープ列を解釈する最小の仮想スクリーン。解釈するのは、制御文字(CR・LF・BS・TAB)、CSI の
  # H/f(位置)・A/B/C/D(移動)・G(列)・d(行)・J/K(消去)・m(装飾は無視)・?...h/l(モード切替は無視)だけ。
  # 解釈できない列は黙って捨てず `unknown` に残す(テストが検査できる)。
  class VirtualScreen # rubocop:disable Metrics/ClassLength -- 解釈する列ごとの小さな私有メソッド
    attr_reader :rows, :cols, :row, :col, :unknown

    def initialize(rows: 24, cols: 80)
      @rows = rows
      @cols = cols
      @cells = Array.new(rows) { Array.new(cols, " ") }
      @row = 0
      @col = 0
      @unknown = []
    end

    # バイト列を食わせる。UTF-8 として解釈する(不正なバイトは U+FFFD)。
    def feed(bytes)
      chars = bytes.dup.force_encoding(Encoding::UTF_8).scrub.chars
      index = 0
      index = step(chars, index) while index < chars.size
      self
    end

    # 末尾の空白を除いた行の配列。
    def lines = @cells.map { |line| line.join.rstrip }

    # 末尾の空行を除いた全体(比較用)。
    def text = lines.join("\n").sub(/\n+\z/, "")

    private

    def step(chars, index)
      char = chars[index]
      return escape(chars, index) if char == "\e"

      control_or_print(char)
      index + 1
    end

    def control_or_print(char)
      case char
      when "\r" then @col = 0
      when "\n" then line_feed
      when "\b" then @col = [@col - 1, 0].max
      when "\t" then @col = [((@col / 8) + 1) * 8, @cols - 1].min
      else put(char) if char.ord >= 0x20
      end
    end

    def put(char)
      if @col >= @cols
        @col = 0
        line_feed
      end
      @cells[@row][@col] = char
      @col += 1
    end

    def line_feed
      if @row == @rows - 1
        @cells.shift
        @cells << Array.new(@cols, " ")
      else
        @row += 1
      end
    end

    def escape(chars, index)
      return index + 1 unless chars[index + 1] == "["

      stop = index + 2
      stop += 1 while stop < chars.size && !chars[stop].match?(/[@-~]/)
      return chars.size if stop >= chars.size # 途中で切れた列は捨てる

      csi(chars[(index + 2)...stop].join, chars[stop])
      stop + 1
    end

    def csi(params, final)
      return if params.start_with?("?") && %w[h l].include?(final)

      numbers = params.split(";", -1).map { |p| p.empty? ? nil : p.to_i }
      first = numbers[0]
      dispatch(final, numbers, first) || (@unknown << "\e[#{params}#{final}")
    end

    # 解釈できたら true、できなければ nil(呼び出し側が unknown に残す)。
    def dispatch(final, numbers, first)
      case final
      when "J", "K" then erase(final, first || 0)
      when "m" then true
      when "A", "B", "C", "D" then move_by(final, first || 1)
      else move(final, numbers, first)
      end
    end

    def move(final, numbers, first)
      case final
      when "H", "f" then place((numbers[0] || 1) - 1, (numbers[1] || 1) - 1)
      when "G" then place(@row, (first || 1) - 1)
      when "d" then place((first || 1) - 1, @col)
      end
    end

    def erase(final, mode) = final == "J" ? erase_display(mode) : erase_line(mode)

    def place(row, col)
      @row = row.clamp(0, @rows - 1)
      @col = col.clamp(0, @cols - 1) # 0 も真(Ruby)なので、解釈できた印を兼ねる
    end

    def move_by(final, count)
      case final
      when "A" then place(@row - count, @col)
      when "B" then place(@row + count, @col)
      when "C" then place(@row, @col + count)
      else place(@row, @col - count)
      end
    end

    def erase_display(mode)
      case mode
      when 0 then erase_line(0) && @cells[(@row + 1)..].each { |line| line.fill(" ") }
      when 1 then erase_line(1) && @cells[0...@row].each { |line| line.fill(" ") }
      when 2, 3 then @cells.each { |line| line.fill(" ") }
      else return nil
      end
      true
    end

    def erase_line(mode)
      line = @cells[@row]
      case mode
      when 0 then line.fill(" ", @col)
      when 1 then line.fill(" ", 0..@col)
      when 2 then line.fill(" ")
      else return nil
      end
      true
    end
  end

  # 標準入力(キー列 input を持つ偽の端末)と標準出力(書かれたバイトを残す偽の端末)で Host::Fds を作る。
  def screen_fds(input: "", size: [24, 80], readable: true, **)
    stdin = FakeTty.new(input: input, size: size, readable: readable)
    stdout = FakeTty.new(size: size)
    err = StringIO.new
    fds = Luma::Host::Fds.new(stdin: stdin, stdout: stdout, stderr: err, file_system: Luma::Host::FileSystem.new, **)
    [fds, stdin, stdout, err]
  end

  # Luma のソースを偽の端末で実行し、[結果, 仮想スクリーン, stdin, stdout, 標準エラー文字列] を返す。
  def run_on_screen(source, input: "", size: [24, 80])
    fds, stdin, stdout, err = screen_fds(input: input, size: size)
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(parse(source)))
    result = Luma::VM.new(fds: fds).run(program)
    fds.restore_terminals
    [result, VirtualScreen.new(rows: size[0], cols: size[1]).feed(stdout.written), stdin, stdout, err.string]
  end
end

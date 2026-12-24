# frozen_string_literal: true

module Luma
  # 表示用の位置。行・列とも1始まり。列はUnicodeスカラー値単位。
  Location = Struct.new(:line, :column, keyword_init: true)

  # パス・UTF-8本文・行開始バイト位置一覧を保持する。
  # ファイルを読むのはCLI(Host)であり、SourceFile自身は開かない。
  class SourceFile
    attr_reader :id, :path, :text, :line_starts

    def initialize(path:, text:, id: 0)
      @id = id
      @path = path
      @text = text.dup.force_encoding(Encoding::UTF_8).freeze
      @line_starts = compute_line_starts.freeze
    end

    def bytesize
      @text.bytesize
    end

    def valid_utf8?
      @text.valid_encoding?
    end

    # バイト位置 -> 1始まりの行・列。区間は半開なので offset == bytesize も許可する。
    def location(byte_offset)
      raise ArgumentError, "byte offset out of range: #{byte_offset}" unless byte_offset.between?(0, bytesize)

      index = line_index(byte_offset)
      start = @line_starts[index]
      prefix = @text.byteslice(start, byte_offset - start).force_encoding(Encoding::UTF_8).scrub
      Location.new(line: index + 1, column: prefix.length + 1)
    end

    def slice(span)
      @text.byteslice(span.start_byte, span.length)
    end

    private

    # LF直後を次の行の開始とする。CRLFのCRは前の行の末尾に含まれる。
    def compute_line_starts
      starts = [0]
      bytes = @text.b
      pos = 0
      while (nl = bytes.index("\n", pos))
        starts << (nl + 1)
        pos = nl + 1
      end
      starts
    end

    def line_index(byte_offset)
      lo = 0
      hi = @line_starts.length - 1
      while lo < hi
        mid = (lo + hi + 1) / 2
        if @line_starts[mid] <= byte_offset
          lo = mid
        else
          hi = mid - 1
        end
      end
      lo
    end
  end
end

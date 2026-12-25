# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "file_type_helpers"

# Issue #61(SH1の単位2: read_line と Std::FS.read_text の置換)。
# 根拠: docs/spec/self_hosting.md 6・7節(SH1)、ADR 0070(暫定判断)、ADR 0056 決定3、ADR 0069、
# compiler_blueprint 9節(行数: LFが改行、CRLFのLFが1つの改行、CRは数えない)。
# すべて、参照評価器・VM・--gc-stress のVMの3つで同じ結果になることを確かめる(run_agreeing)。
class ReadLineTextTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 行数の大半は、検査対象のLumaのソース
  include FileTypeHelpers

  LINE_HELPERS = <<~'LUMA'
    def line_str(r: Result[Option[String], IoError]): String
      case r
      in Ok(o)
        case o
        in Some(s)
          "[#{s}]"
        in None
          "eof"
        end
      in Err(e)
        kind_name(e.kind)
      end
    end

    def text_str(r: Result[String, Error]): String
      case r
      in Ok(s)
        "<#{s}>"
      in Err(e)
        case e.kind
        in Io(k)
          "Io(#{kind_name(k)}) #{e.message}"
        in Invalid
          "Invalid"
        in Failed
          "Failed"
        end
      end
    end
  LUMA

  def program(body) = "require \"std/fs\"\n#{file_program(body)}\n#{LINE_HELPERS}"

  def run_body(body, files = {}, **) = run_agreeing(program(body), files, **)

  def lines_for(body, files = {}, **) = run_body(body, files, **).out.lines.map(&:chomp)

  # 指定したファイルを開いて、n回 read_line した結果を行ごとに出す。
  def read_lines(content, count, **)
    body = <<~LUMA
      f = must_open("/a", 0)
      i = 0
      while i < #{count}
        puts(line_str(Std::File.read_line(f)))
        i = i + 1
      end
      Std::File.close_quietly(f)
    LUMA
    run = run_body(body, { "/a" => content }, **)
    assert_empty run.fds.open_handles
    run.out.lines.map(&:chomp)
  end

  # --- read_line(ADR 0070 判断1) ---
  def test_lines_split_at_lf_and_last_line_without_lf_is_returned
    assert_equal %w[[a] [b] [c] eof eof], read_lines("a\nb\nc", 5)
  end

  def test_trailing_lf_does_not_make_an_extra_empty_line
    assert_equal %w[[a] eof], read_lines("a\n", 2)
  end

  def test_empty_file_is_eof_and_stays_eof
    assert_equal %w[eof eof], read_lines("", 2)
  end

  def test_blank_lines_are_empty_strings_not_eof
    assert_equal %w[[] [] [x] eof], read_lines("\n\nx", 4)
  end

  # CRLF の LF が1つの改行で、CRは行に含めない。単独のCRは改行ではなく行に残る(examples/lines と同じ)。
  def test_crlf_is_one_newline_and_lone_cr_stays_in_the_line
    assert_equal %w[[a] [b] eof], read_lines("a\r\nb\r\n", 3)
    assert_equal ["[a\rb]", "eof"], read_lines("a\rb", 2)
    assert_equal ["[a\r]", "eof"], read_lines("a\r", 2)
    assert_equal %w[[] eof], read_lines("\r\n", 2)
  end

  # 部分read(1バイトずつ・2バイトずつ)と、マルチバイト文字が読み境界をまたぐ場合。
  def test_multibyte_lines_across_partial_reads
    [1, 2, 5].each do |chunk|
      assert_equal %w[[日本] [語é] eof], read_lines("日本\n語é", 3, read_chunk: chunk), "chunk #{chunk}"
    end
  end

  def test_invalid_utf8_line_is_invalid_data_and_the_next_line_is_still_readable
    assert_equal %w[InvalidData [ok] eof], read_lines("a\xFFb\nok\n".b, 3)
    assert_equal %w[InvalidData eof], read_lines("\xE6\x97".b, 2) # 途中で終わるマルチバイト
  end

  def test_read_line_consumes_only_one_line
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(line_str(Std::File.read_line(f)))
      puts(read_str(f.read(100)))
      Std::File.close_quietly(f)
    LUMA
    assert_equal "[ab]\n[cd\nef]\n", run_body(body, { "/a" => "ab\ncd\nef" }).out
  end

  def test_failure_mid_line_is_err_and_discards_the_partial_line
    body = <<~LUMA
      f = must_open("/flaky", 0)
      puts(line_str(Std::File.read_line(f)))
      Std::File.close_quietly(f)
    LUMA
    run = run_body(body, { "/flaky" => "abcdef\n" }, flaky_after: 2)
    assert_equal "Other\n", run.out
    assert_empty run.fds.open_handles
  end

  def test_read_line_on_a_closed_file_is_closed
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(unit_str(f.close()))
      puts(line_str(Std::File.read_line(f)))
    LUMA
    assert_equal %w[ok Closed], lines_for(body, { "/a" => "x\n" })
  end

  # --- Std::FS.read_text の置換(Issue #61、examples/lines の出力・メッセージを維持) ---
  def test_read_text_returns_the_whole_text_including_crlf
    body = "puts(text_str(Std::FS.read_text(\"/a\")))\n"
    assert_equal "<x\r\ny\r\nz>\n", run_body(body, { "/a" => "x\r\ny\r\nz" }).out
  end

  def test_read_text_of_an_empty_file_is_the_empty_string
    assert_equal ["<>"], lines_for("puts(text_str(Std::FS.read_text(\"/a\")))\n", { "/a" => "" })
  end

  def test_read_text_with_multibyte_characters_split_across_reads
    body = "puts(text_str(Std::FS.read_text(\"/a\")))\n"
    [1, 2, 4].each do |chunk|
      assert_equal ["<日本語é>"], lines_for(body, { "/a" => "日本語é" }, read_chunk: chunk), "chunk #{chunk}"
    end
  end

  # 既存の検査内容(stdlib_io_fs_m7_test・io_error_convert_m7_test): メッセージと kind を維持する。
  def test_read_text_missing_file_keeps_the_message_and_io_other_kind
    out = lines_for("puts(text_str(Std::FS.read_text(\"/none.txt\")))\n")
    assert_equal ["Io(Other) cannot read /none.txt: No such file or directory"], out
  end

  def test_read_text_invalid_utf8_is_io_invalid_data_with_the_old_message
    out = lines_for("puts(text_str(Std::FS.read_text(\"/bad\")))\n", { "/bad" => "a\xFF".b })
    assert_equal ["Io(InvalidData) cannot read /bad: not valid UTF-8"], out
  end

  def test_read_text_failure_while_reading_is_an_err_with_the_reason
    out = lines_for("puts(text_str(Std::FS.read_text(\"/flaky\")))\n", { "/flaky" => "hello" })
    assert_equal ["Io(Other) cannot read /flaky: Input/output error"], out
  end

  def test_read_text_of_a_directory_is_an_err
    out = lines_for("puts(text_str(Std::FS.read_text(\"/d\")))\n", {}, directories: ["/d"])
    assert_equal ["Io(Other) cannot read /d: Is a directory"], out
  end

  # 閉じ忘れが無い: 成功・不正なUTF-8・読みの失敗のすべてで、読んだ後にファイルを閉じる。
  def test_read_text_always_closes_the_file
    body = <<~LUMA
      puts(text_str(Std::FS.read_text("/ok")))
      puts(text_str(Std::FS.read_text("/bad")))
      puts(text_str(Std::FS.read_text("/flaky")))
    LUMA
    run = run_body(body, { "/ok" => "ok", "/bad" => "\xFF".b, "/flaky" => "hello" })
    assert_equal 3, run.fs.opened.size
    assert_empty run.fs.unclosed
    assert_empty run.fds.open_handles
  end

  ALL_LINES_BODY = <<~LUMA
    f = must_open("/a", 0)
    done = false
    while done == false
      case Std::File.read_line(f)
      in Ok(o)
        case o
        in Some(s)
          puts("[\#{s}]")
        in None
          done = true
        end
      in Err(_)
        done = true
      end
    end
    Std::File.close_quietly(f)
    puts(text_str(Std::FS.read_text("/a")))
  LUMA

  # --- 差分テスト(固定seed): 乱数で作った文章を、read_line の連続と read_text で読み、Ruby側の期待と比べる ---
  def test_random_texts_read_by_line_and_whole_match_the_expectation
    random = Random.new(61)
    pieces = ["a", "bc", "日本", "é", "\n", "\n", "\r\n", "\r", " "]
    5.times do
      text = Array.new(random.rand(0..14)) { pieces[random.rand(pieces.size)] }.join
      expected = expected_lines(text)
      out = run_body(ALL_LINES_BODY, { "/a" => text }, read_chunk: random.rand(1..4)).out
      assert_equal "#{expected.map { |l| "[#{l}]\n" }.join}<#{text}>\n", out, text.inspect
    end
  end

  # 行 = LFで切る。CRLFのCRは除く。末尾のLFの後は行を作らない。
  def expected_lines(text)
    return [] if text.empty?

    text.split("\n", -1).tap { |l| l.pop if text.end_with?("\n") }.each_with_index.map do |line, i|
      terminated = i < text.count("\n")
      terminated ? line.delete_suffix("\r") : line
    end
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "file_type_helpers"

# Issue #61(SH1の最初の単位)。根拠: docs/spec/self_hosting.md 6・7節(SH1)、ADR 0065 決定1・2、ADR 0056 決定3〜6、
# ADR 0064(契約)、ADR 0066(Hostのfd操作)、ADR 0069(暫定判断)。
# すべて、参照評価器・VM・--gc-stress のVMの3つで同じ結果になることを確かめる(run_agreeing)。
# 偽ファイル系で、部分read・部分write・EOF・進捗0・失敗・閉じ忘れを検査する。
class FileTypeTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 行数の大半は、検査対象のLumaのソース
  include FileTypeHelpers

  # --- (a) 種別コードから IoKind への対応(ADR 0065 決定1) ---
  def test_kind_codes_map_to_io_kind_in_the_documented_order
    body = <<~'LUMA'
      i = 1
      while i <= 8
        puts("#{i} #{kind_name(Std::File.kind_of_code(i))}")
        i = i + 1
      end
      puts("0 #{kind_name(Std::File.kind_of_code(0))}")
      puts("9 #{kind_name(Std::File.kind_of_code(9))}")
      puts("99 #{kind_name(Std::File.kind_of_code(99))}")
    LUMA
    expected = ["1 NotFound", "2 PermissionDenied", "3 InvalidInput", "4 InvalidData", "5 UnexpectedEof",
                "6 WriteZero", "7 Closed", "8 Other", "0 Other", "9 Other", "99 Other"]
    assert_equal expected, lines_of(body)
  end

  # --- Result[..., IoError] の組立て(kind とメッセージ。ADR 0065 決定1、ADR 0066 判断6) ---
  def test_host_failures_become_io_errors_with_kind_and_message
    body = <<~'LUMA'
      names = ["/none", "/denied", "/dir", "/io-error"]
      i = 0
      while i < names.len()
        case Std::File.open(names[i], 0)
        in Ok(_)
          puts("opened")
        in Err(e)
          puts("#{kind_name(e.kind)}: #{e.message}")
        end
        i = i + 1
      end
    LUMA
    out = lines_of(body, { "/io-error" => "" }, denied: ["/denied"], directories: ["/dir"])
    assert_equal 4, out.size
    ["NotFound: cannot open /none: ", "PermissionDenied: cannot open /denied: ", "InvalidInput: cannot open /dir: ",
     "Other: cannot open /io-error: "].zip(out).each { |prefix, line| assert line.start_with?(prefix), line }
  end

  def test_invalid_open_mode_is_invalid_input_value
    body = <<~LUMA
      case Std::File.open("/a", 9)
      in Ok(_)
        puts("opened")
      in Err(e)
        puts(kind_name(e.kind))
      end
    LUMA
    assert_equal ["InvalidInput"], lines_of(body, { "/a" => "x" })
  end

  # --- (b) Reader: 契約(ADR 0056 決定3) ---
  def test_read_returns_bytes_then_eof_and_eof_stays_eof
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(read_str(f.read(100)))
      puts(read_str(f.read(100)))
      puts(read_str(f.read(100)))
      puts(unit_str(f.close()))
    LUMA
    assert_equal ["[héllo]", "eof", "eof", "ok"], lines_of(body, { "/a" => "héllo" })
  end

  def test_read_with_nonpositive_max_is_invalid_input_and_does_not_consume
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(read_str(f.read(0)))
      puts(read_str(f.read(0 - 1)))
      puts(read_str(f.read(2)))
      Std::File.close_quietly(f)
    LUMA
    assert_equal %w[InvalidInput InvalidInput [he]], lines_of(body, { "/a" => "hello" })
  end

  def test_partial_reads_return_1_to_max_bytes
    body = <<~LUMA
      f = must_open("/a", 0)
      i = 0
      while i < 4
        puts(read_str(f.read(100)))
        i = i + 1
      end
      Std::File.close_quietly(f)
    LUMA
    assert_equal %w[[he] [ll] [o] eof], lines_of(body, { "/a" => "hello" }, read_chunk: 2)
  end

  def test_read_never_returns_more_than_max
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(read_str(f.read(3)))
      puts(read_str(f.read(3)))
      puts(read_str(f.read(3)))
      Std::File.close_quietly(f)
    LUMA
    assert_equal %w[[abc] [de] eof], lines_of(body, { "/a" => "abcde" })
  end

  # 部分成功の後の失敗: 得たバイトを先に返し、失敗は次の呼出しで返る(ADR 0056 決定3)。
  def test_failure_after_partial_success_is_reported_by_the_next_read
    body = <<~LUMA
      f = must_open("/flaky", 0)
      puts(read_str(f.read(100)))
      puts(read_str(f.read(100)))
      puts(bytes_str(Std::File.read_all(f)))
      Std::File.close_quietly(f)
    LUMA
    out = run_agreeing(file_program(body), { "/flaky" => "hello" }, flaky_after: 2)
    assert_equal "[he]\nOther\nOther\n", out.out
    assert_empty out.fds.open_handles
  end

  # --- (c) read_all ---
  def test_read_all_repeats_partial_reads_until_eof
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(bytes_str(Std::File.read_all(f)))
      Std::File.close_quietly(f)
    LUMA
    assert_equal ["<hello world>"], lines_of(body, { "/a" => "hello world" }, read_chunk: 3)
  end

  def test_read_all_of_an_empty_file_is_empty_bytes
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(bytes_str(Std::File.read_all(f)))
      Std::File.close_quietly(f)
    LUMA
    assert_equal ["<>"], lines_of(body, { "/a" => "" })
  end

  def test_read_all_reads_more_than_one_internal_chunk
    body = <<~'LUMA'
      f = must_open("/a", 0)
      case Std::File.read_all(f)
      in Ok(b)
        puts("#{byte_length(b)} #{bytes_get(b, 0)} #{bytes_get(b, byte_length(b) - 1)}")
      in Err(e)
        puts(kind_name(e.kind))
      end
      Std::File.close_quietly(f)
    LUMA
    data = "#{'a' * 9999}z"
    assert_equal ["10000 97 122"], lines_of(body, { "/a" => data })
  end

  def test_read_all_failure_drops_the_bytes_and_returns_the_error
    body = <<~LUMA
      f = must_open("/flaky", 0)
      puts(bytes_str(Std::File.read_all(f)))
      Std::File.close_quietly(f)
    LUMA
    assert_equal ["Other"], lines_of(body, { "/flaky" => "hello" })
  end

  # --- (b)(c) Writer: 契約(ADR 0056 決定4) ---
  def test_write_returns_the_count_written_and_may_be_partial
    body = <<~LUMA
      f = must_open("/o", 1)
      puts(int_str(f.write(to_bytes("hello"))))
      Std::File.close_quietly(f)
    LUMA
    run = run_agreeing(file_program(body), {}, write_chunk: 2)
    assert_equal "ok2\n", run.out
    assert_equal "he", run.fs.files["/o"]
  end

  def test_write_with_no_progress_returns_zero_as_a_value
    body = <<~LUMA
      f = must_open("/o", 1)
      puts(int_str(f.write(to_bytes("abc"))))
      Std::File.close_quietly(f)
    LUMA
    assert_equal ["ok0"], lines_of(body, {}, write_chunk: 0)
  end

  def test_write_all_repeats_partial_writes_until_everything_is_written
    body = <<~LUMA
      f = must_open("/o", 1)
      puts(unit_str(Std::File.write_all(f, to_bytes("hello"))))
      Std::File.close_quietly(f)
    LUMA
    run = run_agreeing(file_program(body), {}, write_chunk: 2)
    assert_equal "ok\n", run.out
    assert_equal "hello", run.fs.files["/o"]
    assert_equal 3, run.fs.writes # 2 + 2 + 1
  end

  def test_write_all_with_no_progress_is_write_zero_and_does_not_loop
    body = <<~LUMA
      f = must_open("/o", 1)
      puts(unit_str(Std::File.write_all(f, to_bytes("abc"))))
      Std::File.close_quietly(f)
    LUMA
    run = run_agreeing(file_program(body), {}, write_chunk: 0)
    assert_equal "WriteZero\n", run.out
    assert_equal 1, run.fs.writes
  end

  def test_write_all_of_empty_bytes_succeeds_without_calling_the_host
    body = <<~LUMA
      f = must_open("/o", 1)
      puts(unit_str(Std::File.write_all(f, to_bytes(""))))
      Std::File.close_quietly(f)
    LUMA
    run = run_agreeing(file_program(body))
    assert_equal ["ok\n", 0], [run.out, run.fs.writes]
  end

  def test_write_all_failure_is_returned_and_what_was_written_stays
    body = <<~LUMA
      f = must_open("/full", 1)
      puts(unit_str(Std::File.write_all(f, to_bytes("hello"))))
      Std::File.close_quietly(f)
    LUMA
    run = run_agreeing(file_program(body), {}, full_after: 3)
    assert_equal "Other\n", run.out
    assert_equal "hel", run.fs.files["/full"]
  end

  def test_open_modes_write_truncates_and_append_keeps
    body = <<~LUMA
      a = must_open("/o", 2)
      Std::File.write_all(a, to_bytes("C"))
      Std::File.close_quietly(a)
      w = must_open("/p", 1)
      Std::File.write_all(w, to_bytes("Z"))
      Std::File.close_quietly(w)
    LUMA
    run = run_agreeing(file_program(body), { "/o" => "AB", "/p" => "old" })
    assert_equal %w[ABC Z], [run.fs.files["/o"], run.fs.files["/p"]]
  end

  # --- (b) Closer: 契約(ADR 0056 決定5)と閉じ忘れ ---
  def test_second_close_is_closed_and_the_fd_is_released
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(unit_str(f.close()))
      puts(unit_str(f.close()))
    LUMA
    run = run_agreeing(file_program(body), { "/a" => "x" })
    assert_equal "ok\nClosed\n", run.out
    assert_empty run.fds.open_handles
    assert_empty run.fs.unclosed
  end

  def test_forgetting_close_leaves_the_fd_open_in_the_ledger
    body = <<~LUMA
      f = must_open("/a", 0)
      puts(read_str(f.read(10)))
    LUMA
    run = run_agreeing(file_program(body), { "/a" => "x" })
    assert_equal 1, run.fds.open_handles.size
    assert_equal 1, run.fs.unclosed.size
  end

  def test_close_quietly_closes_ignores_a_second_close_and_works_in_defer
    body = <<~LUMA
      f = must_open("/a", 0)
      defer do
        Std::File.close_quietly(f)
      end
      Std::File.close_quietly(f)
      puts(unit_str(f.close()))
    LUMA
    run = run_agreeing(file_program(body), { "/a" => "x" })
    assert_equal "Closed\n", run.out
    assert_empty run.fds.open_handles
  end

  # --- ADR 0069 暫定判断: 閉じた後の read・write は Err(Closed) ---
  def test_read_and_write_after_close_are_closed_errors
    body = <<~LUMA
      r = must_open("/a", 0)
      r.close()
      puts(read_str(r.read(10)))
      puts(read_str(r.read(0)))
      puts(bytes_str(Std::File.read_all(r)))
      w = must_open("/o", 1)
      w.close()
      puts(int_str(w.write(to_bytes("x"))))
      puts(unit_str(Std::File.write_all(w, to_bytes("x"))))
      puts(unit_str(Std::File.write_all(w, to_bytes(""))))
    LUMA
    run = run_agreeing(file_program(body), { "/a" => "x" })
    assert_equal "Closed\nClosed\nClosed\nClosed\nClosed\nok\n", run.out
    assert_equal 0, run.fs.writes
  end

  # --- (d) 書出しバッファ(Luma側。Hostはバッファしない) ---
  def test_buffered_writes_reach_the_host_only_when_the_buffer_fills_or_flushes
    body = <<~'LUMA'
      w = Std::File.buffered(must_open("/o", 1), 4)
      puts(int_str(w.write(to_bytes("ab"))))
      puts(int_str(w.write(to_bytes("cd"))))
      puts("pending #{Std::File.pending(w)}")
      puts(int_str(w.write(to_bytes("e"))))
      puts("pending #{Std::File.pending(w)}")
      puts(unit_str(Std::File.flush(w)))
      puts("pending #{Std::File.pending(w)}")
      puts(unit_str(w.close()))
    LUMA
    run = run_agreeing(file_program(body))
    assert_equal "ok2\nok2\npending 4\nok1\npending 1\nok\npending 0\nok\n", run.out
    assert_equal "abcde", run.fs.files["/o"]
    assert_equal 2, run.fs.writes # "abcd" と "e" の2回だけ(5回の write 呼出しをまとめた)
    assert_empty run.fds.open_handles
  end

  def test_nothing_is_written_before_flush_and_a_forgotten_close_loses_it
    body = <<~LUMA
      w = Std::File.buffered(must_open("/o", 1), 100)
      w.write(to_bytes("abc"))
    LUMA
    run = run_agreeing(file_program(body))
    assert_equal ["", 0, 1], [run.fs.files["/o"], run.fs.writes, run.fds.open_handles.size]
  end

  def test_a_write_at_least_as_large_as_the_capacity_bypasses_the_buffer
    body = <<~'LUMA'
      w = Std::File.buffered(must_open("/o", 1), 4)
      w.write(to_bytes("x"))
      w.write(to_bytes("123456"))
      puts("pending #{Std::File.pending(w)}")
      w.close()
    LUMA
    run = run_agreeing(file_program(body))
    assert_equal "pending 0\n", run.out
    assert_equal "x123456", run.fs.files["/o"] # 順序は保たれる(先に溜めた x を流してから書く)
  end

  def test_buffered_close_flushes_closes_the_file_and_a_second_close_is_closed
    body = <<~LUMA
      w = Std::File.buffered(must_open("/o", 1), 100)
      w.write(to_bytes("abc"))
      puts(unit_str(w.close()))
      puts(unit_str(w.close()))
      puts(int_str(w.write(to_bytes("z"))))
    LUMA
    run = run_agreeing(file_program(body))
    assert_equal "ok\nClosed\nClosed\n", run.out
    assert_equal "abc", run.fs.files["/o"]
    assert_empty run.fds.open_handles
  end

  def test_flush_failure_keeps_the_unwritten_bytes_and_close_still_closes_the_file
    body = <<~'LUMA'
      w = Std::File.buffered(must_open("/full", 1), 100)
      w.write(to_bytes("abcde"))
      puts(unit_str(Std::File.flush(w)))
      puts("pending #{Std::File.pending(w)}")
      puts(unit_str(w.close()))
      puts(unit_str(w.close()))
    LUMA
    run = run_agreeing(file_program(body), {}, full_after: 3)
    assert_equal "Other\npending 2\nOther\nClosed\n", run.out
    assert_equal "abc", run.fs.files["/full"] # 3バイトは届き、残り2バイトは届かなかった
    assert_empty run.fds.open_handles
  end

  def test_buffered_with_partial_host_writes_flushes_everything
    body = <<~LUMA
      w = Std::File.buffered(must_open("/o", 1), 8)
      w.write(to_bytes("hello"))
      puts(unit_str(w.close()))
    LUMA
    run = run_agreeing(file_program(body), {}, write_chunk: 2)
    assert_equal ["ok\n", "hello", 3], [run.out, run.fs.files["/o"], run.fs.writes]
  end

  def test_buffered_with_zero_progress_host_is_write_zero
    body = <<~'LUMA'
      w = Std::File.buffered(must_open("/o", 1), 8)
      w.write(to_bytes("hello"))
      puts(unit_str(Std::File.flush(w)))
      puts("pending #{Std::File.pending(w)}")
      w.close()
    LUMA
    run = run_agreeing(file_program(body), {}, write_chunk: 0)
    assert_equal "WriteZero\npending 5\n", run.out
    assert_equal 2, run.fs.writes # 反復しない(flush の1回 + close の flush の1回)
  end

  def test_buffer_capacity_below_one_is_treated_as_one
    body = <<~'LUMA'
      w = Std::File.buffered(must_open("/o", 1), 0)
      w.write(to_bytes("ab"))
      puts("pending #{Std::File.pending(w)}")
      w.close()
    LUMA
    run = run_agreeing(file_program(body))
    assert_equal ["pending 0\n", "ab"], [run.out, run.fs.files["/o"]]
  end

  # --- 差分テスト(固定seed): バッファ書出し→読戻しが、部分read・部分write・容量・分割に依らず元と一致する ---
  def test_random_buffered_round_trips_agree_in_all_three_executors
    rng = Random.new(61)
    24.times do |n|
      data = Array.new(rng.rand(0..120)) { (97 + rng.rand(26)).chr }.join
      pieces = split_randomly(data, rng)
      capacity = rng.rand(0..9)
      options = random_chunks(rng)
      run = run_agreeing(round_trip_program(pieces, capacity), {}, **options)
      assert_equal data, run.fs.files["/o"], "case #{n}: written file"
      assert_equal "<#{data}>\n", run.out, "case #{n}: read back"
      assert_empty run.fds.open_handles, "case #{n}: leak"
    end
  end

  def random_chunks(rng)
    { read_chunk: [nil, rng.rand(1..7)].sample(random: rng), write_chunk: [nil, rng.rand(1..5)].sample(random: rng) }
  end

  def split_randomly(data, rng)
    pieces = []
    rest = data
    until rest.empty?
      take = rng.rand(1..9)
      pieces << rest[0, take]
      rest = rest[take..] || ""
    end
    pieces
  end

  def round_trip_program(pieces, capacity)
    writes = pieces.map { |p| "w.write(to_bytes(\"#{p}\"))" }.join("\n")
    file_program(<<~LUMA)
      w = Std::File.buffered(must_open("/o", 1), #{capacity})
      #{writes}
      w.close()
      r = must_open("/o", 0)
      puts(bytes_str(Std::File.read_all(r)))
      Std::File.close_quietly(r)
    LUMA
  end
end

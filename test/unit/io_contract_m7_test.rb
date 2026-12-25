# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"
require "io_contract_programs"

# Issue #56: Reader・Writer・Closer の契約テスト。根拠: ADR 0056 決定3〜6、ADR 0026(T067)、ADR 0064(方式)。
# 同じケース表を、具体型ごとに展開して適用する(インターフェースを型として使えないため)。
# 参照評価器とVMが、同じ値(と同じtrap)になることも検査する。
class IoContractM7Test < Minitest::Test
  include StdlibPrograms

  P = IoContractPrograms

  def self.slug(name) = name.gsub(/\W+/, "_")

  def check_both(text, expected, label)
    ref, vm = run_both_with_host(text)
    [ref, vm].each do |outcome|
      refute outcome.result.trapped?, "#{label}: #{outcome.result.inspect}"
      assert_equal "#{expected}\n", outcome.stdout, label
    end
  end

  # 決定3: Reader の契約を、具体型ごとに同じケース表で検査する。
  P::READERS.each do |type_label, (type, ctor)|
    P::READER_CASES.each_with_index do |(name, section, data, fail_at, body, expected), i|
      define_method("test_reader_#{slug(type_label)}_#{i}_#{slug(name)}") do
        text = P.reader_program(type, ctor, data, fail_at, body)
        check_both(text, expected, "#{type_label}: #{name} (#{section})")
      end
    end
  end

  # 決定4: Writer.write は 0〜長さ(部分書込みを許す)。
  P::WRITERS.each do |label, (type, ctor)|
    define_method("test_writer_write_#{slug(label)}") do
      check_both(P.writer_program(type, ctor), P::WRITE_EXPECT.fetch(label), "#{label} (ADR 0056 決定4)")
    end
  end

  # 決定4: write_all の反復と、進捗0 の WriteZero。
  P::WRITE_ALL_CASES.each_with_index do |(name, section, room, fail_at, text, expected), i|
    define_method("test_write_all_#{i}_#{slug(name)}") do
      check_both(P.write_all_program(room, fail_at, text), expected, "#{name} (#{section})")
    end
  end

  # 決定3: 読み切りは部分readを反復する。
  P::READ_ALL_CASES.each_with_index do |(name, section, chunk, fail_at, text, expected), i|
    define_method("test_read_all_#{i}_#{slug(name)}") do
      check_both(P.read_all_program(chunk, fail_at, text), expected, "#{name} (#{section})")
    end
  end

  # 決定5: Closer の2回目。
  P::CLOSERS.each do |label, (type, ctor)|
    P::CLOSER_CASES.each do |name, section, body, expected|
      define_method("test_closer_#{slug(label)}_#{slug(name)}") do
        check_both(P.closer_program(type, ctor, body), expected, "#{label}: #{name} (#{section})")
      end
    end
  end

  # 決定5: close_quietly(defer用)。
  P::CLOSE_QUIETLY.each_with_index do |(name, (body, expected)), i|
    define_method("test_close_quietly_#{i}_#{slug(name)}") do
      check_both(P.close_quietly_program(body), expected, "#{name} (ADR 0056 決定5)")
    end
  end

  # ADR 0026: インターフェース名は型として使えない(T067)。標準の Reader も同じ。
  def test_reader_cannot_be_used_as_a_type
    diagnostic = stdlib_error(P::AS_TYPE)
    assert_equal "LUMA-T067", diagnostic.code
  end

  # 決定3〜5: 標準の3つのインターフェースが std/io で宣言される(未実装メソッドは T064)。
  def test_missing_closer_method_is_rejected
    text = "require \"std/io\"\n\nstruct S\n  n: Int\nend\n\nimpl Closer for S\nend\n\ndef main: Int\n  1\nend\n"
    assert_equal "LUMA-T064", stdlib_error(text).code
  end

  def test_missing_reader_method_is_rejected
    text = "require \"std/io\"\n\nstruct S\n  n: Int\nend\n\nimpl Reader for S\nend\n\ndef main: Int\n  1\nend\n"
    assert_equal "LUMA-T064", stdlib_error(text).code
  end

  def test_wrong_writer_signature_is_rejected
    text = "require \"std/io\"\n\nstruct S\n  n: Int\nend\n\nimpl Writer for S\n  " \
           "def write(bytes: Bytes): Result[Bool, IoError]\n    Ok(true)\n  end\nend\n\ndef main: Int\n  1\nend\n"
    assert_equal "LUMA-T065", stdlib_error(text).code
  end
end

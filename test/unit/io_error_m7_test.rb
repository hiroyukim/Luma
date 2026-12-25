# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #55: IoKind・IoError・Error の拡張と Std::IO.to_error。
# 根拠: ADR 0056 決定1(型)・決定2(Error との関係)・決定7(変換の使い方)、ADR 0006、ADR 0019(try)、ADR 0060。
class IoErrorM7Test < Minitest::Test
  include StdlibPrograms

  IO_KINDS = %w[NotFound PermissionDenied InvalidInput InvalidData UnexpectedEof WriteZero Closed Other].freeze

  def both(text, files = {})
    ref, vm = run_both_with_host(text, files)
    assert_equal ref.result.value.to_s, vm.result.value.to_s, "reference and VM must agree"
    [ref.result.value, vm.result.value]
  end

  # 決定1: IoKind の8変種(値を持たない)。各変種を作り、変種名を Int に写す case/in(else 付き)で確認する。
  def test_io_kind_has_exactly_the_eight_valueless_variants
    IO_KINDS.each_with_index do |name, index|
      text = <<~LUMA
        require "std/error"

        def code(k: IoKind): Int
          case k
          in NotFound
            0
          in PermissionDenied
            1
          in InvalidInput
            2
          in InvalidData
            3
          in UnexpectedEof
            4
          in WriteZero
            5
          in Closed
            6
          else
            7
          end
        end

        def main: Int
          code(#{name})
        end
      LUMA
      ref, vm = both(text)
      assert_equal index, ref
      assert_equal index, vm
    end
  end

  # 決定1: 利用者の case/in は網羅的でなければならない(else が無いと、変種の追加で壊れる)。
  def test_case_over_io_kind_without_else_is_rejected_as_non_exhaustive
    text = "require \"std/error\"\n\ndef main: Int\n  case Closed\n  in NotFound\n    0\n  " \
           "in Closed\n    1\n  end\nend\n"
    assert_equal "LUMA-T016", stdlib_error(text).code
  end

  # 決定1: IoError { kind, message }(構造体)。
  def test_io_error_is_a_struct_with_kind_and_message
    text = <<~LUMA
      require "std/error"

      def main: Result[Unit, Error]
        e = IoError.new(kind: InvalidData, message: "bad")
        case e.kind
        in InvalidData
          Err(Error.new(kind: Invalid, message: e.message))
        else
          Ok(())
        end
      end
    LUMA
    ref, vm = both(text)
    [ref, vm].each do |result|
      assert_equal "Err", result.variant
      assert_equal "bad", result.fields.first.fields.last
    end
  end

  # 決定2・ADR 0006: Error { kind: ErrorKind, message }。
  def test_error_has_kind_and_message
    text = "require \"std/error\"\n\ndef main: Result[Unit, Error]\n  " \
           "Err(Error.new(kind: Invalid, message: \"m\"))\nend\n"
    ref, vm = both(text)
    [ref, vm].each do |result|
      value = result.fields.first
      assert_equal "Error", value.type_name
      assert_equal %w[ErrorKind m], [value.fields.first.type_name, value.fields.last]
      assert_equal "Invalid", value.fields.first.variant
    end
  end

  # 決定2: to_error は kind を Io(kind) に包み、message をそのまま渡す。全8種で検査する。
  def test_to_error_wraps_every_io_kind_and_keeps_the_message
    IO_KINDS.each do |name|
      text = "require \"std/io\"\n\ndef main: Result[Unit, Error]\n  " \
             "Err(Std::IO.to_error(IoError.new(kind: #{name}, message: \"msg #{name}\")))\nend\n"
      ref, vm = both(text)
      [ref, vm].each do |result|
        value = result.fields.first
        assert_equal "Error", value.type_name
        assert_equal "msg #{name}", value.fields.last
        kind = value.fields.first
        assert_equal %w[ErrorKind Io], [kind.type_name, kind.variant]
        assert_equal name, kind.fields.first.variant
      end
    end
  end

  # 決定7: main: Result[Unit, Error] では to_error で変換して Err にする。CLIは message を表示し終了コード1。
  def test_main_returns_converted_error
    text = <<~LUMA
      require "std/io"

      def main: Result[Unit, Error]
        Err(Std::IO.to_error(IoError.new(kind: Closed, message: "already closed")))
      end
    LUMA
    ref, vm = both(text)
    [ref, vm].each do |value|
      assert_equal "Err", value.variant
      assert_equal "already closed", value.fields.first.fields.last
    end
  end

  # 決定2・ADR 0019: 暗黙の変換は無い。IoError を返す関数の try を Result[Unit, Error] の中で使うと型エラー。
  def test_try_does_not_convert_io_error_implicitly
    text = <<~LUMA
      require "std/io"

      def fail: Result[Int, IoError]
        Err(IoError.new(kind: Other, message: "x"))
      end

      def main: Result[Unit, Error]
        n = try(fail())
        Ok(())
      end
    LUMA
    assert_equal "LUMA-T021", stdlib_error(text).code
  end

  # 決定7: 戻り型の Err が IoError の関数なら try をそのまま使える。
  def test_try_passes_io_error_through_when_return_type_is_io_error
    text = <<~LUMA
      require "std/io"

      def fail: Result[Int, IoError]
        Err(IoError.new(kind: Other, message: "x"))
      end

      def outer: Result[Int, IoError]
        n = try(fail())
        Ok(n)
      end

      def main: Int
        case outer()
        in Ok(n)
          n
        in Err(e)
          -1
        end
      end
    LUMA
    ref, vm = both(text)
    assert_equal [-1, -1], [ref, vm]
  end

  # 既存動作: read_text の失敗は Err(Error)。kind は Io(Other)(Hostの失敗コード対応は範囲外、ADR 0060)。
  def test_read_text_failure_has_io_other_kind
    text = "require \"std/fs\"\n\ndef main: Result[Unit, Error]\n  " \
           "text = try(Std::FS.read_text(\"/proj/none.txt\"))\n  Ok(())\nend\n"
    ref, vm = both(text)
    [ref, vm].each do |value|
      assert_equal "Err", value.variant
      error = value.fields.first
      assert_equal "cannot read /proj/none.txt: No such file or directory", error.fields.last
      assert_equal %w[Io Other], [error.fields.first.variant, error.fields.first.fields.first.variant]
    end
  end
end

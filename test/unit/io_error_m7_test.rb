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

  KIND_CODE_PROGRAM = <<~LUMA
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

  LUMA

  # 決定1: IoKind の8変種(値を持たない)。各変種を作り、変種名を Int に写す case/in(else 付き)で確認する。
  def test_io_kind_has_exactly_the_eight_valueless_variants
    IO_KINDS.each_with_index do |name, index|
      assert_equal [index, index], both("#{KIND_CODE_PROGRAM}def main: Int\n  code(#{name})\nend\n")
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
end

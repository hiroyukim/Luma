# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "generic_fn_programs"

# Issue #21・#16: 組込みOption/Resultとの整合、多相再帰と単相化の上限(T022)。
# 根拠: compiler_blueprint 235行、ADR 0006 第3節(上限256・深さ8)、ADR 0016・0019、ADR 0022。
class GenericFnLimitsM7Test < Minitest::Test
  include GenericFnPrograms

  def main_type(text) = check(text).children.find { |c| c.node.name == "main" }.type

  def instance_names(text) = check(text).children.map { |c| c.node.name }

  # --- 組込みOption/Resultとの整合 ---

  def test_none_takes_its_type_from_the_generic_return_type
    assert_equal :Int, main_type("#{FNS}#{main_of('unwrap_or[Int](none_of[Int](), 1)')}")
  end

  def test_t026_none_without_a_typed_position_still_applies
    assert_equal "LUMA-T026", error_of("#{FNS}#{main_of("x = none_of[Int]()\ny = None\n0")}").code
  end

  def test_t021_try_in_a_generic_function_requires_the_same_error_type
    text = <<~LUMA
      def bad[T, E, F](r: Result[T, E]): Result[T, F]
        v = try(r)
        Ok(v)
      end
      #{main_of('0')}
      def use: Int
        case bad[Int, String, Bool](Ok(1))
        in Ok(v)
          v
        in Err(e)
          0
        end
      end
    LUMA
    assert_equal "LUMA-T021", error_of(text).code
  end

  # --- 多相再帰と上限(T022) ---

  def test_plain_recursion_with_the_same_type_parameters_is_allowed
    text = <<~LUMA
      def count[T](x: T, n: Int): Int
        if n == 0
          0
        else
          1 + count[T](x, n - 1)
        end
      end
      #{main_of('count[Bool](true, 3)')}
    LUMA
    assert_equal ["main", "count[Bool]"], instance_names(text)
  end

  def test_t022_polymorphic_recursion_is_rejected
    text = "def grow[T](x: T): Int\n  grow[Array[T]]([x])\nend\n#{main_of('grow[Int](1)')}"
    diag = error_of(text)
    assert_equal "LUMA-T022", diag.code
    assert_equal "grow[Array[T]]([x])", span_text(text, diag)
  end

  def test_t022_mutual_recursion_that_grows_hits_the_depth_limit
    text = <<~LUMA
      def ping[T](x: T): Int
        pong[Array[T]]([x])
      end
      def pong[T](x: T): Int
        ping[Array[T]]([x])
      end
      #{main_of('ping[Int](1)')}
    LUMA
    diag = error_of(text)
    assert_equal "LUMA-T022", diag.code
    assert_match(/depth/, diag.message)
  end

  def test_instance_limit_is_256_specializations
    structs = (0..256).map { |i| "struct S#{i}\n  v: Int\nend\n" }.join
    calls = ->(count) { (0...count).map { |i| "id[S#{i}](S#{i}.new(v: #{i}))" }.join("\n") }
    check("#{structs}#{ID}#{main_of("#{calls.call(256)}\n0")}")
    text = "#{structs}#{ID}#{main_of("#{calls.call(257)}\n0")}"
    diag = error_of(text)
    assert_equal "LUMA-T022", diag.code
    assert_equal "id[S256](S256.new(v: 256))", span_text(text, diag)
    assert_match(/256/, diag.message)
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "stdlib_programs"

# Issue #25: 名前空間つきモジュールの解決と、短縮形 `puts` が `Std::IO.puts` へ解決されること。
# 根拠: compiler_blueprint 3.6節(`Std::IO.puts(value)`、短縮形 `puts(value)` は同じAPIに解決)、ADR 0023・0025。
class StdlibResolveM7Test < Minitest::Test
  include StdlibPrograms

  LIB = "module Std::Demo\n  def one: Int\n    1\n  end\nend\n"

  def resolve(text) = Luma::Resolver.new.resolve(parse(text))

  def test_dotted_and_double_colon_calls_resolve_to_the_same_function
    ["Std::Demo.one()", "Std::Demo::one()"].each do |call|
      ref, vm = both("#{LIB}#{main_of(call)}")
      assert_equal [1, 1], [ref.value, vm.value]
    end
  end

  def test_short_puts_resolves_to_std_io_puts
    text = "#{IO_PUTS}def main: Int\n  puts(\"a\")\n  0\nend\n"
    function = resolve(text).items.grep(Luma::AST::Def).find { |d| d.name == "main" }
    assert_equal "Std::IO::puts", function.body.statements.first.name
  end

  def test_top_level_function_named_puts_is_not_captured
    text = "#{IO_PUTS}def puts(x: String): Int\n  7\nend\n#{main_of('puts("a")')}"
    ref, vm = both(text)
    assert_equal [7, 7], [ref.value, vm.value]
  end

  def test_unknown_function_in_namespaced_module_is_t047_at_the_qualified_name
    text = "#{LIB}#{main_of('Std::Demo.nope()')}"
    diagnostic = Luma::Resolver.new.resolve(parse(text)) && nil
    flunk "expected T047 #{diagnostic}"
  rescue Luma::CompileError => e
    assert_equal "LUMA-T047", e.diagnostic.code
    assert_equal "Std::Demo.nope", span_text(text, e.diagnostic)
  end

  def test_unknown_namespaced_module_is_t046_at_the_module_name
    text = main_of("Std::Missing.f()")
    Luma::Resolver.new.resolve(parse(text))
    flunk "expected T046"
  rescue Luma::CompileError => e
    assert_equal "LUMA-T046", e.diagnostic.code
    assert_equal "Std::Missing", span_text(text, e.diagnostic)
  end

  IO_PUTS = "module Std::IO\n  def puts(value: String): Unit\n    ()\n  end\nend\n"
end

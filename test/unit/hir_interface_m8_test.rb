# frozen_string_literal: true

require "m8_helpers"
require "m8_interface_programs"
require "interface_io_programs"

# Issue #42 受け入れ条件1・2・4(確定範囲のinterface/implのHIR・MIR化、静的解決、範囲外のH001)。根拠: ADR 0026 第2節(静的解決・
# `Type@Iface.method`・暗黙のself)・第3節(孤児規則)、ADR 0035(構造体)、ADR 0039(列挙型)、ADR 0050。
class HIRInterfaceM8Test < Minitest::Test
  include M8Helpers

  P = InterfacePrograms
  M = M8InterfacePrograms

  def names(program) = program.functions.map(&:name)

  # ADR 0026 第2節: implのメソッドは `Type@Iface.method` というトップレベルの関数(先頭に self)になる。
  def test_impl_methods_are_functions_named_type_at_iface_dot_method
    program = hir(P::PROGRAM)
    assert_equal ["Circle@Shape.area", "Circle@Shape.scale", "Rect@Shape.area", "Rect@Shape.scale", "main"],
                 names(program).sort
  end

  def test_implicit_self_is_the_first_parameter_with_the_target_type
    program = hir(P::PROGRAM)
    function = program.functions.find { |f| f.name == "Rect@Shape.scale" }
    assert_equal 2, function.params.length
    assert_equal %w[self k], function.locals.first(2).map(&:name)
    assert_equal :Rect, program.types.name_of(function.locals.first.type)
  end

  # 受け入れ条件2: 静的に解決できる呼出しは通常のCall(引数は receiver, args...)になる。
  def test_method_call_is_an_ordinary_call_with_the_receiver_first
    program = hir("#{M::SHAPES}#{M.main("Rect.new(w: 1, h: 2).scale(5)\n")}")
    by_name = program.functions.to_h { |f| [f.name, f.symbol] }
    call = find_node(program.functions.find { |f| f.name == "main" }.body, Luma::HIR::Call)
    assert_equal by_name.fetch("Rect@Shape.scale"), call.callee
    assert_equal 2, call.arguments.length
    assert_kind_of Luma::HIR::StructNew, call.arguments.first
  end

  def test_the_call_keeps_the_span_of_the_method_call
    text = "#{M::SHAPES}#{M.main("Rect.new(w: 1, h: 2).area()\n")}"
    call = find_node(hir(text).functions.find { |f| f.name == "main" }.body, Luma::HIR::Call)
    start = text.index("Rect.new(w: 1")
    assert_equal [start, start + "Rect.new(w: 1, h: 2).area()".bytesize], bytes_of(call.span)
  end

  def test_enum_impl_is_lowered_and_self_has_the_enum_type
    program = hir("#{M::COLOR}#{M.main("Red.code()\n")}")
    function = program.functions.find { |f| f.name == "Color@Code.code" }
    assert_equal :Color, program.types.name_of(function.locals.first.type)
  end

  def test_two_interfaces_for_one_type_give_two_functions
    program = hir("#{M::COUNTER}#{M.main("0\n")}")
    assert_includes names(program), "Counter@Step.advance"
    assert_includes names(program), "Counter@Show.width"
  end

  def test_an_interface_and_impl_that_are_never_called_still_lower
    program = hir("#{M::SHAPES}#{M.main("1\n")}")
    assert_includes names(program), "Rect@Shape.area"
  end

  def test_the_mir_has_no_interface_construct_only_functions
    program = mir(P::PROGRAM)
    assert_includes program.functions.map(&:name), "Rect@Shape.area"
  end

  # 受け入れ条件4: 範囲外は引き続き LUMA-H001。Bytesを使うメソッド(Reader/Writer契約)は、型表に載らないのでH001。
  def test_a_method_over_bytes_is_h001
    text = "interface W\n  def write(b: Bytes): Int\nend\nstruct S\n  v: Int\nend\n" \
           "impl W for S\n  def write(b: Bytes): Int\n    1\n  end\nend\ndef main: Int\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
  end

  def test_the_reader_writer_contract_is_h001_because_it_uses_bytes
    diagnostic = diagnostic_of { hir("#{InterfaceIoPrograms::IO_CONTRACT}def main: Int\n  1\nend\n") }
    assert_equal "LUMA-H001", diagnostic.code
  end

  def test_an_impl_for_a_struct_with_a_bytes_field_is_h001_at_the_struct
    text = "interface I\n  def a: Int\nend\nstruct B\n  data: Bytes\nend\n" \
           "impl I for B\n  def a: Int\n    1\n  end\nend\ndef main: Int\n  1\nend\n"
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    assert_equal text.index("data: Bytes"), diagnostic.primary_span.start_byte
  end

  # Issue #40(ADR 0052)で、doブロックは対象になった(implのメソッドの中でも下げられる)。
  def test_a_method_with_a_block_is_now_lowered
    text = "interface I\n  def a: Int\nend\nstruct S\n  xs: Array[Int]\nend\n" \
           "impl I for S\n  def a: Int\n    s = 0\n    self.xs.each do |v|\n      s = s + v\n    end\n    s\n  end\n" \
           "end\ndef main: Int\n  1\nend\n"
    assert find_node(hir(text).functions.find { |f| f.name.end_with?("a") }.body, Luma::HIR::Each)
  end

  # 前段(型検査)の診断はH001にすり替わらない: 未実装メソッド(T064)・曖昧な呼出し(T066)。
  def test_front_end_diagnostics_are_not_replaced_by_h001
    impl = "struct Q\n  v: Int\nend\nimpl Shape for Q\n  def area: Int\n    1\n  end\nend\n"
    text = "#{P::SHAPE}#{impl}#{P.main_text("0\n")}"
    assert_equal "LUMA-T064", diagnostic_of { hir(text) }.code
  end
end

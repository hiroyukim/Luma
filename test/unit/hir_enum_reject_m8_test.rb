# frozen_string_literal: true

require "m8_helpers"
require "m8_enum_programs"

# Issue #34 受け入れ条件6(範囲外は黙って成功させず LUMA-H001 で拒否する: 範囲外のpayload・利用者のジェネリック列挙型・impl)。
# `try` はIssue #38(ADR 0041)でMIR化したので、ここからは除いた(mir_try_lowering_m8_test.rb が検査する)。
# 根拠: Issue #34 範囲外の節、ADR 0027(H001)、ADR 0039 第1節。
class HIREnumRejectM8Test < Minitest::Test
  include M8Helpers

  SHAPE = M8EnumPrograms::SHAPE

  def reject(text)
    diagnostic = diagnostic_of { hir(text) }
    assert_equal "LUMA-H001", diagnostic.code
    diagnostic
  end

  # `defer` は Issue #39(ADR 0048)でMIR化したので、H001の拒否対象から外した(mir_defer_lowering_m8_test.rb が検査する)。
  def test_defer_is_accepted_since_the_defer_issue
    text = "def work(log: Array[Int]): Int\n  defer do\n    log.push(1)\n  end\n  10\nend\n" \
           "def main: Int\n  log: Array[Int] = []\n  work(log)\nend\n"
    assert_equal(1, hir(text).functions.first.body.statements.count { |node| node.is_a?(Luma::HIR::Defer) })
  end

  def test_enum_with_a_bytes_payload_is_rejected_at_the_payload_type
    text = "enum B\n  Raw(Bytes)\n  No\nend\ndef main: Int\n  1\nend\n"
    assert_equal text.index("Bytes"), reject(text).primary_span.start_byte
  end

  def test_enum_containing_an_unsupported_struct_is_rejected
    reject("struct S\n  data: Bytes\nend\nenum E\n  A(S)\nend\ndef main: Int\n  1\nend\n")
  end

  def test_option_of_bytes_is_rejected_where_it_is_used
    reject("def f(o: Option[Bytes]): Int\n  1\nend\ndef main: Int\n  1\nend\n")
  end

  # Issue #41(ADR 0044): 利用者宣言のジェネリックな列挙型は、単相化後の `Box[Int]` が型表に載る(宣言の位置ではH001にしない)。
  def test_user_declared_generic_enum_is_accepted_after_monomorphization
    text = "enum Box[T]\n  Full(T)\n  Void\nend\ndef main: Int\n  b: Box[Int] = Full(1)\n  1\nend\n"
    assert_includes hir(text).types.enum_ids.map { |id| hir(text).types.name_of(id) }, :"Box[Int]"
  end

  def test_directly_self_referential_struct_is_still_rejected
    reject("struct N\n  next: N\nend\ndef main: Int\n  1\nend\n")
  end

  # #42(ADR 0050)で、列挙型へのimplは通る(範囲の線引きを移した)。
  def test_impl_for_an_enum_is_now_lowered
    impl = "interface Named\n  def tag: Int\nend\nimpl Named for Shape\n  def tag: Int\n    1\n  end\nend\n"
    names = hir("#{SHAPE}#{impl}def main: Int\n  1\nend\n").functions.map(&:name)
    assert_includes names, "Shape@Named.tag"
  end
end

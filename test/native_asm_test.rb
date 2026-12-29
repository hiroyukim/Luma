# frozen_string_literal: true

require "test_helper"
require_relative "native_helpers"

# `luma native-asm`(観察手段、ADR 0121 N1-0 の受け入れ条件)と ADR 0122 の記録。
class NativeAsmTest < Minitest::Test
  MAIN_42 = NativeHelpers::MAIN_42
  FIB = NativeHelpers::FIB

  def in_tmp(&) = Dir.mktmpdir("luma-native", &)

  # 条件8: native-asm は MIR 命令 → x86-64 命令 → バイト列を表示する。外部の逆アセンブラに依存しない。
  def test_native_asm_shows_mir_instruction_bytes
    in_tmp do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, MAIN_42)
      out, err, status = NativeHelpers.luma_cli(["native-asm", src])
      assert_equal [0, ""], [status, err]
      assert_includes out, "; v0 = const 6 : Int"
      assert_match(/^\s+[0-9a-f]{4}  b8 0c 00 00 00\s+mov eax, 12$/, out)
      assert_includes out, "imul rax, rcx"
      assert_includes out, "main#s0:"
      again, = NativeHelpers.luma_cli(["native-asm", src])
      assert_equal out, again
    end
  end

  # ELF 全体のバイト列と、native-asm のバイト列が同じこと(表示が実物から作られる)。
  def test_asm_bytes_are_the_elf_code
    in_tmp do |dir|
      elf, _o, _e, _s, src = NativeHelpers.build(dir, FIB)
      listing, = NativeHelpers.luma_cli(["native-asm", src])
      code = File.binread(elf).byteslice(120..)
      insn_lines = listing.lines.take_while { |l| !l.include?("; db ") }
      hex = insn_lines.filter_map { |l| l[/^\s+\h{4}  ((?:\h\h )*\h\h)(?:  |$)/, 1] }.join(" ").delete(" ")
      assert_operator hex.length, :>, 100
      assert code.unpack1("H*").start_with?(hex), "asm の16進が ELF のコードの先頭と一致しない"
    end
  end

  # ADR 0122(未決9・10 の暫定判断)。
  def test_adr_0122_records_provisional_decisions
    path = File.join(LumaTestHelper::ROOT, "docs/adr/0122-native-n1-0-runtime-choices.md")
    assert_path_exists path
    text = File.read(path)
    assert_match(/状態: \*\*(暫定|承認済み)/, text.lines.first(5).join)
    %w[システムコール ヒープ アラインメント PT_LOAD 環境非対応].each { |w| assert_includes text, w }
  end
end

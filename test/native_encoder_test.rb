# frozen_string_literal: true

require "test_helper"

# 自前の x86-64 命令エンコーダ(ADR 0121 N1-0、ADR 0122)。命令ごとの機械語を、既知のバイト列と照らす。
# 期待値は Intel SDM の符号化規則から手で組み立てたもの(開発者が手元で objdump と照合した。テストの前提にはしない)。
# 外部のアセンブラ・逆アセンブラには依存しない。
class NativeEncoderTest < Minitest::Test
  def asm = Luma::Native::Assembler.new

  def hex(bytes) = bytes.unpack1("H*").scan(/../).join(" ")

  def encode(&)
    a = asm
    a.instance_eval(&)
    hex(a.assemble.bytes)
  end

  # 命令を1つ置いてから、その直後にラベルを置く(相対オフセットが 0 になる)。
  def encode_then_label(name, &body)
    encode do
      instance_eval(&body)
      label(name)
    end
  end

  def test_mov_forms
    assert_equal("48 89 c8", encode { mov_rr(:rax, :rcx) })
    assert_equal("49 89 c0", encode { mov_rr(:r8, :rax) })
    assert_equal("b8 3c 00 00 00", encode { mov_ri(:rax, 60) })
    assert_equal("bf 2a 00 00 00", encode { mov_ri(:rdi, 42) })
    assert_equal("41 bf 01 00 00 00", encode { mov_ri(:r15, 1) })
    assert_equal("48 c7 c0 fe ff ff ff", encode { mov_ri(:rax, -2) })
    assert_equal("48 b8 00 00 00 00 00 01 00 00", encode { mov_ri(:rax, 2**40) })
  end

  def test_memory_operands
    assert_equal("48 8b 45 f8", encode { mov_rm(:rax, :rbp, -8) })
    assert_equal("48 89 45 f8", encode { mov_mr(:rbp, -8, :rax) })
    assert_equal("48 8b 44 24 08", encode { mov_rm(:rax, :rsp, 8) }) # rsp は SIB が要る
    assert_equal("48 8b 85 00 ff ff ff", encode { mov_rm(:rax, :rbp, -256) }) # disp32
    assert_equal("48 8d 74 24 20", encode { lea(:rsi, :rsp, 32) })
    assert_equal("c6 06 0a", encode { mov_m8_imm8(:rsi, 0, 10) })
    assert_equal("40 88 16", encode { mov_m8_r8(:rsi, 0, :rdx) })
  end

  def test_arithmetic
    assert_equal("48 01 c8", encode { alu_rr(:add, :rax, :rcx) })
    assert_equal("48 29 c8", encode { alu_rr(:sub, :rax, :rcx) })
    assert_equal("48 39 c8", encode { alu_rr(:cmp, :rax, :rcx) })
  end

  def test_immediate_alu
    assert_equal("48 83 ec 10", encode { alu_ri(:sub, :rsp, 16) })
    assert_equal("49 81 ff e8 03 00 00", encode { alu_ri(:cmp, :r15, 1000) })
  end

  def test_multiply_and_test
    assert_equal("48 0f af c1", encode { imul_rr(:rax, :rcx) })
    assert_equal("48 99", encode { cqo })
    assert_equal("48 f7 f9", encode { idiv_r(:rcx) })
    assert_equal("48 f7 f1", encode { div_r(:rcx) })
    assert_equal("48 f7 d8", encode { neg_r(:rax) })
    assert_equal("48 85 c0", encode { test_rr(:rax, :rax) })
    assert_equal("48 c1 f8 01", encode { sar_ri(:rax, 1) })
  end

  def test_flags_and_misc
    assert_equal("0f 9c c0", encode { setcc(:l, :al) })
    assert_equal("0f 94 c0", encode { setcc(:e, :al) })
    assert_equal("0f b6 c0", encode { movzx_eax_al })
    assert_equal("55", encode { push(:rbp) })
    assert_equal("5d", encode { pop(:rbp) })
    assert_equal("41 57", encode { push(:r15) })
    assert_equal("c3", encode { ret })
    assert_equal("0f 05", encode { syscall })
  end

  def test_labels_resolve_to_relative_offsets
    # jmp rel32 は、次の命令の先頭からの相対。前方・後方の両方。
    forward = encode do
      jmp(:next)
      label(:next)
    end
    backward = encode do
      label(:top)
      jmp(:top)
    end
    skip = encode do
      jcc(:o, :skip)
      ret
      label(:skip)
      ret
    end
    assert_equal "e9 00 00 00 00", forward
    assert_equal "e9 fb ff ff ff", backward
    assert_equal "0f 80 01 00 00 00 c3 c3", skip
    assert_equal "e8 00 00 00 00", encode_then_label(:f) { call(:f) }
    assert_equal "48 8d 35 00 00 00 00", encode_then_label(:d) { lea_rip(:rsi, :d) }
  end

  def test_undefined_and_duplicate_labels_are_rejected
    assert_raises(ArgumentError) { encode { jmp(:nowhere) } }
    assert_raises(ArgumentError) do
      encode do
        label(:dup)
        label(:dup)
      end
    end
  end

  def test_listing_keeps_text_offset_and_bytes
    a = asm
    a.comment("v0 = const 6")
    a.mov_ri(:rax, 12)
    a.ret
    entries = a.assemble.entries
    insns = entries.select { |e| e.kind == :insn }
    assert_equal ["mov eax, 12", "ret"], insns.map(&:text)
    assert_equal [0, 5], insns.map(&:offset)
    assert_equal "v0 = const 6", entries.first.text
  end
end

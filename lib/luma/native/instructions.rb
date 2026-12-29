# frozen_string_literal: true

module Luma
  module Native
    # x86-64 の命令の符号化(Assembler が取り込む)。必要な命令だけを、Intel SDM の符号化規則どおりに機械語へ変える。
    # `insn(text, *parts, label:)` は Assembler 側(1行の記録とラベルの解決)。
    module Instructions
      REGISTERS = %i[rax rcx rdx rbx rsp rbp rsi rdi r8 r9 r10 r11 r12 r13 r14 r15].freeze
      # setcc / jcc の条件コード(下位4ビット)。
      CONDITIONS = { o: 0x0, b: 0x2, ae: 0x3, e: 0x4, ne: 0x5, be: 0x6, a: 0x7, l: 0xC, ge: 0xD, le: 0xE,
                     g: 0xF }.freeze
      # 2オペランド ALU 命令の、`op r/m64, r64` 形のオペコードと、即値形の /拡張。
      ALU = { add: [0x01, 0], or: [0x09, 1], and: [0x21, 4], sub: [0x29, 5], xor: [0x31, 6], cmp: [0x39, 7] }.freeze

      # mov ---------------------------------------------------------------------------------------------------------

      def mov_rr(dst, src) = insn("mov #{dst}, #{src}", rex(1, idx(src), idx(dst)), 0x89, modrm(3, src, dst))

      # 即値の大きさで形を選ぶ: 0..2^32-1 は mov r32, imm32(上位32ビットは 0 になる)、符号付き32ビットは
      # mov r/m64, simm32、それ以外は movabs(imm64)。
      def mov_ri(dst, imm)
        return mov_r32_imm(dst, imm) if imm.between?(0, 0xFFFF_FFFF)

        wide = if imm.between?(-2**31,
                               (2**31) - 1)
                 [0xC7, modrm(3, 0, dst),
                  [imm].pack("l<")]
               else
                 [0xB8 + (idx(dst) & 7), [imm].pack("q<")]
               end
        insn("mov #{dst}, #{imm}", rex(1, 0, idx(dst)), *wide)
      end

      def mov_r32_imm(dst, imm)
        insn("mov #{reg32(dst)}, #{imm}", rex(0, 0, idx(dst)), 0xB8 + (idx(dst) & 7), [imm].pack("L<"))
      end

      def mov_rm(dst, base, disp)
        insn("mov #{dst}, #{mem(base, disp)}", rex(1, idx(dst), idx(base)), 0x8B, memref(dst, base, disp))
      end

      def mov_mr(base, disp, src)
        insn("mov #{mem(base, disp)}, #{src}", rex(1, idx(src), idx(base)), 0x89, memref(src, base, disp))
      end

      def lea(dst, base, disp)
        insn("lea #{dst}, #{mem(base, disp)}", rex(1, idx(dst), idx(base)), 0x8D, memref(dst, base, disp))
      end

      def mov_m8_imm8(base, disp, imm)
        insn("mov byte #{mem(base, disp)}, #{imm}", rex(0, 0, idx(base)), 0xC6, memref(0, base, disp), [imm].pack("C"))
      end

      # 下位8ビットのレジスタ(dl など)を書く。REX を常に付け、spl/bpl/sil/dil と ah 系の取り違えを避ける。
      def mov_m8_r8(base, disp, src)
        insn("mov byte #{mem(base, disp)}, #{reg8(src)}", [0x40 | (idx(src) >> 3 << 2) | (idx(base) >> 3)], 0x88,
             memref(src, base, disp))
      end

      # RIP 相対の lea(定数領域の文字列のアドレスを得る)。
      def lea_rip(dst, target)
        insn("lea #{dst}, [rip+#{target}]", rex(1, idx(dst), 0), 0x8D, ((idx(dst) & 7) << 3) | 5, "\0\0\0\0".b,
             label: target)
      end

      # 算術・比較 -----------------------------------------------------------------------------------------------------

      def alu_rr(operator, dst, src)
        insn("#{operator} #{dst}, #{src}", rex(1, idx(src), idx(dst)), ALU.fetch(operator)[0], modrm(3, src, dst))
      end

      def alu_ri(operator, dst, imm)
        ext = ALU.fetch(operator)[1]
        if imm.between?(-128, 127)
          insn("#{operator} #{dst}, #{imm}", rex(1, 0, idx(dst)), 0x83, modrm(3, ext, dst), [imm].pack("c"))
        else
          insn("#{operator} #{dst}, #{imm}", rex(1, 0, idx(dst)), 0x81, modrm(3, ext, dst), [imm].pack("l<"))
        end
      end

      def test_rr(dst, src) = insn("test #{dst}, #{src}", rex(1, idx(src), idx(dst)), 0x85, modrm(3, src, dst))

      def imul_rr(dst, src) = insn("imul #{dst}, #{src}", rex(1, idx(dst), idx(src)), 0x0F, 0xAF, modrm(3, dst, src))

      def cqo = insn("cqo", 0x48, 0x99)

      def idiv_r(reg) = insn("idiv #{reg}", rex(1, 0, idx(reg)), 0xF7, modrm(3, 7, reg))

      def div_r(reg) = insn("div #{reg}", rex(1, 0, idx(reg)), 0xF7, modrm(3, 6, reg))

      def neg_r(reg) = insn("neg #{reg}", rex(1, 0, idx(reg)), 0xF7, modrm(3, 3, reg))

      def sar_ri(reg, count)
        insn("sar #{reg}, #{count}", rex(1, 0, idx(reg)), 0xC1, modrm(3, 7, reg), [count].pack("C"))
      end

      # al にだけ使う(setcc al ; movzx eax, al で 0/1 の Bool を作る)。
      def setcc(cond, _reg = :al) = insn("set#{cond} al", 0x0F, 0x90 + CONDITIONS.fetch(cond), 0xC0)

      def movzx_eax_al = insn("movzx eax, al", 0x0F, 0xB6, 0xC0)

      # 制御 ----------------------------------------------------------------------------------------------------------

      def push(reg) = insn("push #{reg}", rex(0, 0, idx(reg)), 0x50 + (idx(reg) & 7))

      def pop(reg) = insn("pop #{reg}", rex(0, 0, idx(reg)), 0x58 + (idx(reg) & 7))

      def ret = insn("ret", 0xC3)

      def syscall = insn("syscall", 0x0F, 0x05)

      def jmp(target) = insn("jmp #{target}", 0xE9, "\0\0\0\0".b, label: target)

      def call(target) = insn("call #{target}", 0xE8, "\0\0\0\0".b, label: target)

      def jcc(cond, target)
        insn("j#{cond} #{target}", 0x0F, 0x80 + CONDITIONS.fetch(cond), "\0\0\0\0".b, label: target)
      end

      private

      def idx(reg) = reg.is_a?(Integer) ? reg : REGISTERS.index(reg) || raise(ArgumentError, "unknown register: #{reg}")

      # REX プレフィックス。W=64ビット、R=modrm.reg の上位、B=modrm.rm(またはオペコード内レジスタ)の上位。無ければ空。
      def rex(wide, reg, base)
        value = 0x40 | (wide << 3) | ((reg >> 3) << 2) | (base >> 3)
        value == 0x40 ? [] : [value]
      end

      def modrm(mode, reg, base) = (mode << 6) | ((idx(reg) & 7) << 3) | (idx(base) & 7)

      # [base+disp] の modrm(と SIB・変位)。rsp/r12 は SIB(0x24)が要り、rbp/r13 は変位なし形が使えない。
      def memref(reg, base, disp)
        low = idx(base) & 7
        mode = if disp.zero? && low != 5 then 0
               elsif disp.between?(-128, 127) then 1
               else 2
               end
        bytes = [(mode << 6) | ((idx(reg) & 7) << 3) | low]
        bytes << 0x24 if low == 4
        bytes.concat([disp].pack(mode == 1 ? "c" : "l<").bytes) unless mode.zero?
        bytes
      end

      def mem(base, disp)
        return "[#{base}]" if disp.zero?

        "[#{base}#{disp.negative? ? '-' : '+'}#{disp.abs}]"
      end

      def reg32(reg) = idx(reg) < 8 ? "e#{reg.to_s[1..]}" : "#{reg}d"

      def reg8(reg)
        name = reg.to_s
        return "#{name[1]}l" if idx(reg) < 4

        idx(reg) < 8 ? "#{name[1, 2]}l" : "#{name}b"
      end
    end
  end
end

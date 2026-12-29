# frozen_string_literal: true

module Luma
  module Native
    # CodeGen が使う、起動コード・main の戻り値の出力・trap/あふれの停止処理(システムコールは write と exit_group だけ)。
    module CodeGenRuntime
      OVERFLOW_MESSAGE = "native: 未対応: Int overflow(63 ビットを超える値)\n"
      SYS_WRITE = 1
      SYS_EXIT_GROUP = 231

      private

      def emit_start
        @asm.label(:_start)
        @asm.comment("起動: r15 = 呼出しの深さ(main が 1)、main を呼び、戻り値を出力して exit_group(0)")
        @asm.mov_ri(:r15, 1)
        @asm.call(function_label(@functions.fetch(@program.main)))
        emit_print_int if type_name(@functions.fetch(@program.main).return_type) == :Int
        emit_exit(0)
      end

      # rax(タグ付き Int)を 10 進にして、改行を付けて stdout へ。バッファはスタック上(書込み可の領域を持たない)。
      def emit_print_int
        @asm.comment("main の戻り値(Int)を 10 進で stdout へ")
        @asm.sar_ri(:rax, 1)
        @asm.alu_ri(:sub, :rsp, 32)
        @asm.lea(:rsi, :rsp, 32)
        @asm.alu_ri(:sub, :rsi, 1)
        @asm.mov_m8_imm8(:rsi, 0, 10)
        @asm.mov_rr(:r8, :rax)
        @asm.test_rr(:rax, :rax)
        @asm.jcc(:ge, :"print.abs")
        @asm.neg_r(:rax)
        @asm.label(:"print.abs")
        emit_print_digits
        emit_print_sign
      end

      def emit_print_digits
        @asm.mov_ri(:rcx, 10)
        @asm.label(:"print.digit")
        @asm.alu_rr(:xor, :rdx, :rdx)
        @asm.div_r(:rcx)
        @asm.alu_ri(:add, :rdx, 48)
        @asm.alu_ri(:sub, :rsi, 1)
        @asm.mov_m8_r8(:rsi, 0, :rdx)
        @asm.test_rr(:rax, :rax)
        @asm.jcc(:ne, :"print.digit")
      end

      def emit_print_sign
        @asm.test_rr(:r8, :r8)
        @asm.jcc(:ge, :"print.write")
        @asm.alu_ri(:sub, :rsi, 1)
        @asm.mov_m8_imm8(:rsi, 0, 45)
        @asm.label(:"print.write")
        @asm.mov_rr(:rdx, :rsp)
        @asm.alu_ri(:add, :rdx, 32)
        @asm.alu_rr(:sub, :rdx, :rsi)
        @asm.mov_ri(:rdi, 1)
        @asm.mov_ri(:rax, SYS_WRITE)
        @asm.syscall
      end

      def trap_label(diagnostic)
        text = "#{@render.call(diagnostic)}\n"
        @traps[text] ||= :"trap.#{@traps.length}"
      end

      def string_label(text) = @strings[text] ||= :"str.#{@strings.length}"

      def emit_write(descriptor, text)
        @asm.mov_ri(:rdi, descriptor)
        @asm.lea_rip(:rsi, string_label(text))
        @asm.mov_ri(:rdx, text.bytesize)
        @asm.mov_ri(:rax, SYS_WRITE)
        @asm.syscall
      end

      def emit_exit(code)
        @asm.mov_ri(:rdi, code)
        @asm.mov_ri(:rax, SYS_EXIT_GROUP)
        @asm.syscall
      end

      def emit_stubs
        @asm.comment("あふれ: 未対応(終了コード2)")
        @asm.label(:overflow)
        emit_write(2, OVERFLOW_MESSAGE)
        emit_exit(2)
        @traps.each do |text, label|
          @asm.comment("trap: #{text.chomp}")
          @asm.label(label)
          emit_write(2, text)
          emit_exit(1)
        end
        @strings.dup.each { |text, label| @asm.data(label, text) }
      end
    end
  end
end

# frozen_string_literal: true

module Luma
  class VM
    # Hostの状態を使う組込み命令(資源の開閉、ADR 0020)。VMが使う。
    module HostOps
      private

      # 組込みの結果のうち、ヒープに置く値(String/Bytes/配列)を割り当てる。
      def allocate_result(result)
        return allocate_text(result) if result.is_a?(String)

        result.is_a?(Array) ? @heap.allocate_array(result) : result
      end

      # 出力・テキスト読込みの組込み命令(ADR 0025)。窓口は注入されたHost::Console / Host::TextFiles。
      def stream_op(opcode, value) = Builtins.apply_stream(opcode, value, @console, @text_files)

      # fd操作・引数・取り出し(ADR 0066)。オペランドは値スタックに残したまま結果を割り当て、最後に取り除く。
      # 文字列の配列は、各文字列を値スタックに置いて(ルート)から配列を割り当てる(割当て中に回収されない)。
      def fd_op(opcode)
        count = Builtins::FD_ARITY.fetch(opcode)
        args = @stack.last(count).map { |operand| operand.is_a?(ObjRef) ? @heap.string(operand) : operand }
        result = @fds.call(opcode, args)
        result = result.is_a?(Array) ? allocate_strings(result) : allocate_result(result)
        @stack.pop(count)
        push(result)
      end

      def allocate_strings(strings)
        base = @stack.length
        strings.each { |text| @stack.push(@heap.allocate_string(text)) }
        array = @heap.allocate_array(@stack.last(strings.length))
        @stack.pop(@stack.length - base)
        array
      end

      # 引数を取り出してHostへ渡し、結果を積む。開いていないハンドルのcloseはtrap(LUMA-R005)。
      def resource_op(opcode, span)
        operand = @stack.last
        if opcode == :RES_OPEN
          result = @resources.open(@heap.string(operand))
        else
          raise Trap.invalid_resource(span, operand) unless @resources.open?(operand)

          @resources.close(operand)
          result = UNIT
        end
        @stack.pop
        push(result)
      end
    end
  end
end

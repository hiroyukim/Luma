# frozen_string_literal: true

module Luma
  module MIR
    # SSA構築の名前変更(SSABuilderが使う。状態はSSABuilderが持つ)。
    module SSARename
      private

      # --- 名前変更(支配木の深さ優先。明示的なスタックで、Rubyの再帰に依存しない) ---
      def rename
        reset_rename_state
        work = [[@function.entry, nil]]
        until work.empty?
          id, pushed = work.pop
          if pushed
            pushed.each { |local| @stacks[local].pop }
            next
          end
          pushed = enter(@blocks.fetch(id))
          work << [id, pushed]
          @dom.children(id).reverse_each { |child| work << [child, nil] }
        end
      end

      def reset_rename_state
        @stacks = Hash.new { |hash, local| hash[local] = [] }
        @replacement = {}
        @body = {}
        @phi_sources = Hash.new { |hash, id| hash[id] = Hash.new { |h, local| h[local] = {} } }
      end

      def enter(block)
        pushed = []
        @phis[block.id].each do |local, value|
          @stacks[local] << value
          pushed << local
        end
        instructions = entry_params(block, pushed)
        block.instructions.each { |instruction| rewrite(instruction, instructions, pushed) }
        terminator = Operands.replace(block.terminator, @replacement)
        @body[block.id] = [instructions, terminator]
        fill_successor_phis(block)
        pushed
      end

      def entry_params(block, pushed)
        return [] unless block.id == @function.entry

        @function.params.reject { |param| @shared.include?(param) }.map do |param|
          value = fresh_value
          @stacks[param] << value
          pushed << param
          Param.new(dest: value, type: @types.fetch(param), local: param, span: @function.span)
        end
      end

      def rewrite(instruction, instructions, pushed)
        case instruction
        when LoadLocal, StoreLocal
          return instructions << Operands.replace(instruction, @replacement) if @shared.include?(instruction.local)

          rewrite_local(instruction, pushed)
        else instructions << Operands.replace(instruction, @replacement)
        end
      end

      def rewrite_local(instruction, pushed)
        case instruction
        when LoadLocal then @replacement[instruction.dest] = current(instruction.local, instruction)
        else
          @stacks[instruction.local] << @replacement.fetch(instruction.source, instruction.source)
          pushed << instruction.local
        end
      end

      def current(local, instruction)
        @stacks[local].last || undefined_local(local, instruction)
      end

      # 検証済みの入力では起きない(Luma::Verifierが全経路の定義を保証する)。内部の誤りとして報告する。
      def undefined_local(local, instruction)
        diagnostic = Diagnostic.new(code: "LUMA-M004", primary_span: instruction.span,
                                    message: "local #{local} is read before it is defined (in #{@function.name})")
        raise CompileError, diagnostic
      end

      def fill_successor_phis(block)
        block.terminator.successors.uniq.each do |target|
          @phis[target].each_key do |local|
            @phi_sources[target][local][block.id] = current(local, block.terminator)
          end
        end
      end
    end
  end
end

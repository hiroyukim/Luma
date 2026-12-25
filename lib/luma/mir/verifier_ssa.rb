# frozen_string_literal: true

module Luma
  module MIR
    class Verifier
      # SSA形式の検査(M009〜M012、M004)。Verifierが使う。一意定義(M005)は形式によらず共通。
      module SSAChecks
        FORBIDDEN = { ssa: [LoadLocal, StoreLocal].freeze, locals: [Phi, Param].freeze }.freeze

        private

        def check_form
          forbidden = FORBIDDEN.fetch(@function.form) do
            fail_at("LUMA-M009", "function #{@function.name} has unknown form #{@function.form.inspect}",
                    @function.span)
          end
          @function.blocks.each do |block|
            block.instructions.each do |instruction|
              next unless forbidden.any? { |klass| instruction.is_a?(klass) }
              next if shared_access?(instruction)

              fail_block(block, "LUMA-M009", "#{instruction.class.name.split('::').last} is not allowed in " \
                                             "#{@function.form} form", instruction)
            end
          end
        end

        # SSA形式でも、ブロックと共有するローカル(ADR 0052)の読み書きは、メモリの命令のまま残す。
        def shared_access?(instruction)
          @function.form == :ssa && instruction.respond_to?(:local) && @shared.include?(instruction.local) &&
            !instruction.is_a?(Param)
        end

        # phiはブロック先頭だけ(entryには置かない)。入力のキーは、そのブロックの前任ブロックとちょうど一致する。
        def check_phis
          preds = predecessor_ids
          @function.blocks.each do |block|
            seen_other = false
            block.instructions.each do |instruction|
              next seen_other = true unless instruction.is_a?(Phi)

              check_phi_position(block, instruction, seen_other)
              check_phi_sources(block, instruction, preds.fetch(block.id))
            end
          end
        end

        def check_phi_position(block, phi, seen_other)
          return unless seen_other || block.id == @function.entry

          fail_block(block, "LUMA-M011", "phi #{phi.dest} must be at the start of a non-entry block", phi)
        end

        def check_phi_sources(block, phi, preds)
          return if phi.sources.keys.sort_by(&:index) == preds.sort_by(&:index)

          fail_block(block, "LUMA-M010", "phi #{phi.dest} has inputs from #{phi.sources.keys.join(', ')}, " \
                                         "but #{block.id} has predecessors #{preds.join(', ')}", phi)
        end

        def predecessor_ids
          preds = @function.blocks.to_h { |block| [block.id, []] }
          @function.blocks.each do |block|
            block.terminator.successors.uniq.each { |target| preds.fetch(target) << block.id }
          end
          preds
        end

        # 使用は定義に支配される。同じブロックなら、定義が先。phiの入力は、前任ブロックの出口での使用とみなす。
        def check_dominance
          @dominance = Dominance.new(@function)
          @sites = definition_sites
          @function.blocks.each do |block|
            block.instructions.each_with_index do |instruction, index|
              check_instruction_uses(block, instruction, index)
            end
            block.terminator.used.each do |value|
              check_dominated(value, block.id, block.instructions.length, block, block.terminator)
            end
          end
        end

        def check_instruction_uses(block, instruction, index)
          if instruction.is_a?(Phi)
            instruction.sources.each do |pred, value|
              check_dominated(value, pred, @blocks.fetch(pred).instructions.length, block, instruction)
            end
          else
            instruction.used.each { |value| check_dominated(value, block.id, index, block, instruction) }
          end
        end

        def definition_sites
          sites = {}
          @function.blocks.each do |block|
            block.instructions.each_with_index do |instruction, index|
              sites[instruction.dest] = [block.id, index] if instruction.dest
            end
          end
          sites
        end

        def check_dominated(value, use_block, use_index, report_block, instruction)
          site = @sites[value]
          return fail_block(report_block, "LUMA-M004", "#{value} is used but never defined", instruction) unless site

          def_block, def_index = site
          ok = def_block == use_block ? def_index < use_index : @dominance.dominates?(def_block, use_block)
          return if ok

          fail_block(report_block, "LUMA-M012", "#{value} is used in #{use_block} but its definition in #{def_block} " \
                                                "does not dominate the use", instruction)
        end
      end
    end
  end
end

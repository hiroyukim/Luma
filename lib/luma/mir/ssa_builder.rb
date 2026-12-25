# frozen_string_literal: true

require_relative "ssa_liveness"
require_relative "ssa_rename"

module Luma
  module MIR
    # 可変ローカルのMIRをSSA形式へ変換する(設計書6節、ADR 0028 第3節)。手順:
    # 1. 支配木と支配辺境を求める。 2. 各ローカルの代入ブロックの反復支配辺境にphiを置く(そのローカルが合流点の入口で
    # 生きているときだけ。pruned SSA)。 3. 支配木を深さ優先にたどり、ローカルごとの「現在の値」のスタックで名前変更する。
    # LoadLocalは消えて現在の値に置き換わり(コピー伝播を兼ねる)、StoreLocalは消えてスタックに値を積む。
    # 仮引数は、entry先頭のParam命令で値にする。最後に値のIDを、ブロック順・命令順の0からの連番へ振り直す。
    # doブロックと共有するローカル(SharedLocals、ADR 0052)は、ブロックの本体が作った関数のフレームのローカルそのものを読み書きするので、
    # 値にできない。LoadLocal/StoreLocalのまま残し(phiも置かない)、仮引数ならParamも作らない(初期値はフレームに入っている)。
    class SSABuilder
      include SSALiveness
      include SSARename

      def build(program)
        Verifier.new.verify(program)
        @by_symbol = program.functions.to_h { |function| [function.symbol, function] }
        functions = program.functions.map { |function| build_function(function) }
        Program.new(types: program.types, functions: functions, main: program.main, span: program.span)
      end

      private

      def build_function(function)
        @function = function
        @shared = SharedLocals.of(function, @by_symbol)
        @blocks = function.blocks.to_h { |block| [block.id, block] }
        @dom = Dominance.new(function)
        @types = function.locals.to_h { |local| [local.symbol, local.type] }
        @next_value = first_free_value(function)
        place_phis
        rename
        kept = function.locals.select do |local|
          function.params.include?(local.symbol) || @shared.include?(local.symbol)
        end
        renumber(function.with(blocks: assemble, locals: kept, form: :ssa))
      end

      # 新しい値(phi・Param)のID。既存の最大+1から(最後に連番へ振り直すので、一意であればよい)。
      def first_free_value(function)
        function.blocks.flat_map(&:instructions).filter_map(&:dest).map(&:index).max.to_i + 1
      end

      def fresh_value = ValueId.new((@next_value += 1) - 1)

      # --- phiの挿入 ---
      def place_phis
        live_in = live_in_sets(@function, @blocks)
        @phis = Hash.new { |hash, id| hash[id] = {} } # ブロック → { ローカル → phiの値 }
        definitions.each do |local, blocks|
          work = blocks.to_a
          placed = Set.new
          until work.empty?
            @dom.frontier(work.pop).each do |join|
              next unless placed.add?(join)

              @phis[join][local] = fresh_value if live_in.fetch(join).include?(local)
              work << join unless blocks.include?(join)
            end
          end
        end
      end

      # ローカルごとの代入ブロック。仮引数はentryで代入済みとして扱う。
      def definitions
        defs = Hash.new { |hash, local| hash[local] = Set.new }
        @function.params.each { |param| defs[param] << @function.entry unless @shared.include?(param) }
        @function.blocks.each do |block|
          block.instructions.grep(StoreLocal).each do |store|
            defs[store.local] << block.id unless @shared.include?(store.local)
          end
        end
        defs
      end

      # --- 組み立てと番号の振り直し ---
      def assemble
        @function.blocks.map do |block|
          instructions, terminator = @body.fetch(block.id)
          phis = @phis[block.id].sort_by { |local, _| local.index }.map do |local, value|
            sources = @phi_sources[block.id][local].sort_by { |pred, _| pred.index }.to_h
            Phi.new(dest: value, type: @types.fetch(local), sources: sources, span: phi_span(block))
          end
          Block.new(id: block.id, instructions: (phis + instructions).freeze, terminator: terminator)
        end
      end

      def phi_span(block) = (block.instructions.first || block.terminator).span

      def renumber(function)
        order = function.blocks.flat_map(&:instructions).filter_map(&:dest)
        map = order.each_with_index.to_h { |value, i| [value, ValueId.new(i)] }
        blocks = function.blocks.map do |block|
          instructions = block.instructions.map do |i|
            Operands.replace(i.dest ? i.with(dest: map.fetch(i.dest)) : i, map)
          end
          Block.new(id: block.id, instructions: instructions.freeze,
                    terminator: Operands.replace(block.terminator, map))
        end
        function.with(blocks: blocks)
      end
    end
  end
end

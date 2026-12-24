# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # 定数畳み込み(pass名 const-fold)。定数だけが入力の Unary/Binary を Const にし、条件が定数の Branch を Jump にする。
      # 畳むのは「必ず同じ値になり、trapしない」ものだけ。div/rem は除数が0でない定数のときだけ畳む(0なら畳まず、
      # 0判定の分岐が定数で畳まれて、Trap終端へのjumpになる)。Intは任意精度、除算は0方向への切り捨て(IntMath)。
      class ConstFold
        PASS = "const-fold"
        ARITHMETIC = { add: :+, sub: :-, mul: :* }.freeze
        NOT_FOLDED = Object.new.freeze
        COMPARE = { eq: :==, ne: :!=, lt: :<, le: :<=, gt: :>, ge: :>= }.freeze

        def initialize(context)
          @context = context
        end

        def run(function)
          @consts = {}
          @dropped = [] # [前任ブロック, 後続ブロック]: 畳んだ分岐で、通らなくなった辺
          by_id = function.blocks.to_h { |block| [block.id, block] }
          folded = Dominance.new(function).reverse_postorder.to_h { |id| [id, fold_block(by_id.fetch(id))] }
          blocks = function.blocks.map { |block| folded.fetch(block.id, block) }
          function.with(blocks: drop_phi_inputs(blocks))
        end

        private

        # 支配木の順(逆後順)に見るので、定義は使用より先に見える。
        def fold_block(block)
          instructions = block.instructions.map { |instruction| fold_instruction(instruction) }
          Block.new(id: block.id, instructions: instructions, terminator: fold_terminator(block))
        end

        def fold_instruction(instruction)
          value = fold_value(instruction)
          return track(instruction) if value.equal?(NOT_FOLDED)

          folded = Const.new(dest: instruction.dest, type: instruction.type, value: value, span: instruction.span)
          rule = instruction.is_a?(Unary) ? "fold-unary" : "fold-binary"
          operands = instruction.used.map { |used| @consts.fetch(used) }.join(", ")
          @context.note(pass: PASS, rule: rule, before: instruction, after: folded,
                        reason: "all operands are constants (#{operands}); the result cannot trap")
          track(folded)
        end

        def track(instruction)
          @consts[instruction.dest] = instruction.value if instruction.is_a?(Const)
          instruction
        end

        def fold_value(instruction)
          return NOT_FOLDED unless Effects.of(instruction).foldable? # 文字列の割当て・長さなどは畳まない(ADR 0030)
          return NOT_FOLDED unless instruction.used.any? && instruction.used.all? { |value| @consts.key?(value) }

          case instruction
          when Unary then -@consts.fetch(instruction.source)
          when Binary then fold_binary(instruction.op, @consts.fetch(instruction.left),
                                       @consts.fetch(instruction.right))
          else NOT_FOLDED
          end
        end

        def fold_binary(operator, left, right)
          case operator
          when :div, :rem then right.zero? ? NOT_FOLDED : IntMath.public_send(operator, left, right)
          when *ARITHMETIC.keys then left.public_send(ARITHMETIC.fetch(operator), right)
          else left.public_send(COMPARE.fetch(operator), right)
          end
        end

        def fold_terminator(block)
          terminator = block.terminator
          return terminator unless terminator.is_a?(Branch) && @consts.key?(terminator.condition)

          taken = @consts.fetch(terminator.condition) ? terminator.then_target : terminator.else_target
          dropped = @consts.fetch(terminator.condition) ? terminator.else_target : terminator.then_target
          jump = Jump.new(target: taken, span: terminator.span)
          @dropped << [block.id, dropped] unless dropped == taken
          note_branch(terminator, jump, dropped, block.id)
          jump
        end

        def note_branch(terminator, jump, dropped, from)
          condition = terminator.condition
          @context.note(pass: PASS, rule: "fold-branch", before: terminator, after: jump,
                        reason: "the condition #{condition} is the constant #{@consts.fetch(condition)}; " \
                                "#{dropped} is no longer reachable from #{from}")
        end

        # 通らなくなった辺のphi入力を消す。
        def drop_phi_inputs(blocks)
          return blocks if @dropped.empty?

          blocks.map do |block|
            edges = @dropped.select { |_, target| target == block.id }.map(&:first)
            next block if edges.empty?

            instructions = block.instructions.map do |instruction|
              instruction.is_a?(Phi) ? instruction.with(sources: instruction.sources.except(*edges)) : instruction
            end
            Block.new(id: block.id, instructions: instructions, terminator: block.terminator)
          end
        end
      end
    end
  end
end

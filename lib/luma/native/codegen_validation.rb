# frozen_string_literal: true

module Luma
  module Native
    # CodeGen が使う、未対応の入力の検査(生成の前に「native: 未対応: <理由>」にする)。
    module CodeGenValidation
      SUPPORTED_TYPES = %i[Int Bool Unit].freeze
      SUPPORTED_INSTRUCTIONS = [MIR::Const, MIR::LoadLocal, MIR::StoreLocal, MIR::Unary, MIR::Binary, MIR::Call].freeze
      INT_MIN = -(2**62)
      INT_MAX = (2**62) - 1
      ARITHMETIC = %i[add sub mul div rem].freeze
      COMPARISONS = { eq: :e, ne: :ne, lt: :l, le: :le, gt: :g, ge: :ge }.freeze

      private

      def validate
        main = @functions.fetch(@program.main)
        unless supported_type?(main.return_type)
          raise Unsupported, "main の戻り型 #{type_name(main.return_type)}(Int・Unit だけ)"
        end

        @program.functions.each { |function| validate_function(function) }
      end

      def validate_function(function)
        raise Unsupported, "#{function.name}: do ブロック・defer の本体" if function.block_body || function.defer_body

        unless supported_type?(function.return_type)
          raise Unsupported, "#{function.name}: 戻り型 #{type_name(function.return_type)}"
        end

        function.locals.each { |local| validate_type(local.type, "#{function.name} のローカル #{local.name}") }
        function.blocks.each do |block|
          block.instructions.each { |instruction| validate_instruction(function, instruction) }
        end
      end

      def validate_instruction(function, instruction)
        unless SUPPORTED_INSTRUCTIONS.include?(instruction.class)
          raise Unsupported, "#{function.name}: MIR 命令 #{instruction.class.name.split('::').last}"
        end

        validate_type(instruction.type, "#{function.name} の値") if instruction.respond_to?(:type)
        case instruction
        when MIR::Const then validate_const(instruction)
        when MIR::Unary then raise Unsupported, "単項演算 #{instruction.op}" unless instruction.op == :neg
        when MIR::Binary then validate_binary(instruction)
        when MIR::Call then validate_call(instruction)
        end
      end

      def validate_call(instruction)
        raise Unsupported, "未知の関数の呼出し #{instruction.name}" unless @functions.key?(instruction.callee)
      end

      def validate_binary(instruction)
        return if ARITHMETIC.include?(instruction.op) || COMPARISONS.key?(instruction.op)

        raise Unsupported, "二項演算 #{instruction.op}"
      end

      def validate_const(instruction)
        value = instruction.value
        return if [true, false, UNIT].include?(value)
        raise Unsupported, "定数 #{value.inspect}" unless value.is_a?(Integer)
        return if value.between?(INT_MIN, INT_MAX)

        raise Unsupported, "Int リテラル #{value} は 63 ビットを超える(任意精度 Int は N1-3)"
      end

      def validate_type(type, where)
        raise Unsupported, "#{where} の型 #{type_name(type)}(Int・Unit・Bool だけ)" unless supported_type?(type)
      end

      def supported_type?(type) = SUPPORTED_TYPES.include?(type_name(type))

      def type_name(type) = @types.name_of(type)
    end
  end
end

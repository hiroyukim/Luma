# frozen_string_literal: true

module Luma
  class Evaluator
    # 文・制御構造・関数呼出しの評価。状態(@env/@depth/@functions)はEvaluatorが持つ。
    module Statements
      private

      def eval_statement(node)
        case node
        when AST::Block then eval_block(node)
        when AST::Assign, AST::Declare then assign(node)
        when AST::If then eval_if(node)
        when AST::While then eval_while(node)
        when AST::Return then raise ReturnSignal, node.value ? eval_node(node.value) : UNIT
        when AST::Call then eval_call(node)
        when AST::Case, AST::Try, AST::Defer then eval_enum_expr(node)
        else eval_struct(node)
        end
      end

      # 構造体の生成(フィールドは左から右)と参照(ADR 0013)。
      def eval_struct(node)
        case node
        when AST::StructNew then StructValue.new(node.name, node.inits.map { |init| eval_node(init.value) })
        when AST::FieldGet then eval_field(node)
        else eval_array(node)
        end
      end

      # 配列は参照で共有される可変のRuby配列。対象・添字・値を左から右に評価してから範囲を検査する(ADR 0017)。
      def eval_array(node)
        case node
        when AST::ArrayLit then node.elements.map { |element| eval_node(element) }
        when AST::Index then eval_index(node)
        when AST::MethodCall then eval_method(node)
        else raise ArgumentError, "unknown AST node: #{node.class}" # 実装バグ。trapにはしない
        end
      end

      def eval_index(node)
        array = eval_node(node.object)
        index = eval_node(node.index)
        checked_index(array, index, node.span)
        array.fetch(index)
      end

      def eval_method(node)
        array = eval_node(node.object)
        args = node.arguments.map { |argument| eval_node(argument) }
        if node.name == "push"
          array.push(args.first)
        else
          checked_index(array, args.first, node.span)
          array[args.first] = args.last
        end
        UNIT
      end

      def checked_index(array, index, span)
        raise Trap.index_out_of_range(span, index, array.length) unless index.between?(0, array.length - 1)
      end

      # 型検査済みなので、値は構造体でフィールドも存在する。位置は宣言順の添字で引く。
      def eval_field(node)
        value = eval_node(node.object)
        value.fields.fetch(@struct_fields.fetch(value.type_name).index(node.name))
      end

      # 末尾の文の値がブロックの値(falseも値)。空ブロックはUnit。
      def eval_block(node)
        values = node.statements.map { |statement| eval_node(statement) }
        values.empty? ? UNIT : values.last
      end

      def assign(node)
        @env[node.name] = eval_node(node.value)
        UNIT
      end

      def eval_if(node)
        if eval_node(node.condition)
          eval_node(node.then_branch)
        elsif node.else_branch
          eval_node(node.else_branch)
        else
          UNIT
        end
      end

      def eval_while(node)
        eval_node(node.body) while eval_node(node.condition)
        UNIT
      end

      def eval_call(node)
        arguments = node.arguments.map { |argument| eval_node(argument) }
        return eval_constructor(node, arguments) if @variants.key?(node.name)

        builtin = Builtins::FUNCTIONS[node.name]
        return eval_builtin(builtin, arguments.first, node.span) if builtin

        call_function(@functions.fetch(node.name), arguments, node.span)
      end

      def eval_builtin(builtin, argument, span)
        return Builtins.apply(builtin.opcode, argument) unless Builtins::HOST_OPCODES.include?(builtin.opcode)
        return @resources.open(argument) if builtin.opcode == :RES_OPEN

        raise Trap.invalid_resource(span, argument) unless @resources.open?(argument)

        @resources.close(argument)
        UNIT
      end

      # spanは呼出し式(R002の位置)。mainの起動にはSpanが無く、深さ0なので上限に達しない。
      # 各呼出しを専用のFiberで実行する。Rubyの1本のVMスタックは約1万フレームで尽きるため、1000段の再帰を
      # 素直に再帰すると上限(MAX_CALL_DEPTH)より先にSystemStackErrorになる。Fiberは自前のスタックを持つので、
      # 呼出しの深さがRubyのスタック上限に縛られない。並行実行の意味(スケジューラ)には使っていない。
      def call_function(definition, arguments, span)
        raise Trap.stack_overflow(span) if @depth >= MAX_CALL_DEPTH

        saved = @env
        @env = definition.params.map(&:name).zip(arguments).to_h
        @depth += 1
        begin
          Fiber.new { run_body(definition) }.resume
        ensure
          @depth -= 1
          @env = saved
        end
      end
    end
  end
end

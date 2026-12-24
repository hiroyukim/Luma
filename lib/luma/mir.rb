# frozen_string_literal: true

require_relative "ids"
require_relative "hir"

module Luma
  # MIR(設計書6・10節、Issue #26)。関数ごとのCFG。各ブロックは命令の列と、jump/branch/return/trapのいずれかの
  # 終端を1つ持つ。命令はデータ(Data)であり、RubyのProcを命令の代わりに持たない。
  # この段階は可変ローカル(LoadLocal/StoreLocal)で、SSAではない(#27)。値(ValueId)は関数内で1回だけ定義され、
  # ローカル(SymbolId)は何度でも代入できる。ASTにもHIRにも属さない(型は共有のTypeTable、名前はSymbolId)。
  module MIR
    # 命令。destは定義するValueId、typeはその型(TypeId)。usedは読むValueIdの列。
    Const = Data.define(:dest, :type, :value, :span) do
      def used = []
    end

    LoadLocal = Data.define(:dest, :type, :local, :span) do
      def used = []
    end

    StoreLocal = Data.define(:local, :source, :span) do
      def dest = nil

      def used = [source]
    end

    # opは :neg。
    Unary = Data.define(:dest, :type, :op, :source, :span) do
      def used = [source]
    end

    # opは :add :sub :mul :div :rem :eq :ne :lt :le :gt :ge。div/remは、直前の分岐で除数が0でないと確かめた後にだけ置く
    # (0のときはTrap終端へ進む)。したがって命令自体はtrapしない。
    Binary = Data.define(:dest, :type, :op, :left, :right, :span) do
      def used = [left, right]
    end

    Call = Data.define(:dest, :type, :callee, :name, :arguments, :span) do
      def used = arguments
    end

    # 終端。
    Jump = Data.define(:target, :span) do
      def used = []

      def successors = [target]
    end

    Branch = Data.define(:condition, :then_target, :else_target, :span) do
      def used = [condition]

      def successors = [then_target, else_target]
    end

    Return = Data.define(:value, :span) do
      def used = [value]

      def successors = []
    end

    # 実行がここへ来たらtrapする。kindは :division_by_zero(operatorは "/" か "%")。
    Trap = Data.define(:kind, :operator, :span) do
      def used = []

      def successors = []
    end

    Block = Data.define(:id, :instructions, :terminator)

    # localsは仮引数(先頭、paramsと同じ順)・利用者のローカル・下げるときの隠しローカル(temp)。blocksの先頭がentry。
    Function = Data.define(:symbol, :name, :params, :locals, :return_type, :blocks, :entry, :span)

    Program = Data.define(:types, :functions, :main, :span)
  end
end

require_relative "mir/lowering"
require_relative "mir/verifier"
require_relative "mir/printer"
require_relative "mir/interpreter"
require_relative "mir/bytecode_gen"

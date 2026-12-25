# frozen_string_literal: true

module Luma
  module MIR
    # doブロックと最小閉包(Issue #40、ADR 0021・0052)。閉包は、本体の関数(block_body: true)と、それを作ったフレームの組で、
    # ヒープの値ではない(型は関数型 `Fn[...]`)。値としては、呼出しの末尾の引数に渡し、受ける関数の仮引数から `CallBlock` で呼ぶだけ(第2級)。
    # 作ったフレームのローカルを共有するので(本体の captures)、閉包の呼出しの間、作ったフレームは必ず生きている。

    # 閉包を作る。calleeは本体の関数。destの型は、本体の仮引数・戻り型から決まる関数型。作るだけで本体は実行しない(未使用なら消せる)。
    MakeBlock = Data.define(:dest, :type, :callee, :name, :span) do
      def used = []
    end

    # 閉包を呼ぶ。closureは関数型の値、argumentsは左から右に評価済みの引数。結果の型は関数型の戻り型。呼出し(Call)と同じく、何が起きるか
    # 分からない(trap・副作用)ものとして扱い、消さず・動かさない。呼出しの深さは関数の呼出しと同じ上限(R002)で数える。
    CallBlock = Data.define(:dest, :type, :closure, :arguments, :span) do
      def used = [closure, *arguments]
    end

    # 配列の長さ(Int)。`each` の反復が、反復のたびに読む(ADR 0021 6。ブロックが配列へpushしても、増えた分まで回る)。
    ArrayLen = Data.define(:dest, :type, :array, :span) do
      def used = [array]
    end
  end
end

# frozen_string_literal: true

module Luma
  module MIR
    # deferの登録(Issue #39、ADR 0048)。calleeは本体の関数(defer_body: true。引数は登録時に読む値の写し)、argumentsは登録時の
    # 値(本体の仮引数と同じ順・同じ型)。関数の終了(return・Err伝播・trap)で、登録の逆順に実行される(解放リスト)。
    # destはUnit。登録するだけで本体は実行しないが、後で実行されるので、消さず・動かさない(writes_state/io)。
    DeferPush = Data.define(:dest, :type, :callee, :name, :arguments, :span) do
      def used = arguments
    end

    # Hostの資源の窓口(ADR 0020・0048)。opは :open(sourceはString。結果はInt のハンドル)か :close(sourceはInt。結果はUnit。
    # 開いていないハンドルはこの命令がtrap(LUMA-R005)する)。Hostの状態を変える(io/writes_state)。
    ResourceOp = Data.define(:dest, :type, :op, :source, :span) do
      def used = [source]
    end
  end
end

# frozen_string_literal: true

module Luma
  module MIR
    class Optimizer
      # 命令の副作用の分類表(設計書6節の may_trap / reads_state / writes_state / io、ADR 0030 第4節)。
      # 最適化passは、命令の種類ごとの判断をここに集める(passの中に命令クラスの一覧を散らさない)。
      # 新しい命令を足したら、この表にも足す(無い命令は KeyError で、分類を忘れたまま最適化されない)。
      # - may_trap: 実行すると言語上のtrapを起こしうる(Binary の div/rem は、0判定の分岐が前にあるので命令自体は
      #   trapしないが、最適化器は「消さない」側に倒す。Call は呼び先のtrapを含む)。
      # - reads_state / writes_state: 可変な状態(ローカル、将来の可変ヒープ)を読む/書く。Stringは不変なので、文字列の
      #   内容を読むStrMeasureはreads_stateではない(参照そのものは引数の値として渡る)。
      # - 配列(ADR 0033): ArrayGet は範囲外でtrapし可変な配列の中身を読む(may_trap・reads_state。結果が未使用でも消さない)。
      #   ArrayPush は配列を書き換える(writes_state)。ArraySet は範囲外でtrapし、書き換える(may_trap・writes_state)。
      #   NewArray の割当てだけが、未使用なら消せる(要素を作る式は別の命令なので、その副作用・trapは残る)。
      # - 構造体(ADR 0035): NewStruct は割当てだけ(trapせず状態も書かない。未使用なら消せる)。FieldGet はtrapしない(nullが無い)が、
      #   オブジェクトの中身を読むので reads_state とする(今の構造体は不変だが、将来フィールドの更新が入っても分類を変えずに済む
      #   ように保守的に倒す。reads_state は消す・動かさない判断のうち「消す」を妨げない)。書込み命令は言語に無い。
      # - 列挙型(ADR 0039・0040): NewVariant は割当てだけ(未使用なら消せる)。IsVariant はtrapしない読み(reads_state。不変だが FieldGet と同じ
      #   保守的な分類)で、未使用なら消せる。VariantField は別の変種に対しtrap(R004)しうるので may_trap で、結果が未使用でも消さない。
      # - doブロック(ADR 0052): MakeBlock は閉包を作るだけ(本体は実行しない。未使用なら消せる)。CallBlock は Call と同じ(本体の中の
      #   trap・状態の書換え・Host操作を含みうるので、消さず、動かさない)。ArrayLen は可変な配列の長さを読む(trapしない)。
      #   ブロックが書き換える共有ローカルはSSAの値にならず、LoadLocal/StoreLocalとして残る(順序は変わらない)。
      # - io: Host(ファイル・時計・ネットワーク・プロセス・出力)に触れる。
      # - allocates: ヒープにオブジェクトを割り当てる。割当ては、trapせず、状態もHostも書かず、言語から同一性を観察
      #   できない(Stringに ==・参照比較は無い)。観察できるのはGC統計だけなので、結果が未使用なら削除してよい。
      # - foldable: 入力が全て定数なら、実行せずに定数へ畳める(const-fold)。
      Effect = Data.define(:may_trap, :reads_state, :writes_state, :io, :allocates, :foldable) do
        # 検査・表示用に、フラグだけ(foldableを除く)を並べる。
        def to_a = [may_trap, reads_state, writes_state, io, allocates]

        # 結果が使われないとき、削除しても言語上の振る舞い(値・trap・状態・出力)が変わらない。
        def removable? = !may_trap && !writes_state && !io

        def foldable? = foldable
      end

      module Effects
        PURE = Effect.new(may_trap: false, reads_state: false, writes_state: false, io: false, allocates: false,
                          foldable: false)
        FOLDABLE = PURE.with(foldable: true)
        ALLOCATES = PURE.with(allocates: true)
        # 呼出しは、呼び先が何をするか分からないので、全て起こりうるとして扱う。
        CALL = Effect.new(may_trap: true, reads_state: true, writes_state: true, io: true, allocates: true,
                          foldable: false)

        # deferの登録(ADR 0048)は、関数の終了時に本体が実行される約束を作る。登録そのものはtrapしないが、消す・並べ替えると
        # 終了時の実行(順序・資源のclose)が変わるので、状態を書き(writes_state)、Hostに触れる(io)ものとして扱う。
        DEFER = PURE.with(writes_state: true, io: true)
        # 資源の開閉(Host)。closeは開いていないハンドルでtrap(R005)しうるので、まとめて may_trap とする。結果が未使用でも消さない。
        RESOURCE = PURE.with(may_trap: true, writes_state: true, io: true)

        TABLE = {
          Const => PURE, Unary => FOLDABLE, Binary => FOLDABLE, Phi => PURE, Param => PURE,
          LoadLocal => PURE.with(reads_state: true), StoreLocal => PURE.with(writes_state: true), Call => CALL,
          NewString => ALLOCATES, Concat => ALLOCATES, ToS => ALLOCATES, StrMeasure => PURE,
          NewArray => ALLOCATES, ArrayGet => PURE.with(may_trap: true, reads_state: true),
          ArrayPush => PURE.with(writes_state: true), ArraySet => PURE.with(may_trap: true, writes_state: true),
          NewStruct => ALLOCATES, FieldGet => PURE.with(reads_state: true),
          NewVariant => ALLOCATES, IsVariant => PURE.with(reads_state: true),
          VariantField => PURE.with(may_trap: true, reads_state: true),
          DeferPush => DEFER, ResourceOp => RESOURCE,
          MakeBlock => ALLOCATES, CallBlock => CALL, ArrayLen => PURE.with(reads_state: true)
        }.freeze

        DIVISION = %i[div rem].freeze

        module_function

        def of(instruction)
          effect = TABLE.fetch(instruction.class)
          return effect unless instruction.is_a?(Binary) && DIVISION.include?(instruction.op)

          effect.with(may_trap: true)
        end
      end
    end
  end
end

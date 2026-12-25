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

    # ヒープ命令(#31、ADR 0030)。結果はRef型(ObjRefを指す値)。値はdestに入るObjRefで、中身の文字列は不変。
    # NewStringは実行のたびに新しいオブジェクトを割り当てる(リテラルを共有しない。VMのCONSTと同じ)。
    NewString = Data.define(:dest, :type, :value, :span) do
      def used = []
    end

    # partsは左から右に評価済みの Ref[String] を連結する(1個以上)。バイトコードの CONCAT n に対応する。
    Concat = Data.define(:dest, :type, :parts, :span) do
      def used = parts
    end

    # Int/Bool/Unit/Ref[String] の表示変換(TO_S)。結果は新しい Ref[String]。
    ToS = Data.define(:dest, :type, :source, :span) do
      def used = [source]
    end

    # 文字列の長さ(即値のIntを返す)。opは :bytesize(UTF-8のバイト数)か :scalar_count(Unicodeスカラー値の数)。
    StrMeasure = Data.define(:dest, :type, :op, :source, :span) do
      def used = [source]
    end

    # 配列のヒープ命令(#32、ADR 0033)。配列はObjRefで指す可変オブジェクトで、代入・引数渡しで共有される。
    # NewArrayは実行のたびに新しい配列を割り当てる。elementsは左から右に評価済みの値(空配列は空)。destの型は Ref[Array[T]]。
    NewArray = Data.define(:dest, :type, :elements, :span) do
      def used = elements
    end

    # 添字の読み出し。範囲外(index < 0 または index >= 長さ)は、この命令がtrap(LUMA-R003、Spanは命令のspan)する。
    # CFGの辺にはしない(ADR 0033 第2節)。destの型は要素の型。
    ArrayGet = Data.define(:dest, :type, :array, :index, :span) do
      def used = [array, index]
    end

    # 末尾への追加。destはUnit。配列の内容を書き換える(writes_state)。
    ArrayPush = Data.define(:dest, :type, :array, :value, :span) do
      def used = [array, value]
    end

    # 要素の置換。範囲外はこの命令がtrap(LUMA-R003)する。destはUnit。
    ArraySet = Data.define(:dest, :type, :array, :index, :value, :span) do
      def used = [array, index, value]
    end

    # 構造体のヒープ命令(#33、ADR 0035)。構造体はObjRefで指す不変のオブジェクト(フィールドの更新手段は言語に無い)。
    # NewStructは実行のたびに新しい構造体を割り当てる。fieldsは宣言順(=左から右に評価済み)の値。destの型は構造体型(Ref[User]など)。
    NewStruct = Data.define(:dest, :type, :fields, :span) do
      def used = fields
    end

    # フィールドの読み出し。indexは宣言順の位置、fieldはその名前(表示と検証用)。trapしない(nullが無い)。destの型はフィールドの型。
    FieldGet = Data.define(:dest, :type, :object, :index, :field, :span) do
      def used = [object]
    end

    # 列挙型のヒープ命令(#34、ADR 0039)。列挙値はObjRefで指す不変のオブジェクト(payloadの更新手段は言語に無い)。
    # NewVariantは実行のたびに新しい列挙値を割り当てる。variantは列挙型の宣言順のコンストラクタの位置、constructorはその名前
    # (表示と検証用)、fieldsはpayload(左から右に評価済みの値。引数なしは空)。destの型は列挙型(Ref[Shape]・Ref[Option[Int]]など)。
    NewVariant = Data.define(:dest, :type, :variant, :constructor, :fields, :span) do
      def used = fields
    end

    # 列挙値が指定のコンストラクタかの判定。destはBool。trapしない。case/in の腕の判定にだけ使い、分岐はCFGのBranchで行う。
    IsVariant = Data.define(:dest, :type, :value, :variant, :constructor, :span) do
      def used = [value]
    end

    # payloadの読み出し(indexは0始まりの位置)。値が指定のコンストラクタでなければこの命令がtrap(LUMA-R004、Spanは命令のspan)する。
    # コンパイラは IsVariant の判定で真になった腕にだけ置くので、検証済みのMIRでは起きない(手書きのMIRでも安全にtrapする)。
    # CFGの辺にはしない(ADR 0039 第4節)。destの型はpayloadの型。
    VariantField = Data.define(:dest, :type, :value, :variant, :constructor, :index, :span) do
      def used = [value]
    end

    # SSA形式(#27、ADR 0028)の命令。Phiはブロックの先頭だけに置き、sourcesは「前任ブロックのBlockId → その辺で
    # 流れ込む値」(辺ごとに1つ)。PhiのusedはPhiが属するブロックの入口ではなく、各辺の前任ブロックの出口で読まれる。
    Phi = Data.define(:dest, :type, :sources, :span) do
      def used = sources.values
    end

    # 仮引数の初期値を読む(entryの先頭だけ)。SSAではローカルの読み書きを持たないので、仮引数もこの命令で値にする。
    Param = Data.define(:dest, :type, :local, :span) do
      def used = []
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
    # formは :locals(可変ローカル。LoadLocal/StoreLocal)か :ssa(Phi/Param。ローカルは仮引数だけ残る)。
    # defer_bodyは、deferの本体を切り出した関数(ADR 0048)。Callでは呼べず、DeferPushだけが登録する。仮引数は登録時のローカルの写し。
    # block_bodyは、doブロックの本体を切り出した関数(ADR 0052)。Callでは呼べず、MakeBlockだけが閉包にする。仮引数はブロック引数。capturesは
    # 本体が作った関数と共有するローカル(localsにも含む)で、値の写しではなく、作ったフレームのローカルそのものを読み書きする。
    Function = Data.define(:symbol, :name, :params, :locals, :return_type, :blocks, :entry, :span, :form,
                           :defer_body, :block_body, :captures) do
      def initialize(form: :locals, defer_body: false, block_body: false, captures: [].freeze, **fields) = super
    end

    Program = Data.define(:types, :functions, :main, :span)
  end
end

require_relative "mir/defer_instructions"
require_relative "mir/block_instructions"
require_relative "mir/lowering"
require_relative "mir/operands"
require_relative "mir/dominance"
require_relative "mir/critical_edges"
require_relative "mir/ssa_builder"
require_relative "mir/verifier"
require_relative "mir/printer"
require_relative "mir/interpreter"
require_relative "mir/bytecode_gen"
require_relative "mir/optimizer"

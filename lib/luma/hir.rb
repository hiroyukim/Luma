# frozen_string_literal: true

require_relative "ids"

module Luma
  # 型付きHIR(設計書4・10節、Issue #26)。型検査済みの木(TypedNode)から作る、不変で明示IDを持つ木。
  # ASTは構文、HIRは「名前と型が解決済みの意味」、MIRはCFGと、役割を混ぜない:
  # - 名前はSymbolId(関数・ローカル)、型はTypeIdで指す。名前の文字列で変数を識別しない。
  # - 単項の `+` は値を変えないのでHIRには残さない。elsifはASTの時点でelseの中のifになっている。
  # - 式は必ずtype(TypeId)とspanを持つ。`Never` は値を生まない式(returnなど)の型。
  module HIR
    # 型表。名前とTypeIdの対応を持つ。組込みの割当ては固定(Int=t0, Bool=t1, Unit=t2, Never=t3, String=t4)で、
    # HIRとMIRが共有する。String と配列はヒープ値で、MIRでは即値ではなくObjRefを指す参照型 `Ref[String]` /
    # `Ref[Array[Int]]` として扱う(ADR 0030・0033)。即値型(Int/Bool/Unit/Never)とは heap_ref? で区別する。
    # 配列型(`Array[T]`、型の記号はTypesの規則)は、HIRへ下げる途中で最初に現れた順に t5 から割り当てる(要素の型が先)。
    # 要素の型が表に無い(Bytes・構造体など)配列は、id_of が nil を返す(= HIRが H001 で拒否する)。
    class TypeTable
      NAMES = %i[Int Bool Unit Never String].freeze
      HEAP_REFS = %i[String].freeze

      def initialize
        @names = NAMES.dup
      end

      def id_of(name)
        name = name.to_sym
        index = @names.index(name)
        return TypeId.new(index) if index

        intern_array(name)
      end

      def name_of(id) = @names.fetch(id.index)

      # ヒープ値(ObjRefで指す型)か。即値(Int/Bool/Unit)はfalse。
      def heap_ref?(id)
        name = name_of(id)
        HEAP_REFS.include?(name) || Types.array?(name)
      end

      # 配列型の要素の型のID。配列型でなければnil。
      def element_of(id)
        element = Types.element(name_of(id))
        element && id_of(element)
      end

      # 観察出力用の名前。ヒープ値は `Ref[String]` / `Ref[Array[Int]]` のように参照であることを示す。
      def display_name(id) = heap_ref?(id) ? "Ref[#{name_of(id)}]" : name_of(id).to_s

      def entries = @names.each_with_index.map { |name, i| [TypeId.new(i), name] }

      private

      # 要素の型が表にある配列型だけを、末尾に追加する(要素の型を先に追加する)。
      def intern_array(name)
        return nil unless Types.array?(name) && id_of(Types.element(name))

        @names << name
        TypeId.new(@names.length - 1)
      end
    end

    # 関数のローカル(仮引数を含む)。tempは下げるときに作る隠しローカルで、利用者の名前ではない(MIRだけが作る)。
    Local = Data.define(:symbol, :name, :type, :temp) do
      def initialize(symbol:, name:, type:, temp: false) = super
    end

    Program = Data.define(:types, :functions, :main, :symbol_count, :span)

    # paramsはSymbolIdの列(localsの先頭に同じ順で並ぶ)。bodyは式。
    Function = Data.define(:symbol, :name, :params, :locals, :return_type, :body, :span)

    # 式。値(Int/Bool/Unitの即値、またはString。Stringのvalueは復号済みの不変UTF-8文字列)。
    Const = Data.define(:value, :type, :span)
    LocalGet = Data.define(:symbol, :type, :span)
    # ローカルへの代入(宣言を含む)。値はUnit。
    LocalSet = Data.define(:symbol, :value, :type, :span)
    # opは :neg。
    Unary = Data.define(:op, :operand, :type, :span)
    # opは :add :sub :mul :div :rem :eq :ne :lt :le :gt :ge。
    Binary = Data.define(:op, :left, :right, :type, :span)
    # 短絡する論理演算。opは :and / :or。
    Logical = Data.define(:op, :left, :right, :type, :span)
    # else_branchはnilなら省略(値はUnit)。
    If = Data.define(:condition, :then_branch, :else_branch, :type, :span)
    While = Data.define(:condition, :body, :type, :span)
    # 配列リテラル(ADR 0017)。elementsは左から右に評価する式(空配列は空)。結果は新しい配列(Array[T])。
    ArrayLit = Data.define(:elements, :type, :span)
    # 添字の読み出し `array[index]`。対象、添字の順に評価してから範囲を検査する(範囲外はtrap)。
    Index = Data.define(:array, :index, :type, :span)
    # `array.push(value)`(末尾へ追加。Unit)と `array.set(index, value)`(置換。範囲外はtrap。Unit)。
    ArrayPush = Data.define(:array, :value, :type, :span)
    ArraySet = Data.define(:array, :index, :value, :type, :span)
    # 文字列補間。partsは左から右に評価する式(テキストはString型のConst)。結果はString。
    Interp = Data.define(:parts, :type, :span)
    # 組込み関数の呼出し(ADR 0012のbytesize/scalar_countだけ)。nameは文字列、argumentsは1個。
    BuiltinCall = Data.define(:name, :arguments, :type, :span)
    # 文の並び。最後の式が値。空はUnit。
    Block = Data.define(:statements, :type, :span)
    # calleeはSymbolId。引数は左から右に評価する。
    Call = Data.define(:callee, :name, :arguments, :type, :span)
    # valueがnilなら値なしreturn(Unit)。
    Return = Data.define(:value, :type, :span)
  end
end

require_relative "hir/lowering"
require_relative "hir/printer"

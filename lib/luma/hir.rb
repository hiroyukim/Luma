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
    # HIRとMIRが共有する。String・配列・構造体はヒープ値で、MIRでは即値ではなくObjRefを指す参照型 `Ref[String]` /
    # `Ref[Array[Int]]` / `Ref[User]` として扱う(ADR 0030・0033・0035)。即値型(Int/Bool/Unit/Never)とは heap_ref? で区別する。
    # 配列型(`Array[T]`、型の記号はTypesの規則)と構造体型(公称型の名前の記号)は、HIRへ下げる途中で最初に現れた順に
    # t5 から割り当てる(要素・フィールドの型が先)。要素・フィールドの型が表に無い(Bytes・列挙型など)型や、直接の自己参照を
    # 持つ構造体は、id_of が nil を返す(= HIRが H001 で拒否する)。
    # structs は宣言された構造体の {名前 => [[フィールド名, 型の名前], ...]}(宣言順)。表に載るのは id_of で引かれたものだけ。
    class TypeTable
      NAMES = %i[Int Bool Unit Never String].freeze
      HEAP_REFS = %i[String].freeze

      def initialize(structs = {})
        @names = NAMES.dup
        @declared = structs.to_h do |name, fields|
          [name.to_sym, fields.map do |field, type|
            [field.to_s, type.to_sym]
          end]
        end
        @fields = {}
        @interning = []
      end

      def id_of(name)
        name = name.to_sym
        index = @names.index(name)
        return TypeId.new(index) if index

        intern_array(name) || intern_struct(name)
      end

      def name_of(id) = @names.fetch(id.index)

      # ヒープ値(ObjRefで指す型)か。即値(Int/Bool/Unit)はfalse。
      def heap_ref?(id)
        name = name_of(id)
        HEAP_REFS.include?(name) || Types.array?(name) || @fields.key?(name)
      end

      # 配列型の要素の型のID。配列型でなければnil。
      def element_of(id)
        element = Types.element(name_of(id))
        element && id_of(element)
      end

      def struct?(id) = @fields.key?(name_of(id))

      # 構造体型の宣言順の [フィールド名, 型のID] の列。構造体型でなければnil。
      def fields_of(id) = @fields[name_of(id)]

      # フィールドの宣言順の位置。無ければnil。
      def field_index(id, field) = fields_of(id)&.index { |name, _type| name == field }

      # 表にある構造体型のID(表に載った順。フィールドの型が先)。
      def struct_ids = entries.filter_map { |id, name| id if @fields.key?(name) }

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

      # 宣言済みで、全フィールドの型が表にある構造体だけを、末尾に追加する(フィールドの型を先に追加する)。
      # 解決中の構造体を再び引く(直接・間接の自己参照)と値を作れない型なので、nilにする。
      def intern_struct(name)
        fields = @declared[name]
        return nil if fields.nil? || @interning.include?(name)

        @interning.push(name)
        ids = fields.map { |_field, type| id_of(type) }
        @interning.pop
        return nil if ids.any?(&:nil?)

        @names << name
        @fields[name] = fields.map(&:first).zip(ids).freeze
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
    # 構造体の生成 `Name.new(...)`(ADR 0013)。fieldsは宣言順(=左から右の評価順)の式。結果は新しい構造体(型は構造体型)。
    StructNew = Data.define(:name, :fields, :type, :span)
    # フィールド参照 `object.name`。objectを評価してから読む。構造体は不変なので、値は生成時のものから変わらない。
    FieldGet = Data.define(:object, :name, :type, :span)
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

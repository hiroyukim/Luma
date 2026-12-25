# frozen_string_literal: true

require_relative "ids"
require_relative "hir/rejected_declarations"

module Luma
  # 型付きHIR(設計書4・10節、Issue #26)。型検査済みの木(TypedNode)から作る、不変で明示IDを持つ木。
  # ASTは構文、HIRは「名前と型が解決済みの意味」、MIRはCFGと、役割を混ぜない:
  # - 名前はSymbolId(関数・ローカル)、型はTypeIdで指す。名前の文字列で変数を識別しない。
  # - 単項の `+` は値を変えないのでHIRには残さない。elsifはASTの時点でelseの中のifになっている。
  # - 式は必ずtype(TypeId)とspanを持つ。`Never` は値を生まない式(returnなど)の型。
  module HIR
    # 型表。名前とTypeIdの対応を持つ。組込みの割当ては固定(Int=t0, Bool=t1, Unit=t2, Never=t3, String=t4)で、
    # HIRとMIRが共有する。String・配列・構造体・列挙型はヒープ値で、MIRでは即値ではなくObjRefを指す参照型 `Ref[String]` /
    # `Ref[Array[Int]]` / `Ref[User]` / `Ref[Option[Int]]` として扱う(ADR 0030・0033・0035・0039)。即値型(Int/Bool/Unit/Never)とは
    # heap_ref? で区別する。
    # 配列型(`Array[T]`、型の記号はTypesの規則)・構造体型(公称型の名前の記号)・列挙型(単相化済みの型の記号。`Option[Int]` など)は、
    # HIRへ下げる途中で最初に現れた順に t5 から割り当てる(要素・フィールド・payloadの型が先)。要素・フィールド・payloadの型が表に無い
    # (Bytesなど)型や、列挙型を挟まずに自分自身を含む構造体は、id_of が nil を返す(= HIRが H001 で拒否する)。
    # 列挙型を挟む自己参照(`List = Nil | Cons(Int, List)`、構造体と列挙型が互いを含む型)は、値を作れるので許す。その場合は参照される時点で
    # 先にIDを予約する(完成の前に引かれる)。
    # structs は宣言された構造体の {名前 => [[フィールド名, 型の名前], ...]}(宣言順)、enums は型検査の列挙型表
    # [[型名, [[コンストラクタ名, [引数の型の名前, ...]], ...]], ...]。表に載るのは id_of で引かれたものだけ。
    class TypeTable
      NAMES = %i[Int Bool Unit Never String].freeze
      HEAP_REFS = %i[String].freeze

      def initialize(structs = {}, enums = [])
        @names = NAMES.dup
        @declared = structs.to_h do |name, fields|
          [name.to_sym, fields.map do |field, type|
            [field.to_s, type.to_sym]
          end]
        end
        @declared_enums = declared_enums(enums)
        @fields = {}
        @variants = {}
        @interning = []
        @rejected = RejectedDeclarations.find(@declared, @declared_enums, NAMES)
      end

      def id_of(name)
        name = name.to_sym
        index = @names.index(name)
        return TypeId.new(index) if index
        return reserve(name) if @interning.include?(name)

        intern_array(name) || intern_struct(name) || intern_enum(name) || intern_function(name)
      end

      def name_of(id) = @names.fetch(id.index)

      # ヒープ値(ObjRefで指す型)か。即値(Int/Bool/Unit)はfalse。
      def heap_ref?(id)
        name = name_of(id)
        HEAP_REFS.include?(name) || Types.array?(name) || @fields.key?(name) || @variants.key?(name)
      end

      # 配列型の要素の型のID。配列型でなければnil。
      def element_of(id)
        element = Types.element(name_of(id))
        element && id_of(element)
      end

      # 関数型(ブロックの型。ADR 0021・0052)か。閉包は作ったフレームのローカルを指す値で、ヒープの値ではない。
      def function?(id) = Types.function?(name_of(id))

      # 関数型の引数の型のIDの列と、戻り型のID。関数型でなければnil。
      def function_params(id) = function?(id) ? Types.function_params(name_of(id)).map { |type| id_of(type) } : nil

      def function_return(id) = function?(id) ? id_of(Types.function_return(name_of(id))) : nil

      def struct?(id) = @fields.key?(name_of(id))

      # 構造体型の宣言順の [フィールド名, 型のID] の列。構造体型でなければnil。
      def fields_of(id) = @fields[name_of(id)]

      # フィールドの宣言順の位置。無ければnil。
      def field_index(id, field) = fields_of(id)&.index { |name, _type| name == field }

      # 表にある構造体型のID(表に載った順。フィールドの型が先)。
      def struct_ids = entries.filter_map { |id, name| id if @fields.key?(name) }

      def enum?(id) = @variants.key?(name_of(id))

      # 列挙型の宣言順の [コンストラクタ名, [payloadの型のID, ...]] の列。列挙型でなければnil。
      def variants_of(id) = @variants[name_of(id)]

      # コンストラクタの宣言順の位置。無ければnil。
      def variant_index(id, constructor) = variants_of(id)&.index { |name, _types| name == constructor }

      # 表にある列挙型のID(表に載った順)。
      def enum_ids = entries.filter_map { |id, name| id if @variants.key?(name) }

      # 観察出力用の名前。ヒープ値は `Ref[String]` / `Ref[Array[Int]]` のように参照であることを示す。
      def display_name(id) = heap_ref?(id) ? "Ref[#{name_of(id)}]" : name_of(id).to_s

      def entries = @names.each_with_index.map { |name, i| [TypeId.new(i), name] }

      private

      def declared_enums(enums)
        enums.to_h do |name, variants|
          [name.to_sym, variants.map { |constructor, types| [constructor.to_s, types.map(&:to_sym)] }]
        end
      end

      # 要素の型が表にある配列型だけを、末尾に追加する(要素の型を先に追加する)。
      def intern_array(name)
        return nil unless Types.array?(name) && id_of(Types.element(name))

        slot(name)
      end

      # 宣言済みで、全フィールドの型が表にある構造体だけを、末尾に追加する(フィールドの型を先に追加する)。
      # 引数と戻り型が全て表にある関数型(`Fn[Int,Unit]`)だけを、末尾に追加する(引数・戻り型を先に追加する)。
      def intern_function(name)
        return nil unless Types.function?(name)
        return nil if Types.split(name)[1].any? { |type| Types.function?(type) || id_of(type).nil? }

        slot(name)
      end

      def intern_struct(name)
        fields = @declared[name]
        return nil if fields.nil? || @rejected.include?(name)

        ids = resolving(name) { fields.map { |_field, type| id_of(type) } }
        return nil if ids.any?(&:nil?)

        @fields[name] = fields.map(&:first).zip(ids).freeze
        slot(name)
      end

      # 宣言済みで、全payloadの型が表にある列挙型だけを、末尾に追加する(payloadの型を先に追加する)。
      def intern_enum(name)
        variants = @declared_enums[name]
        return nil if variants.nil? || @rejected.include?(name)

        ids = resolving(name) { variants.map { |_constructor, types| types.map { |type| id_of(type) } } }
        return nil if ids.flatten.any?(&:nil?)

        @variants[name] = variants.map(&:first).zip(ids).freeze
        slot(name)
      end

      def resolving(name)
        @interning.push(name)
        yield
      ensure
        @interning.pop
      end

      # 型の記号のIDを返す。まだ無ければ末尾に追加する(自己参照で先に予約されていればそのID)。
      def slot(name)
        index = @names.index(name)
        return TypeId.new(index) if index

        reserve(name)
      end

      def reserve(name)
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
    # 構造体の生成 `Name.new(...)`(ADR 0013)。fieldsは宣言順(=左から右の評価順)の式。結果は新しい構造体(型は構造体型)。
    StructNew = Data.define(:name, :fields, :type, :span)
    # フィールド参照 `object.name`。objectを評価してから読む。構造体は不変なので、値は生成時のものから変わらない。
    FieldGet = Data.define(:object, :name, :type, :span)
    # 列挙型のコンストラクタ `Circle(3)` / 引数なしの `Empty`(ADR 0018・0039)。variantは宣言順の位置、fieldsは左から右に評価する
    # payload(引数なしは空)。結果は新しい列挙値(型は列挙型。Option/Resultは単相化した型)。
    VariantNew = Data.define(:constructor, :variant, :fields, :type, :span)
    # `case subject / in ... / end`。subjectを1回だけ評価し、armsを上から順に試す。値は選んだ腕の値。
    Case = Data.define(:subject, :arms, :type, :span)
    # 1本の腕。constructorがnilなら `else` の腕(variantもnil、bindingsは空)。bindingsはpayloadの位置ごとのローカル(SymbolId)で、
    # `_` はnil。束縛は腕ごとの新しいローカルで、外側の同名のローカルを書き換えない(ADR 0018)。typeは本体の型。
    CaseArm = Data.define(:constructor, :variant, :bindings, :body, :type, :span)
    # `try(operand)`(ADR 0019・0041)。operandを1回評価し、Okなら中身(type)、Errならその中身で関数の戻り型(return_type)の
    # Errを作り直して関数から返る。typeはOkの中身の型、return_typeは囲む関数の戻り型 Result[_, E]。
    Try = Data.define(:operand, :return_type, :type, :span)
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
    # `do |a, b| ... end`(ADR 0021・0052)。値は閉包(型は関数型 `Fn[...]`)で、作ったフレームのローカルを共有する。paramsは引数のローカル
    # (SymbolId)、capturesは外側にすでにあり、本体が読み書きする共有のローカル(宣言順)、localsは本体の中だけのローカル(引数を含む。
    # 外へ出ない)。外側の関数のlocalsには載らない。
    DoBlock = Data.define(:params, :captures, :locals, :body, :type, :span)
    # 関数型のローカル(ブロック引数)の呼出し `block(x)`。blockはそのローカル(SymbolId)、引数は左から右に評価する式。
    BlockCall = Data.define(:block, :arguments, :type, :span)
    # `array.each do |x| ... end`(ADR 0021 6)。arrayを評価し、blockを作り、長さを反復のたびに読みながら要素を先頭から渡す。値はUnit。
    Each = Data.define(:array, :block, :type, :span)
  end
end

require_relative "hir/lowering"
require_relative "hir/printer"

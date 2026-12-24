# frozen_string_literal: true

module Luma
  # 文字列とBytesの最小API(ADR 0012)と、値の表示変換。参照評価器とVMが同じ実装を使い、結果の一致を保つ。
  # 値の表現: StringはUTF-8の不変Ruby文字列、BytesはBINARY(ASCII-8BIT)の不変Ruby文字列。エンコーディングで区別するが、
  # 型の区別は型検査とVerifierが行う(実行時の値からは判定しない)。
  module Builtins
    # 組込み関数。paramsは引数の型、opcodeはVMの命令。名前は暫定(ADR 0012)。
    Spec = Struct.new(:params, :return_type, :opcode, keyword_init: true)

    FUNCTIONS = {
      # UTF-8のバイト数。
      "bytesize" => Spec.new(params: [:String], return_type: :Int, opcode: :STR_BYTESIZE),
      # Unicodeスカラー値の数。結合文字や絵文字の列は表示上の1文字でも複数に数える。「文字数」とは呼ばない。
      "scalar_count" => Spec.new(params: [:String], return_type: :Int, opcode: :STR_SCALARS),
      # UTF-8のバイト列へ変換する。
      "to_bytes" => Spec.new(params: [:String], return_type: :Bytes, opcode: :STR_TO_BYTES),
      "byte_length" => Spec.new(params: [:Bytes], return_type: :Int, opcode: :BYTES_SIZE),
      # Host経由の資源(ADR 0020、名前は暫定)。ハンドルはInt。閉じていないハンドルのcloseはtrap(LUMA-R005)。
      "open_resource" => Spec.new(params: [:String], return_type: :Int, opcode: :RES_OPEN),
      "close_resource" => Spec.new(params: [:Int], return_type: :Unit, opcode: :RES_CLOSE)
    }.freeze

    # Hostの状態を使う組込み命令。純粋な `apply` ではなく、VMと評価器がHostの資源表へ渡す。
    HOST_OPCODES = %i[RES_OPEN RES_CLOSE].freeze

    # `#{expr}` の表示変換を受けられる型。Bytesは含めない(StringとBytesを混同しない)。
    DISPLAYABLE = %i[Int Bool Unit String].freeze

    module_function

    def display(value)
      case value
      when String then value
      when UNIT then "()"
      else value.to_s # Integer, true, false
      end
    end

    # 配列の要素や構造体のフィールドとして出す表示(ADR 0017)。文字列は引用符付き、配列は `[a, b]`。
    def show(value)
      case value
      when String then value.inspect
      when Array then "[#{value.map { |element| show(element) }.join(', ')}]"
      when UNIT then "()"
      else value.to_s
      end
    end

    def concat(values) = values.join.freeze

    # 引数1個の組込み命令を適用する。opcodeは固定表のもの。
    def apply(opcode, value)
      case opcode
      when :STR_BYTESIZE, :BYTES_SIZE then value.bytesize
      when :STR_SCALARS then value.length
      when :STR_TO_BYTES then value.b.freeze
      when :TO_S then display(value).freeze
      else raise ArgumentError, "unknown builtin opcode: #{opcode}"
      end
    end
  end
end

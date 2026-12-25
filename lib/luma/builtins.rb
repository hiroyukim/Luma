# frozen_string_literal: true

require_relative "byte_functions"

module Luma
  # 文字列とBytesの最小API(ADR 0012)と、値の表示変換。参照評価器とVMが同じ実装を使い、結果の一致を保つ。
  # 値の表現: StringはUTF-8の不変Ruby文字列、BytesはBINARY(ASCII-8BIT)の不変Ruby文字列。エンコーディングで区別するが、
  # 型の区別は型検査とVerifierが行う(実行時の値からは判定しない)。
  module Builtins
    # 組込み関数。paramsは引数の型、opcodeはVMの命令。名前は暫定(ADR 0012)。
    Spec = Struct.new(:params, :return_type, :opcode, keyword_init: true)

    # 型検査が Option[String] へ置き換える目印(利用者の型名とは衝突しない)。
    OPTION_OF_STRING = :option_of_string

    FUNCTIONS = {
      # UTF-8のバイト数。
      "bytesize" => Spec.new(params: [:String], return_type: :Int, opcode: :STR_BYTESIZE),
      # Unicodeスカラー値の数。結合文字や絵文字の列は表示上の1文字でも複数に数える。「文字数」とは呼ばない。
      "scalar_count" => Spec.new(params: [:String], return_type: :Int, opcode: :STR_SCALARS),
      # UTF-8のバイト列へ変換する。
      "to_bytes" => Spec.new(params: [:String], return_type: :Bytes, opcode: :STR_TO_BYTES),
      "byte_length" => Spec.new(params: [:Bytes], return_type: :Int, opcode: :BYTES_SIZE),
      # Bytes と String の組込み5つ(ADR 0057 決定1、ADR 0062)。範囲外・バイトの範囲違反はtrap、不正なUTF-8は None。
      "bytes_get" => Spec.new(params: %i[Bytes Int], return_type: :Int, opcode: :BYTES_GET),
      "bytes_slice" => Spec.new(params: %i[Bytes Int Int], return_type: :Bytes, opcode: :BYTES_SLICE),
      "bytes_concat" => Spec.new(params: %i[Bytes Bytes], return_type: :Bytes, opcode: :BYTES_CONCAT),
      "bytes_from_array" => Spec.new(params: [:"Array[Int]"], return_type: :Bytes, opcode: :BYTES_FROM_ARRAY),
      # 戻り型 Option[String] はその場で単相化する(型検査が :option_of_string を置き換える。Arrayの `pop` と同じ)。
      "string_from_utf8" => Spec.new(params: [:Bytes], return_type: OPTION_OF_STRING, opcode: :STR_FROM_BYTES),
      # Host経由の資源(ADR 0020、名前は暫定)。ハンドルはInt。閉じていないハンドルのcloseはtrap(LUMA-R005)。
      "open_resource" => Spec.new(params: [:String], return_type: :Int, opcode: :RES_OPEN),
      "close_resource" => Spec.new(params: [:Int], return_type: :Unit, opcode: :RES_CLOSE),
      # Bytesの各バイト(0〜255)を並べた配列。バイト列の走査(行数など)を対象言語で書くための最小のAPI(ADR 0025)。
      "byte_array" => Spec.new(params: [:Bytes], return_type: :"Array[Int]", opcode: :BYTES_TO_ARRAY),
      # Std::IO / Std::FS の土台(ADR 0025)。stdlib/ の中だけで使う想定の低水準API。名前は暫定。
      # 1行を標準出力へ書く(Host::Console)。
      "host_write_line" => Spec.new(params: [:String], return_type: :Unit, opcode: :HOST_WRITE),
      # UTF-8テキストを読む(Host::TextFiles)。正の札=成功、負の札=失敗。札で本文・メッセージを1回だけ取り出す。
      "host_read_text" => Spec.new(params: [:String], return_type: :Int, opcode: :HOST_READ),
      "host_take_text" => Spec.new(params: [:Int], return_type: :String, opcode: :HOST_TAKE),
      "host_error_message" => Spec.new(params: [:Int], return_type: :String, opcode: :HOST_ERROR),
      # 最小Host ABI(self_hosting.md 6節、ADR 0065・0066。名前は暫定)。0以上が成功、負が失敗で -r が種別コード。
      # mode は 0=読み、1=書き(作成して切詰め)、2=追記。メッセージとバイト列は取り出し関数で1回だけ取り出す。
      "host_open" => Spec.new(params: %i[String Int], return_type: :Int, opcode: :FD_OPEN),
      "host_read" => Spec.new(params: %i[Int Int], return_type: :Int, opcode: :FD_READ),
      "host_write" => Spec.new(params: %i[Int Bytes], return_type: :Int, opcode: :FD_WRITE),
      "host_close" => Spec.new(params: [:Int], return_type: :Int, opcode: :FD_CLOSE),
      "host_args" => Spec.new(params: [], return_type: :"Array[String]", opcode: :HOST_ARGS),
      "host_take_error_message" => Spec.new(params: [], return_type: :String, opcode: :HOST_TAKE_ERROR),
      "host_take_bytes" => Spec.new(params: [], return_type: :Bytes, opcode: :HOST_TAKE_BYTES)
    }.freeze

    # Hostの状態を使う組込み命令。純粋な `apply` ではなく、VMと評価器がHostの資源表へ渡す。
    HOST_OPCODES = %i[RES_OPEN RES_CLOSE].freeze

    # 入出力・テキストファイルの窓口(Host::Console / Host::TextFiles)を使う組込み命令(ADR 0025)。
    # 資源表と違い失敗してもtrapにならないので、窓口を渡して純粋な組込みと同じ形で適用する。
    STREAM_OPCODES = %i[HOST_WRITE HOST_READ HOST_TAKE HOST_ERROR].freeze

    # 複数の引数・Option を返す組込み命令(ByteFunctions)。1引数の `apply` ではなく、引数の列で適用する。
    BYTES_OPCODES = ByteFunctions::OPCODES

    # fd操作・引数・取り出し(Host::Fds、ADR 0066)。引数は0〜2個。引数の列で Host::Fds#call に渡す。
    FD_OPCODES = %i[FD_OPEN FD_READ FD_WRITE FD_CLOSE HOST_ARGS HOST_TAKE_ERROR HOST_TAKE_BYTES].freeze

    # 各命令が取るオペランド(値スタックから取り出す個数)。
    FD_ARITY = { FD_OPEN: 2, FD_READ: 2, FD_WRITE: 2, FD_CLOSE: 1, HOST_ARGS: 0,
                 HOST_TAKE_ERROR: 0, HOST_TAKE_BYTES: 0 }.freeze

    # VMのデータ命令として実行する組込み命令(TO_Sを含む)。
    VM_OPCODES = (%i[TO_S STR_BYTESIZE STR_SCALARS STR_TO_BYTES BYTES_SIZE BYTES_TO_ARRAY RES_OPEN RES_CLOSE] +
                  STREAM_OPCODES + BYTES_OPCODES + FD_OPCODES).freeze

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
      when Hash then "Map{#{value.map { |key, item| "#{show(key)} => #{show(item)}" }.join(', ')}}" # 挿入順(ADR 0061)
      when UNIT then "()"
      else value.to_s
      end
    end

    def concat(values) = values.join.freeze

    # 窓口を使う組込み命令(STREAM_OPCODES)を適用する。参照評価器とVMが同じ実装を使う。
    def apply_stream(opcode, value, console, text_files)
      case opcode
      when :HOST_WRITE then console.puts(value).then { UNIT }
      when :HOST_READ then text_files.read_text(value)
      when :HOST_TAKE then text_files.take_text(value)
      when :HOST_ERROR then text_files.error_message(value)
      else raise ArgumentError, "unknown host opcode: #{opcode}"
      end
    end

    # 引数1個の組込み命令を適用する。opcodeは固定表のもの。
    def apply(opcode, value)
      case opcode
      when :STR_BYTESIZE, :BYTES_SIZE then value.bytesize
      when :STR_SCALARS then value.length
      when :STR_TO_BYTES then value.b.freeze
      when :TO_S then display(value).freeze
      when :BYTES_TO_ARRAY then value.bytes
      else raise ArgumentError, "unknown builtin opcode: #{opcode}"
      end
    end
  end
end

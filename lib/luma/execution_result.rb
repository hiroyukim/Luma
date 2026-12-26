# frozen_string_literal: true

module Luma
  # 対象言語のUnit値。Rubyのnilは使わない(nilは「値が無い」の意味で混ざるため)。
  UNIT = :unit

  # 再帰の深さ上限(呼出しフレーム数。mainを含む)。ADR 0008-6の暫定値。評価器とVMで共有する。
  MAX_CALL_DEPTH = 1000

  # 実行結果。値とtrapを区別する。コンパイルエラー(CompileError)や実装バグ(Rubyの例外)とは別物。
  # stack_historyはVMだけが、record_history: true のときだけ埋める(各命令実行後の値スタックの写し。既定は空)。
  # exit_codeは `host_exit(code)` で終了したときだけ入る(ADR 0073)。値もtrapも無い、第三の終わり方。
  ExecutionResult = Struct.new(:value, :trap, :stack_history, :exit_code, keyword_init: true) do
    def initialize(value: nil, trap: nil, stack_history: [], exit_code: nil)
      super
      freeze
    end

    def trapped? = !trap.nil?

    def exited? = !exit_code.nil?
  end

  # `host_exit(code)` による、その場での終了(ADR 0073)。trapではない(Trapを継承しない)ので、deferを走らせる
  # 巻き戻しの対象にならない。呼出し境界(評価器とVMの入口)でExecutionResultへ変換する。
  class ProgramExit < StandardError
    attr_reader :code

    def initialize(code)
      @code = code
      super("host_exit(#{code})")
    end
  end

  # 実行時trapを表す内部用の中断。呼出し境界でExecutionResultへ変換する。
  class Trap < StandardError
    attr_reader :diagnostic

    def initialize(diagnostic)
      @diagnostic = diagnostic
      super(diagnostic.message)
    end

    def self.division_by_zero(span, operator)
      new(Diagnostic.new(code: "LUMA-R001", message: "division by zero (#{operator})", primary_span: span))
    end

    # 配列の添字(読み出しと set)が範囲外。位置は添字式または呼出し式全体(ADR 0017)。
    def self.index_out_of_range(span, index, length)
      new(Diagnostic.new(code: "LUMA-R003", message: "array index #{index} is out of range (length #{length})",
                         primary_span: span))
    end

    # `bytes_get`・`bytes_slice` の位置・長さが範囲外(ADR 0057・0062)。位置は呼出し式。
    def self.bytes_out_of_range(span, message)
      new(Diagnostic.new(code: "LUMA-R006", message: message, primary_span: span))
    end

    # `bytes_from_array` の要素が 0〜255 でない(ADR 0057・0062)。位置は呼出し式。
    def self.byte_value_out_of_range(span, value)
      new(Diagnostic.new(code: "LUMA-R007", message: "bytes_from_array element #{value} is not a byte (0..255)",
                         primary_span: span))
    end

    # 検証を通った列でも、別の変種の引数を読もうとした(ADR 0018)。コンパイラは出さない列を守るtrap。
    def self.variant_mismatch(span, expected, actual)
      new(Diagnostic.new(code: "LUMA-R004", message: "read of a field of #{expected} from a value of #{actual}",
                         primary_span: span))
    end

    # 資源のハンドルが開いていない(閉じ済み・未取得)のにcloseした(ADR 0020)。
    def self.invalid_resource(span, handle)
      new(Diagnostic.new(code: "LUMA-R005", message: "close of resource handle #{handle}, which is not open",
                         primary_span: span))
    end

    # `host_exit` の code が 0〜255 でない(ADR 0073)。位置は呼出し式。
    def self.exit_code_out_of_range(span, code)
      new(Diagnostic.new(code: "LUMA-R008", message: "host_exit code #{code} is out of range (0..255)",
                         primary_span: span))
    end

    # defer中の追加失敗 extra を、この失敗(元の失敗)へ付加した新しいTrapを返す(ADR 0020)。
    # 元の主診断は変えず、追加の失敗はcode・メッセージ・位置(バイト範囲)を notes に足す。extra自身のnotesも続ける。
    def attach(extra)
      other = extra.diagnostic
      where = other.primary_span ? " at [#{other.primary_span.start_byte},#{other.primary_span.end_byte})" : ""
      note = "a deferred block also failed: #{other.code}: #{other.message}#{where}"
      Trap.new(Diagnostic.new(code: diagnostic.code, severity: diagnostic.severity, message: diagnostic.message,
                              primary_span: diagnostic.primary_span,
                              notes: diagnostic.notes + [note] + other.notes))
    end

    # 再帰が上限に達した呼出し式のSpanで報告する(ADR 0008-6)。
    def self.stack_overflow(span)
      new(Diagnostic.new(code: "LUMA-R002", message: "stack overflow: call depth exceeds #{MAX_CALL_DEPTH}",
                         primary_span: span))
    end
  end
end

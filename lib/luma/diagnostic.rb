# frozen_string_literal: true

module Luma
  # 利用者入力の失敗を表す。安定したcodeとソース位置を持つ。
  Diagnostic = Struct.new(:code, :severity, :message, :primary_span, :notes, keyword_init: true) do
    def initialize(code:, message:, primary_span:, severity: :error, notes: [])
      super(code: code, severity: severity, message: message, primary_span: primary_span, notes: notes.freeze)
      freeze
    end

    # 付加された情報(defer中の追加失敗など)を1行ずつ。無ければ空文字列。
    def notes_text = notes.map { |note| "\n  note: #{note}" }.join

    def to_h
      {
        code: code, severity: severity.to_s, message: message,
        primary_span: primary_span&.to_h, notes: notes
      }
    end

    # 例: file.lm:1:3: error[LUMA-L001]: message
    def format(source)
      return "#{severity}[#{code}]: #{message}#{notes_text}" unless primary_span

      loc = source.location(primary_span.start_byte)
      "#{source.path}:#{loc.line}:#{loc.column}: #{severity}[#{code}]: #{message}#{notes_text}"
    end
  end

  # 中断用。M1以降で複数診断の収集へ拡張する余地を残す。
  class CompileError < StandardError
    attr_reader :diagnostic

    def initialize(diagnostic)
      @diagnostic = diagnostic
      super(diagnostic.message)
    end
  end
end

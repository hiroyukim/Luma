# frozen_string_literal: true

module Luma
  module Host
    # UTF-8テキストファイルの読込みの窓口(ADR 0025)。組込み `host_read_text` / `host_take_text` /
    # `host_error_message` がここを呼ぶ。ファイルは注入された Host::FileSystem#read だけで読む。
    #
    # 結果は「札(ticket)」で返す。成功は正の札(本文を保持し、`take_text` で1回だけ取り出す)、失敗は負の札
    # (メッセージを保持し、`error_message` で1回だけ取り出す)。組込み関数は Int/String だけを返せるので、
    # Result へ包む部分は対象言語(stdlib/fs.lm)が行う。失敗はtrapではなく値(CLAUDE.md第6節)。
    class TextFiles
      def initialize(file_system)
        @fs = file_system
        @next = 1
        @texts = {}
        @errors = {}
      end

      def read_text(path)
        text = @fs.read(path).dup.force_encoding(Encoding::UTF_8)
        return failure("cannot read #{path}: not valid UTF-8") unless text.valid_encoding?

        ticket = @next
        @next += 1
        @texts[ticket] = text.freeze
        ticket
      rescue SystemCallError => e
        failure("cannot read #{path}: #{system_message(e)}")
      end

      def take_text(ticket) = @texts.delete(ticket) || ""

      def error_message(ticket) = @errors.delete(ticket) || ""

      private

      # `No such file or directory` のようなOSのメッセージだけ(Rubyが足す ` @ rb_sysopen - path` は付けない)。
      def system_message(error) = error.errno ? SystemCallError.new(error.errno).message : error.class.name

      def failure(message)
        ticket = -@next
        @next += 1
        @errors[ticket] = message
        ticket
      end
    end
  end
end

# frozen_string_literal: true

require_relative "fd_errors"

module Luma
  module Host
    # 保留中の値(失敗のメッセージと読んだバイト列)と、失敗の値の作り方(ADR 0065 決定1、ADR 0066 判断1・2)。Host::Fds が取り込む。
    # 保留中の値は、取り出し関数で1回だけ渡し、取り出すと空に戻る。
    module FdPending
      private

      # 取り出す対象が無いときは空(trapにしない。ADR 0066 暫定判断)。
      def take_error_message
        message = @message
        @message = ""
        message
      end

      def take_bytes
        bytes = @bytes
        @bytes = "".b.freeze
        bytes
      end

      def failure(kind, message)
        @message = message.dup.force_encoding(Encoding::UTF_8).freeze
        -FdErrors::KIND_CODES.fetch(kind)
      end

      # fd操作(open/read/write/close)の開始で、取り出されなかった保留中の値を捨てる(ADR 0065 決定1)。
      def clear_pending
        @message = ""
        @bytes = "".b.freeze
      end
    end
  end
end

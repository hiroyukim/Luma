# frozen_string_literal: true

module Luma
  module Host
    # fd操作の失敗の種別コードと、OSのエラーからの対応(ADR 0065 決定1、ADR 0066)。Host::Fds が使う。
    module FdErrors
      # IoKind の順序(ADR 0056・0060)。Hostが返すのは 1・2・3・7・8 だけ。4・5・6 は Luma 側が作る。
      KIND_CODES = {
        not_found: 1, permission_denied: 2, invalid_input: 3, invalid_data: 4,
        unexpected_eof: 5, write_zero: 6, closed: 7, other: 8
      }.freeze
      ERRNO_KINDS = {
        Errno::ENOENT => :not_found, Errno::EACCES => :permission_denied, Errno::EPERM => :permission_denied,
        Errno::EROFS => :permission_denied, Errno::EISDIR => :invalid_input, Errno::ENOTDIR => :invalid_input,
        Errno::EINVAL => :invalid_input, Errno::ENAMETOOLONG => :invalid_input, Errno::ELOOP => :invalid_input
      }.freeze

      # OSのメッセージだけ(Rubyが足す ` @ rb_sysopen - path` は付けない)。C0 の読込み失敗(Cli)も使う(ADR 0073)。
      def self.system_message(error)
        error.respond_to?(:errno) && error.errno ? SystemCallError.new(error.errno).message : error.class.name
      end

      private

      def kind_of_errno(error) = ERRNO_KINDS.fetch(error.class, :other)

      # TextFiles と同じ。
      def system_message(error) = FdErrors.system_message(error)
    end
  end
end

# frozen_string_literal: true

module Luma
  module Host
    # ファイル等の外部資源の窓口(ADR 0020)。組込み `open_resource` / `close_resource` がここを呼ぶ。
    # この実装はメモリ上の偽I/Oで、OSの資源は開かない(実ファイルのHost APIは未対応)。テストはこれを注入して
    # 開閉の順序と漏れを観察する。ハンドルは1から振る整数。
    class Resources
      # opened: [ハンドル, 名前] の列、closed: closeに成功したハンドルを順に並べた列。
      attr_reader :opened, :closed

      # first は最初に振るハンドル。fdの台帳(Host::Fds)は、0・1・2 を標準入出力に空けて 3 から振る(ADR 0066)。
      def initialize(first: 1)
        @next = first
        @open = {}
        @opened = []
        @closed = []
      end

      def open(name)
        handle = @next
        @next += 1
        @open[handle] = name
        @opened << [handle, name]
        handle
      end

      def open?(handle) = @open.key?(handle)

      # 開いているハンドルを閉じる。開いていないハンドルは呼び出し側が先にopen?で確かめてtrapにする。
      def close(handle)
        @open.delete(handle)
        @closed << handle
      end

      def open_handles = @open.keys
    end
  end
end

# frozen_string_literal: true

module Luma
  module Host
    # Ruby標準のYJITを有効にする窓口(Issue #90、ADR 0125)。Ruby製VMの命令の繰り返しを速くするだけで、値・trace・
    # trap・バイトコード形式は変えない。YJITを持たないビルドでは何もしない(失敗にしない)。
    # runtimeは差し替え可能にして、テストが偽物で検査できるようにする。
    module Jit
      def self.default_runtime
        defined?(RubyVM::YJIT) ? RubyVM::YJIT : nil
      end

      # 結果は :enabled(今回有効にした)、:already(既に有効)、:unavailable(使えない)のいずれか。
      def self.activate(runtime = default_runtime)
        return :unavailable unless runtime.respond_to?(:enable) && runtime.respond_to?(:enabled?)
        return :already if runtime.enabled?

        runtime.enable
        :enabled
      end
    end
  end
end

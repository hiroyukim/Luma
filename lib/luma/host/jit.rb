# frozen_string_literal: true

module Luma
  module Host
    # Ruby標準のYJITを有効にする窓口(Issue #90、ADR 0125)。Ruby製VMの命令の繰り返しを速くするだけで、値・trace・
    # trap・バイトコード形式は変えない。YJITを持たないビルドでは何もしない(失敗にしない)。
    # 既定は無効。YJITの起動費用は短いプログラムでは全体を悪化させる(Issue #90追修正)ので、環境変数
    # LUMA_YJIT=1 のときだけ有効にする(長く動くプログラム向け)。runtimeとenvは差し替え可能にして、テストが偽物で検査できるようにする。
    module Jit
      def self.default_runtime
        defined?(RubyVM::YJIT) ? RubyVM::YJIT : nil
      end

      # 結果は :disabled(要求なし。既定)、:enabled(今回有効にした)、:already(既に有効)、:unavailable(使えない)のいずれか。
      def self.activate(runtime = default_runtime, env: ENV)
        return :disabled unless env["LUMA_YJIT"] == "1"
        return :unavailable unless runtime.respond_to?(:enable) && runtime.respond_to?(:enabled?)
        return :already if runtime.enabled?

        runtime.enable
        :enabled
      end
    end
  end
end

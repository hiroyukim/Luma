# frozen_string_literal: true

module Luma
  module Host
    # 単調時計の窓口。GCの停止時間の測定に使い、テストでは偽の時計に差し替える(壁時計は使わない)。
    class Clock
      def monotonic_ns = Process.clock_gettime(Process::CLOCK_MONOTONIC, :nanosecond)
    end
  end
end

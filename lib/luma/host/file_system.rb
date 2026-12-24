# frozen_string_literal: true

module Luma
  module Host
    # ファイル読込みの窓口。テストで差し替えられるようCLIへ注入する。
    class FileSystem
      # 本文はバイト列のまま読む。UTF-8検証は字句解析側で診断にする。
      def read(path)
        File.binread(path)
      end

      # 成果物(.lbc)の書出し。テストで差し替えられるようここを窓口にする。
      def write(path, content)
        File.binwrite(path, content)
      end
    end
  end
end

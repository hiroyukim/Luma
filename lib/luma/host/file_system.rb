# frozen_string_literal: true

module Luma
  module Host
    # ファイル読込みの窓口。テストで差し替えられるようCLIへ注入する。
    class FileSystem
      OPEN_MODES = { read: "rb", write: "wb", append: "ab" }.freeze

      # 本文はバイト列のまま読む。UTF-8検証は字句解析側で診断にする。
      def read(path)
        File.binread(path)
      end

      # fd操作(ADR 0066)用にファイルを開く。modeは :read・:write(作成して切詰め)・:append。常にバイナリ。
      # 失敗は SystemCallError のまま投げ、Host::Fds が種別コードへ対応づける。
      def open(path, mode)
        File.open(path, OPEN_MODES.fetch(mode))
      end

      # 成果物(.lbc)の書出し。テストで差し替えられるようここを窓口にする。
      def write(path, content)
        File.binwrite(path, content)
      end
    end
  end
end

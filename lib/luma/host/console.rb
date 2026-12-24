# frozen_string_literal: true

module Luma
  module Host
    # 標準出力の窓口(ADR 0025)。組込み `host_write_line` がここを呼ぶ。出力先のIOは注入でき、テストはStringIOを渡す。
    # 通常の出力だけを扱う(診断はCLIがstderrへ出す)。
    class Console
      def initialize(io = $stdout)
        @io = io
      end

      # 1行を書く。末尾の改行は常に足す(textが改行で終わっていても、そのまま1つ加える)。
      def puts(text)
        @io.write("#{text}\n")
      end
    end
  end
end

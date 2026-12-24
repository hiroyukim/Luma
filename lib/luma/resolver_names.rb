# frozen_string_literal: true

module Luma
  # Resolverが使う、修飾名の分解と短縮形(prelude)の解決(ADR 0023・0025)。
  module ResolverNames
    SEPARATOR = "::"
    DOT = "." # `Std::IO.puts` のように、名前空間つきモジュールの関数を呼ぶ区切り(ADR 0025)
    # 短縮形の呼出し `puts(x)` を、標準ライブラリの関数へ解決する表(設計書3.6節、ADR 0025)。そのモジュールが
    # 読み込まれていて、利用者のトップレベルに同名の関数が無く、ローカルに隠されていない場合だけ。
    PRELUDE_ALIASES = { "puts" => "Std::IO" }.freeze

    private

    def prelude_alias(name)
      home = PRELUDE_ALIASES[name]
      return name unless home && @modules.dig(home, name) && !@top_functions.include?(name)

      "#{home}#{SEPARATOR}#{name}"
    end

    # 最後の `::` または `.` で、モジュール名(`Std::IO`)と関数名に分ける。名前空間は1つの名前(ADR 0025)。
    def split_qualified(name)
      position = name.rindex(/::|\./)
      width = name[position] == DOT ? 1 : SEPARATOR.length
      [name[0...position], name[(position + width)..]]
    end
  end
end

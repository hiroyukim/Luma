# frozen_string_literal: true

module Luma
  # `tokens --json`・`ast --json` 用の最小のJSON整形器(ADR 0078 決定1)。
  # Ruby標準ライブラリの json の整形は、空の配列・オブジェクトの書式が版で違う(2.6.3は `[\n\n]`、3.3.2は `[]`)ので使わない。
  # 出力を版に依存させないことが、決定的な出力(self_hosting.md 3節)とC1との一致の前提になる。
  # 書式は JSON.pretty_generate と同じ(2スペース、`"key": value`、要素は1行に1つ)。ただし空は `[]`・`{}`。
  # 扱う値は、nil・true・false・Integer・String・Symbol(キーのみ)・Array・Hash だけ。ほかは拒否して成功を装わない。
  module JsonWriter
    INDENT = "  "
    ESCAPES = {
      '"' => '\\"', "\\" => "\\\\", "\b" => "\\b", "\f" => "\\f", "\n" => "\\n", "\r" => "\\r", "\t" => "\\t"
    }.freeze

    module_function

    # 値を整形した文字列。末尾に改行は付けない(呼出し側が puts で1つ付ける)。
    def pretty(value, depth = 0)
      case value
      when nil then "null"
      when true then "true"
      when false then "false"
      when Integer then value.to_s
      when String then quote(value)
      when Array then array(value, depth)
      when Hash then object(value, depth)
      else raise ArgumentError, "unsupported JSON value: #{value.class}"
      end
    end

    def array(items, depth)
      return "[]" if items.empty?

      inner = INDENT * (depth + 1)
      "[\n#{items.map { |v| "#{inner}#{pretty(v, depth + 1)}" }.join(",\n")}\n#{INDENT * depth}]"
    end

    def object(members, depth)
      return "{}" if members.empty?

      inner = INDENT * (depth + 1)
      body = members.map { |k, v| "#{inner}#{quote(key_string(k))}: #{pretty(v, depth + 1)}" }
      "{\n#{body.join(",\n")}\n#{INDENT * depth}}"
    end

    def key_string(key)
      case key
      when String, Symbol then key.to_s
      else raise ArgumentError, "unsupported JSON key: #{key.class}"
      end
    end

    # `"` `\` と U+0000..U+001F だけをエスケープする。`/`・U+007F・非ASCIIはそのまま(従来の出力と同じ)。
    def quote(text)
      text = text.encode(Encoding::UTF_8) unless text.encoding == Encoding::UTF_8
      raise ArgumentError, "invalid UTF-8 in JSON string" unless text.valid_encoding?

      escaped = text.gsub(/["\\\x00-\x1f]/) { |c| ESCAPES.fetch(c) { format("\\u%04x", c.ord) } }
      "\"#{escaped}\""
    end
  end
end

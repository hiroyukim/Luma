# frozen_string_literal: true

require "test_helper"
require "tmpdir"
require "fileutils"
require "json"
require "open3"

module LegacyJson
  module_function

  # json 2.6.x の pretty_generate と同じ書式の参照実装(2スペース、空配列は "[\n\n" + 字下げ + "]"、空オブジェクトは "{\n" + 字下げ + "}")。
  def pretty(val, depth = 0)
    ind = "  " * depth
    case val
    when Array
      return "[\n\n#{ind}]" if val.empty?

      "[\n#{val.map { |x| "#{ind}  #{pretty(x, depth + 1)}" }.join(",\n")}\n#{ind}]"
    when Hash
      return "{\n#{ind}}" if val.empty?

      "{\n#{val.map { |k, x| "#{ind}  #{JSON.generate(k)}: #{pretty(x, depth + 1)}" }.join(",\n")}\n#{ind}}"
    else
      JSON.generate(val)
    end
  end
end

# Issue #63(SH2)のテストで共有する補助。Ruby の値を Luma の Json 値を作るプログラムに変え、compiler/json.lm で整形させる。
# C0側の期待値(旧形式・新形式。ADR 0075)もここで作る。
module SH2JsonHelpers
  COMPILER_DIR = File.join(LumaTestHelper::ROOT, "compiler")

  # Luma 側の値を組み立てるプログラムの前置き。文字列はバイト列から作る(リテラルのエスケープ規則に依存しない)。
  PRELUDE = <<~LUMA
    require "json"
    require "std/bytes"
    require "std/io"

    def s(xs: Array[Int]): String
      case string_from_utf8(Std::Bytes.from_array(xs))
      in Some(t)
        t
      in None
        "INVALID"
      end
    end

    def no_json: Array[Json]
      xs: Array[Json] = []
      xs
    end

    def no_members: Array[JMember]
      xs: Array[JMember] = []
      xs
    end

    def m(k: String, v: Json): JMember
      JMember.new(key: k, value: v)
    end
  LUMA

  # ---- Ruby 値 -> Luma 式 ----
  def luma_str(str)
    str.empty? ? '""' : "s([#{str.bytes.join(', ')}])"
  end

  def luma_int(num)
    num.negative? ? "(0 - #{-num})" : num.to_s
  end

  def luma_json(val)
    case val
    when Array then luma_array(val)
    when Hash then luma_object(val)
    else luma_scalar(val)
    end
  end

  def luma_scalar(val)
    case val
    when nil then "JNull"
    when true, false then "JBool(#{val})"
    when Integer then "JInt(#{luma_int(val)})"
    when String then "JStr(#{luma_str(val)})"
    else raise "unsupported #{val.class}"
    end
  end

  def luma_array(val)
    val.empty? ? "JArr(no_json())" : "JArr([#{val.map { |x| luma_json(x) }.join(', ')}])"
  end

  def luma_object(val)
    return "JObj(no_members())" if val.empty?

    "JObj([#{val.map { |k, x| "m(#{luma_str(k)}, #{luma_json(x)})" }.join(', ')}])"
  end

  # style "default" は既定(ADR 0078。pretty(v)、空は `[]`・`{}`)、"compact"・"legacy" は引数付きの pretty_with。
  def pretty_call(idx, style)
    return "Luma::Json.pretty(v#{idx}())" if style == "default"

    "Luma::Json.pretty_with(v#{idx}(), #{style == 'compact'})"
  end

  # 値の一覧を1行ずつ(C0 の stdout.puts と同じ末尾改行)出すプログラムを作って実行し、stdout を返す。
  def run_luma_pretty(values, style)
    Dir.mktmpdir do |dir|
      Dir[File.join(COMPILER_DIR, "*.lm")].each { |p| FileUtils.cp(p, dir) unless File.basename(p) == "main.lm" }
      body = values.each_with_index.map { |v, i| "def v#{i}: Json\n  #{luma_json(v)}\nend\n" }.join("\n")
      calls = values.each_index.map { |i| "  puts(#{pretty_call(i, style)})" }.join("\n")
      File.write(File.join(dir, "main.lm"), <<~LUMA)
        #{PRELUDE}
        #{body}
        def main: Unit
        #{calls}
          ()
        end
      LUMA
      out, err, code = run_luma("run", File.join(dir, "main.lm"))
      assert_equal "", err
      assert_equal 0, code
      out.b
    end
  end

  # C0 の旧形式(json 2.6.x)。ライブラリ無しの ruby で別プロセス実行する。
  # Ruby 4.x 同梱の json は空コンテナを `[]`・`{}` と出す(旧形式を出す json が環境に無い)ので、その場合は
  # 旧形式の規則(空配列は `[\n\n]`、空オブジェクトは `{\n}`)を書いた参照実装 legacy_pretty で期待値を作る。
  def c0_legacy(values)
    script = "require 'json'; JSON.parse(STDIN.read).each { |v| puts JSON.pretty_generate(v) }"
    # bundle exec が入れる環境変数を外し、Ruby 同梱の json を確実に読ませる。
    env = { "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil, "BUNDLE_PATH" => nil, "GEM_HOME" => nil,
            "GEM_PATH" => nil }
    probe, = Open3.capture2(env, RbConfig.ruby, "--disable-gems", "-e",
                            "require 'json'; print JSON.pretty_generate([])")
    return values.map { |v| "#{LegacyJson.pretty(v)}\n" }.join.b unless probe == "[\n\n]"

    out, err, st = Open3.capture3(env, RbConfig.ruby, "--disable-gems", "-e", script, stdin_data: JSON.generate(values))
    assert_equal "", err
    assert st.success?
    out.b
  end

  def c0_compact(values)
    values.map { |v| "#{JSON.pretty_generate(v)}\n" }.join.b
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"

# 仕様: docs/spec/compiler_blueprint.md 5節末尾(非互換バージョンと不正入力の拒否)、
# 読込み後は必ずVerifierを通す(Issue #24、ADR 0015)。
class LbcRejectionTest < Minitest::Test
  include LbcHelpers

  # 5節末尾: 非互換バージョンの拒否(LUMA-B003)。
  def test_missing_format_version_is_rejected
    doc = JSON.parse(lbc_of("1")[2]).tap { |d| d.delete("format_version") }
    diag = load_error(JSON.generate(doc))
    assert_equal "LUMA-B002", diag.code
    assert_nil diag.primary_span
  end

  def test_incompatible_versions_are_rejected
    [0, 2, 99, -1].each do |version|
      doc = JSON.parse(lbc_of("1")[2]).merge("format_version" => version)
      assert_equal "LUMA-B003", load_error(JSON.generate(doc)).code, "version #{version}"
    end
  end

  def test_non_integer_versions_are_rejected
    ["1", 1.0, nil, true, [1]].each do |version|
      doc = JSON.parse(lbc_of("1")[2]).merge("format_version" => version)
      assert_equal "LUMA-B002", load_error(JSON.generate(doc)).code, "version #{version.inspect}"
    end
  end

  def test_wrong_format_marker_is_rejected
    doc = JSON.parse(lbc_of("1")[2]).merge("format" => "other")
    assert_equal "LUMA-B002", load_error(JSON.generate(doc)).code
  end

  # 5節末尾: 不正入力の拒否。JSONでないもの(LUMA-B001)。
  def test_malformed_json_is_rejected
    ["", "{", "not json", "[1,2", "\xFF\xFE".b, "{\"a\":NaN}"].each do |text|
      assert_equal "LUMA-B001", load_error(text).code, text.inspect
    end
  end

  def test_non_object_top_level_is_rejected
    ["[]", "1", "null", "\"x\""].each do |text|
      assert_equal "LUMA-B002", load_error(text).code, text
    end
  end

  def test_deeply_nested_json_is_rejected_not_crashed
    assert_equal "LUMA-B001", load_error(("[" * 5000) + ("]" * 5000)).code
  end

  # 形の不正(LUMA-B004)。
  LbcHelpers::MUTATIONS.each do |label, mutate|
    define_method("test_malformed_#{label.tr(' ', '_')}_is_rejected") do
      doc = JSON.parse(lbc_of(PROGRAMS[:structs])[2])
      mutate.call(doc)
      assert_equal "LUMA-B004", load_error(JSON.generate(doc)).code, label
    end
  end

  # 5節: 読込み後は必ずVerifierを通す。形は正しいが意味が不正なものはLUMA-V0xxで拒否する。
  def test_loaded_program_is_always_verified
    doc = JSON.parse(lbc_of("1 + 2")[2])
    doc["instructions"][0]["operand"] = 99 # 定数表の範囲外
    diag = load_error(JSON.generate(doc))
    assert_equal "LUMA-V002", diag.code
    assert_equal 0, diag.primary_span.start_byte
  end

  def test_unknown_opcode_is_rejected_by_verifier
    doc = JSON.parse(lbc_of("1 + 2")[2])
    doc["instructions"][0]["op"] = "FROBNICATE"
    assert_match(/\ALUMA-V/, load_error(JSON.generate(doc)).code)
  end

  def test_stack_underflow_is_rejected_by_verifier
    doc = JSON.parse(lbc_of("1 + 2")[2])
    doc["instructions"].delete_at(0) # 先頭のCONSTを消すと ADD が空のスタックを読む
    assert_equal "LUMA-V003", load_error(JSON.generate(doc)).code
  end

  # 5節: 読み込んだ不正なバイトコードは実行されない(安定した形: 例外ではなくCompileError)。
  def test_random_mutations_never_crash
    json = lbc_of(PROGRAMS[:structs])[2]
    rng = Random.new(42)
    200.times do
      doc = JSON.parse(json)
      mutate_randomly(doc, rng)
      begin
        loaded, = Luma::Bytecode::Serializer.load(JSON.generate(doc))
        Luma::VM.new.run(loaded) # 検証を通ったものはVMで実行できる
      rescue Luma::CompileError => e
        assert_match(/\ALUMA-[BV]\d{3}\z/, e.diagnostic.code)
      end
    end
  end

  def mutate_randomly(doc, rng)
    ins = doc["instructions"].sample(random: rng)
    case rng.rand(4)
    when 0 then ins["operand"] = rng.rand(-3..40)
    when 1 then ins["op"] = Luma::Bytecode::Verifier::Structure::SHAPES.keys.sample(random: rng).to_s
    when 2 then doc["functions"].sample(random: rng)["entry"] = rng.rand(-2..60)
    else doc["constants"].sample(random: rng)["value"] = [rng.rand(10), true, "x"].sample(random: rng)
    end
  end
end

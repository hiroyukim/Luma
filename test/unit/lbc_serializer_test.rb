# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"
require "tmpdir"

# 仕様: docs/spec/compiler_blueprint.md 5節末尾(.lbc: format_version必須、任意精度整数は10進文字列、
# Marshal不使用、非互換バージョン拒否)、ADR 0015。
class LbcSerializerTest < Minitest::Test
  include LbcHelpers

  # 5節末尾: ラウンドトリップ。全プログラムで命令・定数・Span・関数表・構造体表が一致する。
  PROGRAMS.each do |name, text|
    define_method("test_roundtrip_#{name}") do
      program, src, json = lbc_of(text)
      loaded, loaded_source = Luma::Bytecode::Serializer.load(json)
      assert same_program?(program, loaded), "program differs for #{name}"
      assert_equal src.path, loaded_source.path
      assert_equal src.text, loaded_source.text
    end
  end

  # 5節末尾: 全命令種別をカバーする(現行SHAPESの全opcode)。
  def test_programs_cover_every_opcode
    used = PROGRAMS.values.flat_map { |t| compile(t).instructions.map(&:opcode) }.uniq
    assert_equal Luma::Bytecode::Verifier::Structure::SHAPES.keys.sort, used.sort
  end

  # 5節末尾: 出力は決定的で、書き直しても同一。
  def test_dump_is_deterministic_and_stable_under_reload
    program, src, json = lbc_of(PROGRAMS[:structs])
    assert_equal json, Luma::Bytecode::Serializer.dump(program, source: src)
    reloaded, = Luma::Bytecode::Serializer.load(json)
    assert_equal json, Luma::Bytecode::Serializer.dump(reloaded, source: src)
  end

  # 5節末尾: format_versionが必須。出力に含まれる。
  def test_output_has_format_version
    doc = JSON.parse(lbc_of("1 + 2")[2])
    assert_equal 1, doc["format_version"]
    assert_equal "luma-bytecode", doc["format"]
  end

  # 5節末尾: 任意精度整数は10進文字列(JSONの数値にしない)。
  def test_big_integer_constant_is_decimal_string
    json = lbc_of("123456789012345678901234567890 * 2")[2]
    consts = JSON.parse(json)["constants"]
    assert_includes consts, { "type" => "int", "value" => "123456789012345678901234567890" }
    loaded, = Luma::Bytecode::Serializer.load(json)
    assert_equal 246_913_578_024_691_357_802_469_135_780, Luma::VM.new.run(loaded).value
    assert_includes loaded.constants, 123_456_789_012_345_678_901_234_567_890
  end

  def test_negative_and_zero_integers_roundtrip
    program = Luma::Bytecode::Program.new(
      instructions: [Luma::Bytecode::Instruction.new(opcode: :CONST, operand: 0),
                     Luma::Bytecode::Instruction.new(opcode: :HALT)],
      constants: [-(2**80)], spans: [nil, nil]
    )
    loaded, = Luma::Bytecode::Serializer.load(Luma::Bytecode::Serializer.dump(program))
    assert_equal [-(2**80)], loaded.constants
    assert same_program?(program, loaded)
  end

  # 5節末尾: Ruby Marshalを使わない。
  def test_no_marshal_in_sources
    files = Dir[File.join(LumaTestHelper::ROOT, "lib/**/*.rb")]
    refute(files.any? { |f| File.read(f).match?(/Marshal\.|YAML\.|Psych\./) })
  end

  # 差分: 直接実行(run)とbuild→load経由の結果(値・trap)が一致する。
  PROGRAMS.each do |name, text|
    define_method("test_differential_#{name}") do
      direct = Luma::VM.new(record_history: true).run(compile(text))
      loaded, = Luma::Bytecode::Serializer.load(lbc_of(text)[2])
      via = Luma::VM.new(record_history: true).run(loaded)
      assert_equal [direct.value, direct.trap&.to_h], [via.value, via.trap&.to_h]
      assert_equal direct.stack_history, via.stack_history
    end
  end

  def test_differential_against_reference_evaluator
    ast = parse(PROGRAMS[:structs])
    reference = Luma::Evaluator.new.evaluate(ast)
    loaded, = Luma::Bytecode::Serializer.load(lbc_of(PROGRAMS[:structs])[2])
    assert_equal reference.value, Luma::VM.new.run(loaded).value
  end

  # ソースを埋め込まない場合も読み込める。
  def test_source_is_optional
    program = compile("1 + 2")
    loaded, loaded_source = Luma::Bytecode::Serializer.load(Luma::Bytecode::Serializer.dump(program))
    assert_nil loaded_source
    assert_equal 3, Luma::VM.new.run(loaded).value
  end

  # 逆アセンブル: 命令番号・opcode・オペランド・表を人が読める形で出す。
  def test_disassembly_lists_tables_and_instructions
    program, src, = lbc_of(PROGRAMS[:structs])
    text = Luma::Bytecode::Disassembler.new.disassemble(program, source: src)
    assert_includes text, "format_version 1"
    assert_includes text, "struct User(name: String, age: Int)"
    assert_includes text, "function older(User): User"
    assert_match(/^\s*0000 CALL 1,0/, text)
    assert_includes text, "NEW_STRUCT"
    assert_includes text, "GET_FIELD"
    assert_includes text, "constant 0:"
  end
end

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "lbc_helpers"

# Issue #16: .lbc の列挙型表(ADR 0015の互換追加、ADR 0018)。形の不正はLUMA-B004、意味の不正はVerifier。
class EnumLbcM6Test < Minitest::Test
  include LbcHelpers

  def document = JSON.parse(lbc_of(PROGRAMS[:enums])[2])

  def load_doc(doc) = load_error(JSON.generate(doc))

  def test_enum_table_round_trips_with_names_and_payload_types
    doc = document
    assert_equal "Shape", doc["enums"][0]["name"]
    assert_equal([{ "name" => "Rect", "fields" => %w[Int Int] }], doc["enums"][0]["variants"].select do |v|
      v["name"] == "Rect"
    end)
    assert_equal ["Cons"], doc["enums"][1]["variants"].map { |v| v["name"] }.grep(/Cons/)
    assert_equal %w[Int List], doc["enums"][1]["variants"].last["fields"]
  end

  def test_document_without_enums_key_loads_as_an_empty_table
    doc = JSON.parse(lbc_of("1 + 2")[2])
    doc.delete("enums")
    program, = Luma::Bytecode::Serializer.load(JSON.generate(doc))
    assert_empty program.enums
  end

  def test_three_integer_operands_are_accepted_but_other_shapes_are_not
    doc = document
    index = doc["instructions"].index { |i| i["op"] == "GET_VARIANT_FIELD" }
    assert_equal 3, doc["instructions"][index]["operand"].length
    doc["instructions"][index]["operand"] = [0, 0, 0, 0]
    assert_equal "LUMA-B004", load_doc(doc).code
  end

  MUTATIONS = {
    "enums not array" => ->(d) { d["enums"] = {} },
    "enum not object" => ->(d) { d["enums"][0] = 1 },
    "name not string" => ->(d) { d["enums"][0]["name"] = 1 },
    "variants not array" => ->(d) { d["enums"][0]["variants"] = "x" },
    "variant not object" => ->(d) { d["enums"][0]["variants"][0] = [] },
    "variant name not string" => ->(d) { d["enums"][0]["variants"][0]["name"] = nil },
    "fields not strings" => ->(d) { d["enums"][0]["variants"][0]["fields"] = [1] },
    "field type not identifier" => ->(d) { d["enums"][0]["variants"][0]["fields"] = ["a b"] }
  }.freeze

  MUTATIONS.each do |name, mutate|
    define_method("test_malformed_enum_table_is_b004_#{name.tr(' ', '_')}") do
      doc = document
      mutate.call(doc)
      assert_equal "LUMA-B004", load_doc(doc).code
    end
  end

  def test_semantic_enum_errors_reach_the_verifier
    doc = document
    doc["enums"][0]["variants"][0]["fields"] = ["Nope"]
    assert_equal "LUMA-V015", load_doc(doc).code
  end
end

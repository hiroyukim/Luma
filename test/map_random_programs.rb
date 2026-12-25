# frozen_string_literal: true

require "map_programs"

# 固定seedの乱数で set/remove/get/has/len の列を作る。期待値は、Rubyの Hash(挿入順を保つ)を模型にして、
# Luma側と同じ畳み込みで計算する。根拠: ADR 0058 決定2(挿入順、削除→再挿入は末尾)、ADR 0061。
class MapRandomPrograms
  MODULUS = 1_000_003

  def self.build(seed, key_type: :int, steps: 60) = new(seed, key_type, steps).build

  def initialize(seed, key_type, steps)
    @rng = Random.new(seed)
    @int = key_type == :int
    @steps = steps
    @model = {}
    @acc = 0
    @lines = ["m = Map[#{@int ? 'Int' : 'String'}, Int]()", "acc = 0"]
  end

  # [ソース, 期待値]
  def build
    @steps.times { step }
    fold
    [MapPrograms.source("#{@lines.join("\n")}\n"), @acc]
  end

  private

  def step
    idx = @rng.rand(8)
    case @rng.rand(5)
    when 0 then op_set(idx)
    when 1 then op_remove(idx)
    when 2 then op_get(idx)
    when 3 then op_has(idx)
    else op_len
    end
  end

  def key_text(idx) = @int ? idx.to_s : "label(#{idx})"

  def model_key(idx) = @int ? idx : "k#{idx}"

  def update(multiplier, addend) = @acc = ((@acc * multiplier) + addend) % MODULUS

  def op_set(idx)
    value = @rng.rand(100)
    @lines << "m.set(#{key_text(idx)}, #{value})"
    @model[model_key(idx)] = value
  end

  def op_remove(idx)
    @lines << "acc = (acc * 3 + b2i(m.remove(#{key_text(idx)}))) % #{MODULUS}"
    update(3, @model.delete(model_key(idx)).nil? ? 0 : 1)
  end

  def op_get(idx)
    @lines << "acc = (acc * 5 + #{@int ? 'get_or' : 'get_s'}(m, #{key_text(idx)}, 7)) % #{MODULUS}"
    update(5, @model.fetch(model_key(idx), 7))
  end

  def op_has(idx)
    @lines << "acc = (acc * 11 + b2i(m.has(#{key_text(idx)}))) % #{MODULUS}"
    update(11, @model.key?(model_key(idx)) ? 1 : 0)
  end

  def op_len
    @lines << "acc = (acc * 13 + m.len()) % #{MODULUS}"
    update(13, @model.length)
  end

  # 最後に、キーを挿入順に畳み込む。順序が違えば値が変わる。
  def fold
    weight = @int ? "ks[i]" : "bytesize(ks[i])"
    getter = @int ? "get_or" : "get_s"
    body = "  acc = (acc * 31 + #{weight} * 101 + #{getter}(m, ks[i], 0)) % #{MODULUS}"
    @lines.push("ks = m.keys()", "i = 0", "while i < ks.len()", body, "  i = i + 1", "end", "acc")
    @model.each { |key, value| update(31, ((@int ? key : key.bytesize) * 101) + value) }
  end
end

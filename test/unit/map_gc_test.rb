# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "map_helpers"

# Issue #52 受け入れ条件: 自作ヒープの種別 :map、GC(キーの文字列だけが参照元の場合を含む)、--gc-stress。
# 根拠: ADR 0058 決定2(ヒープとGC)、ADR 0014・0017、ADR 0061。
class MapGcTest < Minitest::Test
  include MapHelpers

  # --- GC(ADR 0014・0017。キーの文字列と値のObjRefがマークされる) ---
  KEY_ONLY = <<~LUMA
    def fill(m: Map[String, Int]): Unit
      i = 0
      while i < 20
        m.set(label(i), i)
        i = i + 1
      end
    end
    def churn(n: Int): Int
      j = 0
      while j < n
        junk = [j, j]
        j = j + 1
      end
      j
    end
    def main: Int
      m = Map[String, Int]()
      fill(m)
      churn(50)
      ks = m.keys()
      total = 0
      i = 0
      while i < ks.len()
        total = total + get_s(m, ks[i], 0)
        i = i + 1
      end
      total + m.len() * 1000
    end
  LUMA

  def test_gc_stress_keeps_key_strings_that_only_the_map_references
    text = "#{MapPrograms::PRELUDE}#{KEY_ONLY}"
    all_three(text).each { |result| assert_equal 20_190, result.value }
  end

  STRING_VALUES = <<~'LUMA'
    def fill(m: Map[Int, String]): Unit
      i = 0
      while i < 10
        m.set(i, "v#{i}")
        i = i + 1
      end
    end
    def main: Int
      m = Map[Int, String]()
      fill(m)
      junk = [1, 2, 3]
      junk.push(4)
      case m.get(7)
      in Some(s)
        bytesize(s) * 10 + m.len()
      in None
        -1
      end
    end
  LUMA

  def test_gc_stress_keeps_string_values_only_the_map_references
    all_three(STRING_VALUES).each { |result| assert_equal 30, result.value }
  end

  def test_stress_run_collects_and_reclaims_around_maps
    program = compile("#{MapPrograms::PRELUDE}#{KEY_ONLY}")
    vm = Luma::VM.new(heap: Luma::Heap.new(stress: true))
    assert_equal 20_190, vm.run(program).value
    assert_operator vm.heap.stats.collections, :>, 40
    assert_operator vm.heap.stats.reclaimed, :>, 30
  end
end

# frozen_string_literal: true

module Luma
  # HIR・MIRが使う明示的なID(設計書4・6節、Issue #26)。名前の文字列やRubyのオブジェクト同一性ではなく、
  # 別々のクラスの添字で識別する。クラスが違えば、同じ添字でも等しくならない(SymbolIdとValueIdを取り違えられない)。
  # 表示用の接頭辞は観察出力(luma hir / luma ir)と共通: s=Symbol、t=Type、v=Value、bb=Block。
  SymbolId = Data.define(:index) do
    def to_s = "s#{index}"
  end

  TypeId = Data.define(:index) do
    def to_s = "t#{index}"
  end

  ValueId = Data.define(:index) do
    def to_s = "v#{index}"
  end

  BlockId = Data.define(:index) do
    def to_s = "bb#{index}"
  end
end

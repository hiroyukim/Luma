# frozen_string_literal: true

require "require_programs"
require "m8_helpers"

# module/require のMIR化(Issue #43、ADR 0047)のテストで共有する複数ファイルのプログラムと補助。
# 読込み済みの1つのProgram(Loaderの結果)から、HIR・MIR・各実行経路へ進める。
module M8ModulePrograms
  include RequirePrograms
  include M8Helpers

  # lib/geo.lm はmoduleを2つ持ち、構造体・列挙型・配列も使う。除数0の関数 Geo::ratio でtrapを起こせる。
  GEO = <<~LUMA
    struct Pt
      x: Int
      y: Int
    end

    module Geo
      def sum(p: Pt): Int
        p.x + p.y
      end

      def ratio(a: Int, b: Int): Int
        a / b
      end

      def total(xs: Array[Int]): Int
        i = 0
        s = 0
        while i < 3
          s = s + xs[i]
          i = i + 1
        end
        s
      end
    end
  LUMA

  GEO_MAIN = <<~LUMA
    require "lib/geo"
    require "util/math"

    def main: Int
      Geo::sum(Pt.new(x: 3, y: 4)) + Math::square(5) + Geo::total([1, 2, 3])
    end
  LUMA
  GEO_VALUE = 7 + 25 + 6

  TRAP_MAIN = <<~LUMA
    require "lib/geo"

    def main: Int
      Geo::ratio(1, 0)
    end
  LUMA

  def geo_files = standard_files("/proj/lib/geo.lm" => GEO)

  def loaded(text = GEO_MAIN, files = geo_files) = load_files(files, text)

  def typed_of(result) = Luma::TypeChecker.new.check(result.program)

  def hir_of(result) = Luma::HIR::Lowering.new.lower(typed_of(result))

  def mir_of(result) = Luma::MIR::Lowering.new.lower(hir_of(result))

  # 参照評価器・非最適化VM・MIRインタプリタ・SSA/最適化後(VMとインタプリタ)の結果を [名前, 値, trap] で返す。
  def all_routes(result)
    mir = mir_of(result)
    ssa = Luma::MIR::SSABuilder.new.build(mir)
    opt = Luma::MIR::Optimizer.new.optimize(ssa).program
    {
      reference: Luma::Evaluator.new.evaluate(result.program),
      ast_vm: Luma::VM.new.run(Luma::Compiler.new.compile(typed_of(result))),
      mir_vm: run_vm_of(mir), mir_interp: run_interp_of(mir),
      opt_vm: run_vm_of(opt), opt_interp: run_interp_of(opt)
    }
  end
end

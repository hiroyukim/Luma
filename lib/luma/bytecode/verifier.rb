# frozen_string_literal: true

require_relative "program"
require_relative "verifier/structure"
require_relative "verifier/flow"

module Luma
  module Bytecode
    # 実行前のバイトコード検証(設計書5節、ADR 0004・0011)。
    # 1. 構造検査(Structure): 関数表、未知opcode、オペランドの形と範囲、分岐先が同じ関数内であること。
    # 2. 流れ検査(Flow): コード領域ごとに、到達可能な命令を前向きに解析する。値スタックの高さと型、
    #    ローカルの初期化(分岐合流は共通部分)、CALLの引数、RETURN/HALTの値を検査する。
    #    到達不能な命令は構造検査だけを受ける。無限ループは不正としない。
    # 成功すると同じProgramを返し、失敗すると最初の違反をCompileError(安定code LUMA-V0xx)で中断する。
    class Verifier
      def verify(program)
        regions = Structure.new(program).check
        regions.each { |region| Flow.new(program, region).check }
        program
      end
    end
  end
end

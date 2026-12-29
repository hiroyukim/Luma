# frozen_string_literal: true

require "test_helper"
require "digest"
require "stringio"
require "json"

# VM の命令ディスパッチの高速化(Issue #90 段階2、ADR 0125)が、意味・バイトコード形式・trace・履歴・trap を
# 変えないことの検査。根拠: Issue #90 の受け入れ条件(段階2は「意味とバイトコード形式を変えない」)、CLAUDE.md 7節
# (非最適化と最適化の値とtrapの一致)。
#
# このファイルのうち、ゴールデン(trace・履歴・値・trapの要約)と命令の網羅は、高速化の前の lib でも通る
# (最初から通る。高速化が出力を変えていないことを固定するためのもの)。ドキュメントの検査は adr_vm_perf_docs_test.rb。
class VMDispatchTest < Minitest::Test
  include LumaTestHelper

  # 高速化の前の lib(コミット 7a97119)で取った、trace全行+最終値+値スタック履歴+trap の SHA-256 の先頭16桁。
  GOLDEN = {
    "arithmetic" => "107862c6ab832d9b", "arrays" => "b05f409d4f2207a4", "blocks" => "f831bb9df64e1226",
    "defer" => "3062d48acbecc2d6", "enums" => "df98a9de19758f85", "functions" => "a473500e59d34ccb",
    "generics" => "1671194a54de38ca", "interfaces" => "fba5a496fe4a5ff1", "strings" => "4882db73b4b51db7",
    "structs" => "f52ee8480cc2a3f2", "result" => "c698e3efff92fa39", "opt" => "75bcf6a2faaae10a",
    "modules" => "19fead3848226bd8"
  }.freeze

  TRAPS = {
    "div_zero" => ["def main: Int\n  1 / (2 - 2)\nend\n", "LUMA-R001"],
    "oob" => ["def main: Int\n  xs = [1, 2]\n  xs[5]\nend\n", "LUMA-R003"]
  }.freeze

  def run_traced(text, name)
    src = Luma::SourceFile.new(path: "#{name}.lm", text: text)
    ast = Luma::Loader.new(file_system: Luma::Host::FileSystem.new).load(src).program
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(ast))
    io = StringIO.new
    result = Luma::VM.new(trace: io, record_history: true).run(program)
    [io.string, result]
  end

  def digest(trace, result)
    Digest::SHA256.hexdigest(trace + result.value.inspect + result.stack_history.inspect + result.trap.inspect)[0, 16]
  end

  # 仕様: ADR 0053(履歴)・trace の形式(VM の trace 行)。高速化の前後で、全行が同じ。
  def test_trace_history_and_value_are_unchanged_for_examples
    GOLDEN.each do |name, expected|
      trace, result = run_traced(File.read(File.join(ROOT, "examples", "#{name}.lm")), name)
      assert_equal expected, digest(trace, result), "#{name}: trace・履歴・値のいずれかが変わった"
    end
  end

  # 仕様: ADR 0008(trap は LUMA-R001 など。Span を保つ)。trap の code と Span が変わらない。
  def test_traps_keep_code_and_span
    TRAPS.each do |name, (text, code)|
      _trace, result = run_traced(text, name)
      assert_equal code, result.trap.code, name
      refute_nil result.trap.primary_span, name
    end
  end

  # 仕様: ADR 0008・Verifier(全 opcode が VM の経路を持つ)。Verifier が知る全 opcode は、制御・HALT・DEFER_END(deferの本体の終端)・データのいずれかで
  # 処理され、データ命令は「unknown opcode」にならない(operand は不正でよい。別の例外は経路がある証拠)。
  def test_every_verifier_opcode_has_a_vm_route
    vm = Luma::VM.new
    vm.instance_variable_set(:@stack, [])
    vm.instance_variable_set(:@frames, [Luma::VM::Frame.new(nil, [], nil, 0)])
    fields = %i[constants spans functions enums structs instructions]
    program = Struct.new(*fields).new([], [nil] * 4, [], [], [], [])
    opcodes = Luma::Bytecode::Verifier::Structure::SHAPES.keys - %i[HALT DEFER_END]
    refute_empty opcodes
    (opcodes - Luma::VM::CONTROL).each do |opcode|
      ins = Luma::Bytecode::Instruction.new(opcode: opcode, operand: nil)
      begin
        vm.send(:data, program, ins, 0)
      rescue StandardError => e
        refute_match(/unknown opcode/, e.message, "#{opcode} が VM のデータ命令の経路に無い")
      end
    end
  end

  def test_unknown_opcode_is_still_rejected_by_the_data_route
    vm = Luma::VM.new
    ins = Luma::Bytecode::Instruction.new(opcode: :NO_SUCH_OPCODE)
    program = Struct.new(:constants, :spans).new([], [])
    assert_raises(ArgumentError) { vm.send(:data, program, ins, 0) }
  end

  # 仕様: Issue #90 段階1(測定の道具)。命令数は、プログラムとコード生成だけで決まり、VM の高速化では変わらない。
  # これは bench/vm_bench.rb が最初から通る(測定の道具の追加だけで、先に実装済み)。
  def test_vm_bench_reports_fixed_instruction_count
    out, err, code = run_ruby("bench/vm_bench.rb", "--runs", "1", "--json", "--only", "fib.lm")
    assert_equal 0, code, err
    data = JSON.parse(out)
    assert_equal ["fib.lm"], data.keys
    assert_equal 371_921, data["fib.lm"]["instructions"]
    assert_operator data["fib.lm"]["seconds"], :>, 0
  end

  def test_vm_bench_workloads_exist
    paths = Dir[File.join(ROOT, "bench/workloads/*.lm"), File.join(ROOT, "bench/vm_workloads/*.lm")]
    names = paths.map { |f| File.basename(f) }
    assert_equal %w[array_struct.lm fib.lm loop.lm], names.sort
  end

  def run_ruby(script, *)
    out, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{File.join(ROOT, 'lib')}",
                                      File.join(ROOT, script), *, chdir: ROOT)
    [out, err, status.exitstatus]
  end
end

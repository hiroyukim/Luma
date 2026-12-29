# frozen_string_literal: true

require "stringio"
require "tmpdir"
require "fileutils"

# Issue #104: C1 の時間・メモリの増え方を、決定的な指標(命令数・文字列の確保バイト数・確保回数)で検査する補助。
# 壁時計・RSS には頼らない(機体・他の負荷で変わる)。VM・Heap を継承して数えるだけで、lib/ は変えない。
module C1ScaleHelpers
  # 確保した String/Bytes のバイト数の合計(回収の前後によらない累計)と確保回数。
  # 文字列を1文字ずつ作り直す書き方(二乗の確保)は、確保回数ではなくこの累計に出る。
  class CountingHeap < Luma::Heap
    attr_reader :string_bytes

    def initialize(**)
      super
      @string_bytes = 0
    end

    def allocate(kind, payload: nil, fields: [])
      @string_bytes += payload.bytesize if %i[string bytes].include?(kind) && payload
      super
    end
  end

  class CountingVM < Luma::VM
    attr_reader :instructions

    def step(program, index)
      @instructions = (@instructions || 0) + 1
      super
    end
  end

  Measurement = Struct.new(:stdout, :stderr, :exit_code, :trap, :instructions, :string_bytes, :allocations,
                           keyword_init: true)

  module_function

  # .lbc を実行して(引数は host_args)、決定的な指標を返す。毎回新しい VM・Heap。
  def run_lbc(lbc_path, args)
    program, = Luma::Bytecode::Serializer.decode(File.read(lbc_path))
    heap = CountingHeap.new
    out = StringIO.new
    err = StringIO.new
    vm = CountingVM.new(heap: heap, fds: Luma::Host::Fds.new(stdout: out, stderr: err, args: args))
    result = vm.run(program)
    Measurement.new(stdout: out.string, stderr: err.string, exit_code: result.exit_code, trap: result.trap,
                    instructions: vm.instructions.to_i, string_bytes: heap.string_bytes,
                    allocations: heap.stats.allocations)
  end

  # C0 の `build` を同じプロセスで動かす。成功なら true。
  def c0_build(source_path, out_path)
    stdout = StringIO.new
    stderr = StringIO.new
    status = Luma::CLI.new(["build", source_path, "-o", out_path], stdout: stdout, stderr: stderr,
                                                                   stdin: StringIO.new).run
    raise "C0 build failed: #{stderr.string}" unless status.zero?

    out_path
  end
end

# frozen_string_literal: true

require_relative "resources"
require_relative "fd_errors"

module Luma
  module Host
    # ファイル記述子(fd)の窓口(docs/spec/self_hosting.md 6節、ADR 0065 決定1・2、ADR 0066)。組込み `host_open` /
    # `host_read` / `host_write` / `host_close` / `host_args` / `host_take_error_message` / `host_take_bytes` がここを呼ぶ。
    #
    # 戻り値は Int: 0以上が成功(fd・バイト数・0)、負が失敗で `-r` が種別コード(IoKind の順序)。メッセージと読んだ
    # バイト列は「保留中の値」として持ち、取り出し関数で1回だけ渡す。失敗は例外・trapにしない。
    # 標準入出力・ファイルシステム・引数はすべて注入でき、テストは偽I/Oを渡す。fdの台帳は Host::Resources を使う
    # (0・1・2 は台帳の外。閉じ忘れは `open_handles` で検出できる)。
    class Fds
      include FdErrors

      MODES = { 0 => :read, 1 => :write, 2 => :append }.freeze
      # 1回のreadで受け取る上限。部分readは許されているので、巨大な max でもメモリを使い切らない(ADR 0066)。
      MAX_READ = 1 << 20
      # 開いているfd。ioが読み書きの実体で、directionは :read か :write(追記も :write)。
      Entry = Struct.new(:io, :direction, :standard)

      attr_reader :ledger

      def initialize(stdin: $stdin, stdout: $stdout, stderr: $stderr, file_system: FileSystem.new, args: [])
        @fs = file_system
        @args = args.map { |arg| arg.dup.freeze }.freeze
        @ledger = Resources.new(first: 3)
        @entries = {
          0 => Entry.new(stdin, :read, true), 1 => Entry.new(stdout, :write, true), 2 => Entry.new(stderr, :write, true)
        }
        clear_pending
      end

      def open_handles = @ledger.open_handles

      def closed = @ledger.closed

      # opcodeと評価済みの引数で呼ぶ。参照評価器とVMが同じ入口を使う。
      def call(opcode, args)
        case opcode
        when :FD_OPEN then open_file(*args)
        when :FD_READ then read(*args)
        when :FD_WRITE then write(*args)
        when :FD_CLOSE then close(*args)
        when :HOST_ARGS then @args
        when :HOST_TAKE_ERROR then take_error_message
        when :HOST_TAKE_BYTES then take_bytes
        else raise ArgumentError, "unknown fd opcode: #{opcode}"
        end
      end

      private

      def open_file(path, mode)
        clear_pending
        kind = MODES[mode]
        return failure(:invalid_input, "invalid open mode: #{mode}") unless kind

        io = @fs.open(path, kind)
        fd = @ledger.open(path)
        @entries[fd] = Entry.new(io, kind == :read ? :read : :write, false)
        fd
      rescue SystemCallError => e
        failure(kind_of_errno(e), "cannot open #{path}: #{system_message(e)}")
      rescue ArgumentError => e # パスにNULを含むなど
        failure(:invalid_input, "cannot open #{path.inspect}: #{e.message}")
      end

      # 閉じたfd・開いたことのないfdは Closed(ADR 0066)。fdを確かめてから max を見る。
      def read(handle, max)
        clear_pending
        entry = entry_for(handle, :read)
        return entry if entry.is_a?(Integer)

        return failure(:invalid_input, "read size must be positive, got #{max}") unless max.positive?

        data = entry.io.readpartial([max, MAX_READ].min).b
        @bytes = data.freeze
        data.bytesize
      rescue EOFError
        @bytes = "".b.freeze
        0
      rescue SystemCallError, IOError => e
        failure(:other, "cannot read fd #{handle}: #{system_message(e)}")
      end

      def write(handle, bytes)
        clear_pending
        entry = entry_for(handle, :write)
        return entry if entry.is_a?(Integer)

        count = entry.io.write(bytes)
        entry.io.flush if entry.standard && entry.io.respond_to?(:flush)
        count
      rescue SystemCallError, IOError => e
        failure(:other, "cannot write fd #{handle}: #{system_message(e)}")
      end

      def close(handle)
        clear_pending
        entry = @entries.delete(handle)
        return failure(:closed, "fd #{handle} is not open") unless entry

        @ledger.close(handle) unless entry.standard # 標準入出力の実体は閉じない(注入されたIOは呼び出し側のもの)
        entry.io.close unless entry.standard
        0
      rescue SystemCallError, IOError => e
        failure(:other, "cannot close fd #{handle}: #{system_message(e)}")
      end

      # 取り出す対象が無いときは空(trapにしない。ADR 0066 暫定判断)。
      def take_error_message
        message = @message
        @message = ""
        message
      end

      def take_bytes
        bytes = @bytes
        @bytes = "".b.freeze
        bytes
      end

      # fdの状態と向きを確かめる。使えるなら Entry、使えなければ負のコード(Integer)を返す。
      def entry_for(handle, direction)
        entry = @entries[handle]
        return failure(:closed, "fd #{handle} is not open") unless entry
        return entry if entry.direction == direction

        failure(:invalid_input, "fd #{handle} is not open for #{direction == :read ? 'reading' : 'writing'}")
      end

      def failure(kind, message)
        @message = message.dup.force_encoding(Encoding::UTF_8).freeze
        -KIND_CODES.fetch(kind)
      end

      # fd操作(open/read/write/close)の開始で、取り出されなかった保留中の値を捨てる(ADR 0065 決定1)。
      def clear_pending
        @message = ""
        @bytes = "".b.freeze
      end
    end
  end
end

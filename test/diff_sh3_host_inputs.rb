# frozen_string_literal: true

# Issue #86(#78 の残り: C1 の Host 組込み `host_*` と、std/io・std/file・std/fs・std/memio の require)の差分テストで使う入力。C0 の `build`
# (.lbc のバイト列・診断・終了コード)を基準に C1 と比べる。根拠: docs/spec/self_hosting.md 4節(サブセット)・5節/6節(Host ABI)・7節 SH3・
# 8節(検証)、ADR 0065(Host ABI。表の型・名前)・0066(fd 操作)・0073(host_exit)・0102・0104、lib/luma/builtins.rb(型と命令の表)。
# 入力は「プロジェクト」(ファイル名 => 本文)で、入口は main.lm。ファイルはテストが一時ディレクトリに書く。診断の code の期待値(ERRORS の
# 第2要素)は、C0 の出力をなぞるだけにしないため、型検査の規則(T001 型の不一致・T002 未定義・T005 名前の重複・T007 戻り型・T009 引数の個数・
# T047 モジュールに無い名前)から手で固定している。
module DiffSh3HostInputs # rubocop:disable Metrics/ModuleLength -- 行数の大半は、検査対象のLumaソースの表(データ)
  # rubocop:disable Layout/LineLength -- 行の長さの大半は、検査対象のLumaソースを1行で書いた表(データ)
  MAIN_INT = "def main: Int\n  1\nend\n"

  # C0 が受理し、警告も出さない入力。.lbc がバイト一致し、stderr は空。
  VALID = {
    # --- 8個の組込みを1つずつ(ADR 0065 決定2・ADR 0073。型は builtins.rb の表) ---
    "host_open_returns_int" => { "main.lm" => "def main: Int\n  host_open(\"/nonexistent/luma\", 0)\nend\n" },
    "host_read_returns_int" => { "main.lm" => "def main: Int\n  host_read(0, 4)\nend\n" },
    "host_write_returns_int" => { "main.lm" => "def main: Int\n  host_write(1, to_bytes(\"hi\\n\"))\nend\n" },
    "host_close_returns_int" => { "main.lm" => "def main: Int\n  host_close(99)\nend\n" },
    "host_args_returns_array_of_string" => { "main.lm" => "def main: Int\n  host_args().len()\nend\n" },
    "host_args_element_is_a_string" => { "main.lm" => "def main: Int\n  args = host_args()\n  if args.len() > 0\n    bytesize(args[0])\n  else\n    0\n  end\nend\n" },
    "host_take_error_message_returns_string" => { "main.lm" => "def main: Int\n  bytesize(host_take_error_message())\nend\n" },
    "host_take_bytes_returns_bytes" => { "main.lm" => "def main: Int\n  byte_length(host_take_bytes())\nend\n" },
    "host_exit_returns_unit" => { "main.lm" => "def main: Int\n  host_exit(0)\n  1\nend\n" },
    "host_exit_as_the_last_expression_of_a_unit_function" => { "main.lm" => "def quit(code: Int): Unit\n  host_exit(code)\nend\ndef main: Int\n  quit(3)\n  1\nend\n" },
    # --- 引数は左から右へ評価する・組合せ ---
    "host_read_take_bytes_sequence" => { "main.lm" => "def main: Int\n  n = host_read(0, 8)\n  if n > 0\n    byte_length(host_take_bytes())\n  else\n    n\n  end\nend\n" },
    "host_open_failure_takes_the_message" => { "main.lm" => "def main: Int\n  fd = host_open(\"/nonexistent/luma\", 0)\n  if fd < 0\n    bytesize(host_take_error_message())\n  else\n    host_close(fd)\n  end\nend\n" },
    "module_function_named_like_a_host_builtin_is_allowed" => { "main.lm" => "module M\n  def host_args: Int\n    1\n  end\nend\ndef main: Int\n  M::host_args() + host_args().len()\nend\n" },
    "byte_array_still_emits_bytes_to_array" => { "main.lm" => "def main: Int\n  byte_array(to_bytes(\"ab\")).len()\nend\n" },
    "host_calls_nested_in_arguments" => { "main.lm" => "def main: Int\n  host_write(host_open(\"/nonexistent/luma\", 1) + 2, bytes_concat(to_bytes(\"a\"), host_take_bytes()))\nend\n" },
    # --- 端末制御の3個(Issue #102、ADR 0107・0113・0114。型は builtins.rb の表) ---
    "host_term_raw_returns_int" => { "main.lm" => "def main: Int\n  host_term_raw(0, 0)\nend\n" },
    "host_term_size_returns_int" => { "main.lm" => "def main: Int\n  host_term_size(1)\nend\n" },
    "host_poll_returns_int" => { "main.lm" => "def main: Int\n  host_poll(0, 50)\nend\n" },
    "host_term_calls_in_one_program" => { "main.lm" => "def main: Int\n  a = host_term_raw(0, 1)\n  defer do\n    b = host_term_raw(0, 0)\n    ()\n  end\n  s = host_term_size(1)\n  host_poll(0, 10) + s + a\nend\n" },
    "host_all_eight_in_one_program" => { "main.lm" => <<~LUMA },
      def main: Int
        fd = host_open("/nonexistent/luma", 0)
        a = host_read(fd, 1)
        b = host_write(fd, to_bytes("x"))
        c = host_close(fd)
        n = host_args().len()
        m = bytesize(host_take_error_message())
        k = byte_length(host_take_bytes())
        if n < 0
          host_exit(1)
        end
        a + b + c + n + m + k
      end
    LUMA
    "host_in_a_module" => { "main.lm" => "module Out\n  def say(text: String): Int\n    host_write(1, to_bytes(text))\n  end\nend\ndef main: Int\n  Out::say(\"x\")\nend\n" },
    "host_in_string_interpolation" => { "main.lm" => "def main: Int\n  s = \"n=\#{host_close(7)} m=\#{host_args().len()}\"\n  bytesize(s)\nend\n" },
    "host_in_a_while_condition" => { "main.lm" => "def main: Int\n  i = 0\n  while host_close(i) < 0 && i < 3\n    i = i + 1\n  end\n  i\nend\n" },
    "host_in_a_defer_body" => { "main.lm" => "def main: Int\n  defer do\n    n = host_write(2, to_bytes(\"\"))\n    ()\n  end\n  1\nend\n" },
    "host_in_an_impl_method" => { "main.lm" => "struct S\n  fd: Int\nend\ninterface W\n  def put(): Int\nend\nimpl W for S\n  def put(): Int\n    host_write(self.fd, to_bytes(\"y\"))\n  end\nend\ndef main: Int\n  S.new(fd: 1).put()\nend\n" },
    "host_in_a_generic_function" => { "main.lm" => "def keep[T](x: T): T\n  n = host_close(5)\n  x\nend\ndef main: Int\n  keep[Int](host_args().len())\nend\n" },
    "host_args_in_a_struct_and_an_array_of_arrays" => { "main.lm" => "struct A\n  items: Array[String]\nend\ndef main: Int\n  a = A.new(items: host_args())\n  rows: Array[Array[String]] = [host_args(), a.items]\n  rows.len()\nend\n" },
    "host_result_through_try" => { "main.lm" => "def f(): Result[Int, String]\n  Ok(host_close(3))\nend\ndef g(): Result[Int, String]\n  Ok(try(f()) + 1)\nend\ndef main: Int\n  case g()\n  in Ok(v)\n    v\n  in Err(_)\n    0\n  end\nend\n" },
    # --- std/io・std/file・std/fs・std/memio の require(受け入れ条件2) ---
    "req_std_io_puts" => { "main.lm" => "require \"std/io\"\ndef main: Int\n  Std::IO.puts(\"hello\")\n  0\nend\n" },
    "req_std_io_short_puts" => { "main.lm" => "require \"std/io\"\ndef main: Int\n  puts(\"hello\")\n  puts(\"\")\n  0\nend\n" },
    "req_std_io_to_error" => { "main.lm" => "require \"std/io\"\ndef main: Int\n  e = Std::IO.to_error(IoError.new(kind: Closed, message: \"m\"))\n  bytesize(e.message)\nend\n" },
    "req_std_io_interfaces_are_usable_for_impl" => { "main.lm" => "require \"std/io\"\nstruct Sink\n  n: Int\nend\nimpl Writer for Sink\n  def write(bytes: Bytes): Result[Int, IoError]\n    Ok(byte_length(bytes))\n  end\nend\ndef main: Int\n  case Sink.new(n: 0).write(to_bytes(\"abc\"))\n  in Ok(n)\n    n\n  in Err(_)\n    0\n  end\nend\n" },
    "req_std_file_open_missing" => { "main.lm" => "require \"std/file\"\ndef main: Int\n  case Std::File.open(\"/nonexistent/luma\", 0)\n  in Ok(f)\n    Std::File.close_quietly(f)\n    1\n  in Err(e)\n    bytesize(e.message)\n  end\nend\n" },
    "req_std_file_read_all_and_close" => { "main.lm" => "require \"std/file\"\ndef main: Int\n  case Std::File.open(\"examples/lines/sample.txt\", 0)\n  in Ok(f)\n    n = case Std::File.read_all(f)\n    in Ok(b)\n      byte_length(b)\n    in Err(_)\n      0 - 1\n    end\n    Std::File.close_quietly(f)\n    n\n  in Err(_)\n    0 - 2\n  end\nend\n" },
    "req_std_file_buffered_writer" => { "main.lm" => "require \"std/file\"\ndef main: Int\n  case Std::File.open(\"/nonexistent/luma\", 1)\n  in Ok(f)\n    w = Std::File.buffered(f, 8)\n    w.write(to_bytes(\"ab\"))\n    Std::File.pending(w)\n  in Err(_)\n    0\n  end\nend\n" },
    "req_std_fs_read_text" => { "main.lm" => "require \"std/fs\"\ndef main: Int\n  case Std::FS.read_text(\"examples/lines/sample.txt\")\n  in Ok(t)\n    bytesize(t)\n  in Err(_)\n    0 - 1\n  end\nend\n" },
    "req_std_fs_missing_file_error" => { "main.lm" => "require \"std/fs\"\ndef main: Int\n  case Std::FS.read_text(\"/nonexistent/luma.txt\")\n  in Ok(_)\n    0\n  in Err(e)\n    bytesize(e.message)\n  end\nend\n" },
    "req_std_memio_roundtrip" => { "main.lm" => "require \"std/memio\"\ndef main: Int\n  w = Std::Mem.writer(2, 0 - 1)\n  case Std::Mem.write_all(w, to_bytes(\"hello\"))\n  in Ok(_)\n    Std::Mem.calls(w)\n  in Err(_)\n    0 - 1\n  end\nend\n" },
    "req_std_io_file_fs_memio_together" => {
      "main.lm" => "require \"std/io\"\nrequire \"std/file\"\nrequire \"std/fs\"\nrequire \"std/memio\"\nrequire \"util\"\ndef main: Int\n  puts(\"all\")\n  Util::size()\nend\n",
      "util.lm" => "require \"std/io\"\nrequire \"std/memio\"\nmodule Util\n  def size: Int\n    byte_length(Std::Mem.contents(Std::Mem.writer(1, 0 - 1)))\n  end\nend\n"
    },
    "req_std_io_in_two_libraries_is_loaded_once" => {
      "main.lm" => "require \"std/io\"\nrequire \"a\"\nrequire \"b\"\ndef main: Int\n  A::f()\n  B::g()\n  0\nend\n",
      "a.lm" => "require \"std/io\"\nmodule A\n  def f: Unit\n    puts(\"a\")\n  end\nend\n",
      "b.lm" => "require \"std/io\"\nmodule B\n  def g: Unit\n    Std::IO.puts(\"b\")\n  end\nend\n"
    },
    "req_std_file_in_a_nested_library" => {
      "main.lm" => "require \"lib/store\"\ndef main: Int\n  Store::probe()\nend\n",
      "lib/store.lm" => "require \"std/file\"\nmodule Store\n  def probe: Int\n    case Std::File.open(\"/nonexistent/luma\", 0)\n    in Ok(f)\n      Std::File.close_quietly(f)\n      1\n    in Err(_)\n      2\n    end\n  end\nend\n"
    }
  }.freeze

  # C0 の `exec` した結果(stdout・stderr・終了コード)を、C0 の .lbc と C1 の .lbc で比べる入力(VALID の名前)。
  EXEC = %w[host_write_returns_int host_args_returns_array_of_string host_exit_returns_unit
            host_exit_as_the_last_expression_of_a_unit_function host_in_a_module host_open_failure_takes_the_message
            req_std_io_puts req_std_io_short_puts req_std_memio_roundtrip req_std_file_open_missing
            req_std_fs_missing_file_error req_std_io_file_fs_memio_together req_std_io_in_two_libraries_is_loaded_once].freeze

  # `exec` の終了コードの期待値(C0 の挙動をなぞらず、ADR 0073 の `host_exit(code)` が code を終了コードにすることから手で固定)。
  EXEC_EXIT_CODES = { "host_exit_returns_unit" => 0, "host_exit_as_the_last_expression_of_a_unit_function" => 3 }.freeze

  # C0 が診断(code)を出す入力(名前 => [{ ファイル名 => 本文 }, 期待する code])。C1 は同じ位置・文言・終了コード2で、.lbc は作らない。
  ERRORS = {
    "t001_host_write_takes_bytes_not_string" => [{ "main.lm" => "def main: Int\n  host_write(1, \"x\")\nend\n" }, "LUMA-T001"],
    "t001_host_open_path_must_be_a_string" => [{ "main.lm" => "def main: Int\n  host_open(1, 0)\nend\n" }, "LUMA-T001"],
    "t001_host_read_max_must_be_an_int" => [{ "main.lm" => "def main: Int\n  host_read(0, true)\nend\n" }, "LUMA-T001"],
    "t001_host_exit_code_must_be_an_int" => [{ "main.lm" => "def main: Int\n  host_exit(\"1\")\n  1\nend\n" }, "LUMA-T001"],
    "t009_host_close_without_argument" => [{ "main.lm" => "def main: Int\n  host_close()\nend\n" }, "LUMA-T009"],
    "t009_host_args_takes_no_argument" => [{ "main.lm" => "def main: Int\n  host_args(1).len()\nend\n" }, "LUMA-T009"],
    "t009_host_take_bytes_takes_no_argument" => [{ "main.lm" => "def main: Int\n  byte_length(host_take_bytes(2))\nend\n" }, "LUMA-T009"],
    "t009_host_read_with_three_arguments" => [{ "main.lm" => "def main: Int\n  host_read(0, 1, 2)\nend\n" }, "LUMA-T009"],
    "t001_host_term_raw_flag_must_be_an_int" => [{ "main.lm" => "def main: Int\n  host_term_raw(0, true)\nend\n" }, "LUMA-T001"],
    "t001_host_poll_timeout_must_be_an_int" => [{ "main.lm" => "def main: Int\n  host_poll(0, \"1\")\nend\n" }, "LUMA-T001"],
    "t009_host_term_size_without_argument" => [{ "main.lm" => "def main: Int\n  host_term_size()\nend\n" }, "LUMA-T009"],
    "t009_host_poll_with_one_argument" => [{ "main.lm" => "def main: Int\n  host_poll(0)\nend\n" }, "LUMA-T009"],
    "t007_host_term_size_is_not_a_string" => [{ "main.lm" => "def main: String\n  host_term_size(0)\nend\n" }, "LUMA-T007"],
    "t005_user_function_named_host_poll" => [{ "main.lm" => "def host_poll(x: Int, y: Int): Int\n  x\nend\n#{MAIN_INT}" }, "LUMA-T005"],
    "t007_host_args_is_not_an_int" => [{ "main.lm" => "def main: Int\n  host_args()\nend\n" }, "LUMA-T007"],
    "t007_host_exit_is_unit_not_int" => [{ "main.lm" => "def main: Int\n  host_exit(1)\nend\n" }, "LUMA-T007"],
    "t007_host_take_error_message_is_a_string" => [{ "main.lm" => "def main: Int\n  host_take_error_message()\nend\n" }, "LUMA-T007"],
    "t005_user_function_named_host_write" => [{ "main.lm" => "def host_write(x: Int): Int\n  x\nend\n#{MAIN_INT}" }, "LUMA-T005"],
    "t005_user_function_named_host_exit" => [{ "main.lm" => "def host_exit(x: Int): Unit\n  ()\nend\n#{MAIN_INT}" }, "LUMA-T005"],
    "t002_host_name_that_does_not_exist" => [{ "main.lm" => "def main: Int\n  host_flush(1)\nend\n" }, "LUMA-T002"],
    "t001_in_a_library_names_the_library_file" => [
      { "main.lm" => "require \"a\"\n#{MAIN_INT}", "a.lm" => "module A\n  def f: Int\n    host_write(1, 2)\n  end\nend\n" }, "LUMA-T001"
    ],
    "t001_puts_takes_a_string_after_require_std_io" => [{ "main.lm" => "require \"std/io\"\ndef main: Int\n  puts(1)\n  0\nend\n" }, "LUMA-T001"],
    "t047_std_io_has_no_such_function" => [{ "main.lm" => "require \"std/io\"\ndef main: Int\n  Std::IO.print(\"x\")\n  0\nend\n" }, "LUMA-T047"],
    "t046_std_file_without_require" => [{ "main.lm" => "def main: Int\n  Std::File.pending(1)\nend\n" }, "LUMA-T046"],
    "t007_type_error_in_user_code_after_require_std_file" => [{ "main.lm" => "require \"std/file\"\ndef main: Int\n  \"x\"\nend\n" }, "LUMA-T007"],
    "t049_std_host_is_not_a_library" => [{ "main.lm" => "require \"std/host\"\n#{MAIN_INT}" }, "LUMA-T049"],
    "t012_no_main_with_std_io" => [{ "main.lm" => "require \"std/io\"\n" }, "LUMA-T012"]
  }.freeze

  # 範囲外のまま残る Host の組込み(`open_resource`・`close_resource`。ADR 0020 の資源の窓口。ADR 0065 の最小 Host ABI には含まれず、stdlib も
  # 使わない。ADR 0104)。C1 は「未対応」と表示して非0。名前 => [プロジェクト, 表示に含まれる語, ファイル]。
  UNSUPPORTED = {
    "open_resource_stays_unsupported" => [{ "main.lm" => "def main: Int\n  open_resource(\"x\")\nend\n" }, "組込み関数 open_resource", "main.lm"],
    "close_resource_in_a_module_stays_unsupported" => [
      { "main.lm" => "module M\n  def f(h: Int): Int\n    close_resource(h)\n    h\n  end\nend\n#{MAIN_INT}" }, "組込み関数 close_resource", "main.lm"
    ],
    "close_resource_after_host_calls_names_the_first_unsupported" => [
      { "main.lm" => "def main: Int\n  a = host_close(1)\n  close_resource(a)\n  1\nend\n" }, "組込み関数 close_resource", "main.lm"
    ]
  }.freeze

  # `examples/` のうち、std/io・std/file・std/fs・std/memio を require する入口(リポジトリ直下からの相対パス)。C0 と全件バイト一致する。
  IN_SCOPE_FILES = %w[examples/text.lm examples/io_contract.lm examples/file/main.lm examples/lines/main.lm].freeze

  # `stdlib/` の Host 組込みを使う Luma ソース(と、C1 が全部読める array.lm)を入口にしたもの。`main` が無く T012(診断が C0 と一致する)。
  STDLIB_ENTRIES = %w[stdlib/io.lm stdlib/file.lm stdlib/fs.lm stdlib/memio.lm stdlib/array.lm].freeze

  # rubocop:enable Layout/LineLength
end

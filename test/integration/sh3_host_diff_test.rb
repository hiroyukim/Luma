# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #86(#78 の残り: C1 の Host 組込み `host_*` と、std/io・std/file・std/fs・std/memio の require)。
# C1 の `build <file> -o <out.lbc>` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 4節(サブセット)・5節・6節(Host ABI)・7節 SH3・8節(差分テスト)、ADR 0065(組込みの型・名前)・
# 0066・0073(host_exit)・0102・0104。比べるもの: .lbc のバイト列、診断(code・位置・文言)、終了コード、`exec` した結果。診断の code の期待値は
# DiffSh3HostInputs::ERRORS に、型検査の規則から手で固定している。
class SH3HostDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3HostInputs
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  GROUP_SOURCES = { valid: :host_valid_inputs, error: :host_error_inputs, out: :host_unsupported_inputs }.freeze

  class << self
    def lbc = S.shared_c1_lbc

    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    def c1 = @c1 ||= H::Runners.memoize(S.c1_runner(lbc))

    def report(group)
      (@reports ||= {})[group] ||= H.compare(inputs(group), c0: c0, c1: c1, modes: [S::MODE])
    end

    def inputs(group)
      (@inputs ||= {})[group] ||= case group
                                  when :examples then CASES::IN_SCOPE_FILES.map { |n| S.file_input(n) }
                                  when :stdlib then CASES::STDLIB_ENTRIES.map { |n| S.file_input(n) }
                                  else S.public_send(GROUP_SOURCES.fetch(group))
                                  end
    end

    def input(group, name) = inputs(group).find { |i| i.name == name }

    def output_of(runner, input) = runner.call(S::MODE, input.path)
  end

  def c1_output(group, name) = self.class.output_of(self.class.c1, self.class.input(group, name))

  def lbc_json(name) = JSON.parse(c1_output(:valid, name).first)

  def ops(name) = lbc_json(name)["instructions"].map { |i| i["op"] }

  # 受け入れ条件1(ADR 0065 決定2・ADR 0073): host_* 8個の呼出しを含む入力すべてで、C1 の .lbc が C0 とバイト一致する(型・命令・引数規則)。
  # std/io・std/file・std/fs・std/memio を require する入力(受け入れ条件2)を含む。
  def test_valid_programs_produce_byte_identical_lbc
    report = self.class.report(:valid)
    assert_equal CASES::VALID.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 一致が空の出力どうしでないこと(.lbc が実際に作られ、警告も無い)。
  def test_valid_programs_really_write_an_lbc
    self.class.inputs(:valid).each do |input|
      lbc, err, code = self.class.output_of(self.class.c1, input)
      assert_equal [0, ""], [code, err], input.name
      assert lbc.start_with?("{\n  \"format\": \"luma-bytecode\",\n"), input.name
    end
  end

  # 受け入れ条件1(ADR 0065 決定2、builtins.rb の表): 8個の組込みは、それぞれ決まった命令(オペランドなし)になる。
  def test_each_host_builtin_emits_its_instruction_without_an_operand
    self.class.report(:valid)
    { "host_open_returns_int" => "FD_OPEN", "host_read_returns_int" => "FD_READ",
      "host_write_returns_int" => "FD_WRITE", "host_close_returns_int" => "FD_CLOSE",
      "host_args_returns_array_of_string" => "HOST_ARGS", "host_take_error_message_returns_string" => "HOST_TAKE_ERROR",
      "host_take_bytes_returns_bytes" => "HOST_TAKE_BYTES", "host_exit_returns_unit" => "HOST_EXIT",
      "host_term_raw_returns_int" => "TERM_RAW", "host_term_size_returns_int" => "TERM_SIZE",
      "host_poll_returns_int" => "POLL" }.each do |name, op|
      instrs = lbc_json(name)["instructions"].select { |i| i["op"] == op }
      assert_equal 1, instrs.size, "#{name}: #{op}"
      assert_nil instrs.first["operand"], "#{name}: #{op} はオペランドを持たない"
    end
  end

  # 受け入れ条件1: 引数は左から右へ積んでから命令(FD_WRITE の前に、引数の式の命令が並ぶ)。
  def test_arguments_are_pushed_left_to_right_before_the_instruction
    self.class.report(:valid)
    seq = ops("host_calls_nested_in_arguments")
    assert_operator seq.index("FD_OPEN"), :<, seq.index("HOST_TAKE_BYTES")
    assert_operator seq.index("HOST_TAKE_BYTES"), :<, seq.index("FD_WRITE")
  end

  # 受け入れ条件1(ADR 0065 決定2): 診断が C0 と一致する(型の不一致 T001・戻り型 T007・引数の個数 T009・名前の重複 T005・未定義 T002 など)。
  def test_diagnostics_match_c0_with_the_expected_codes
    report = self.class.report(:error)
    assert_equal CASES::ERRORS.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    CASES::ERRORS.each do |name, (_files, code)|
      lbc, err, status = c1_output(:error, name)
      assert_equal ["", 2], [lbc, status], name
      assert_includes err, "error[#{code}]", name
      assert_equal 1, err.lines.size, "#{name}: 最初の診断だけを出す"
    end
  end

  def test_error_catalog_covers_the_diagnostic_kinds
    codes = CASES::ERRORS.values.map(&:last).uniq
    %w[LUMA-T001 LUMA-T002 LUMA-T005 LUMA-T007 LUMA-T009 LUMA-T012 LUMA-T046 LUMA-T047 LUMA-T049].each do |c|
      assert_includes codes, c
    end
  end

  # 受け入れ条件2(ADR 0102 決定4): ライブラリの診断は、そのファイルの名前と位置で出る。
  def test_a_library_diagnostic_names_the_library_file
    self.class.report(:error)
    err = c1_output(:error, "t001_in_a_library_names_the_library_file")[1]
    assert_match(/\Aa\.lm:3:\d+: error\[LUMA-T001\]/, err)
  end

  # 受け入れ条件2: `exec` した結果(stdout・stderr・終了コード)が、C0 の .lbc と C1 の .lbc で一致し、`host_exit(code)` は code で終わる(ADR 0073)。
  def test_exec_results_match
    self.class.report(:valid)
    CASES::EXEC.each do |name|
      from_c0, from_c1 = [self.class.c0, self.class.c1].map { |runner| exec_lbc_of(runner, name) }
      assert_equal from_c0, from_c1, name
    end
    CASES::EXEC_EXIT_CODES.each { |name, code| assert_equal code, exec_lbc_of(self.class.c1, name).last, name }
  end

  # puts は std/io の Host 呼出し(fd 1)で標準出力へ出る。C1 が作った .lbc でも同じ。
  def test_puts_through_std_io_writes_to_stdout
    self.class.report(:valid)
    out, err, code = exec_lbc_of(self.class.c1, "req_std_io_short_puts")
    assert_equal ["hello\n\n0\n", "", 0], [out, err, code] # 出力の後に、main の結果 0 が出る
    out, = exec_lbc_of(self.class.c1, "req_std_io_in_two_libraries_is_loaded_once")
    assert_equal "a\nb\n0\n", out
  end

  def exec_lbc_of(runner, name)
    lbc = self.class.output_of(runner, self.class.input(:valid, name)).first
    Dir.mktmpdir do |dir|
      file = File.join(dir, "#{name}.lbc")
      File.binwrite(file, lbc)
      run_luma("exec", file)
    end
  end

  # 受け入れ条件2: `examples/` の std/io・std/file・std/fs・std/memio を使う入口が、C0 とバイト一致する。
  def test_examples_using_std_io_file_fs_memio_match_c0
    report = self.class.report(:examples)
    assert_equal CASES::IN_SCOPE_FILES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    CASES::IN_SCOPE_FILES.each do |name|
      lbc, err, code = self.class.output_of(self.class.c1, self.class.input(:examples, name))
      assert_equal [0, ""], [code, err], name
      assert lbc.start_with?("{\n"), name
    end
  end

  # 受け入れ条件2: Host 組込みを使う `stdlib/` のソースを入口にした入力でも、診断(`main` が無い T012 など)と終了コードが C0 と一致する。
  def test_stdlib_sources_as_entries_match_c0
    report = self.class.report(:stdlib)
    assert_equal CASES::STDLIB_ENTRIES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 受け入れ条件(範囲の明示): open_resource・close_resource(ADR 0020 の資源の窓口。最小 Host ABI の外。ADR 0104)は、「未対応」と表示して非0。
  def test_resource_builtins_stay_unsupported_naming_the_first_construct_and_file
    report = self.class.report(:out)
    assert_equal CASES::UNSUPPORTED.size, report.results.size
    assert_equal CASES::UNSUPPORTED.size, report.count(:out_of_scope), report.to_s
    CASES::UNSUPPORTED.each do |name, (_files, what, file)|
      lbc, err, code = c1_output(:out, name)
      assert_equal ["", 2], [lbc, code], name
      assert_match UNSUPPORTED, err, name
      assert_includes err[UNSUPPORTED, :what], what, name
      assert_match(%r{(\A|[ /(])#{Regexp.escape(file)}:\d+:\d+: }, err[UNSUPPORTED, :where], name)
    end
  end

  # 受け入れ条件(ADR 0100 決定5): Verifier の暫定挙動は変えない。C1 が書いた .lbc(Host の命令を含む)を、C0 の Verifier(`luma verify`)が受理する。
  def test_lbc_written_by_c1_is_accepted_by_the_verifier_of_c0
    self.class.report(:valid)
    %w[host_all_eight_in_one_program host_args_in_a_struct_and_an_array_of_arrays req_std_io_puts
       req_std_file_open_missing req_std_io_file_fs_memio_together].each do |name|
      Dir.mktmpdir do |dir|
        file = File.join(dir, "#{name}.lbc")
        File.binwrite(file, c1_output(:valid, name).first)
        out, err, code = run_luma("verify", file)
        assert_equal [0, ""], [code, err], "#{name}: #{err}"
        assert_match(/\Aok: verified \d+ instructions/, out, name)
      end
    end
  end

  # 受け入れ条件(CLAUDE.md 3節): C1 の build の実行が、Ruby 製の Resolver・TypeChecker・Compiler・Loader・Lexer・Parser を読み込まない
  # (Host 組込み・std/io を含む入力でも)。
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    out_list, *argv = ARGV
    Luma::CLI.new(argv, stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out_list, $LOADED_FEATURES.join("\n"))
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  def test_c1_build_of_host_builtins_does_not_load_ruby_compiler_parts
    input = self.class.input(:valid, "req_std_io_file_fs_memio_together")
    Dir.mktmpdir do |dir|
      out = File.join(dir, "p.lbc")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", input.path, "-o", out)
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      assert_includes File.read(out), "\"Std::IO::puts\""
    end
  end

  def loaded_features_of(*argv)
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      lib = File.join(S::ROOT, "lib")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT, list, *argv)
      assert_predicate status, :success?, err
      File.read(list).split("\n").select { |f| f.start_with?("#{lib}/") }.map { |f| f.delete_prefix("#{lib}/") }
    end
  end
end

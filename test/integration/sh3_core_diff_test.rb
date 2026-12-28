# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #75(SH3 の最初の縦スライス): C1 の `build <file> -o <out.lbc>` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(差分テスト)、ADR 0088・0091・0092。
# 比べるもの: .lbc のバイト列、診断(code・位置・文言)、終了コード、`exec` した結果と trap。C0 の出力をなぞるだけにしないため、
# 診断の code の期待値は DiffSh3Inputs::ERRORS に手で固定している。
class SH3CoreDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3Inputs
  # 未対応の表示: `luma: build は C1 では未対応です(FILE:LINE:COL: 構文の名前 ...)`(1行、終了コード2)。
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  class << self
    def lbc = @lbc ||= S.build_c1

    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    def c1 = @c1 ||= H::Runners.memoize(S.c1_runner(lbc))

    # 入力 × build を C0 と C1 で比べた結果(全テストで1回だけ走らせる。実行器が結果を覚えるので、後から output_of で読める)。
    def report(group)
      (@reports ||= {})[group] ||= H.compare(inputs(group), c0: c0, c1: c1, modes: [S::MODE])
    end

    def inputs(group)
      (@inputs ||= {})[group] ||= case group
                                  when :valid then S.valid_inputs
                                  when :error then S.error_inputs
                                  when :out then S.unsupported_inputs
                                  when :examples then examples
                                  end
    end

    def examples
      in_scope = CASES::IN_SCOPE_FILES.map { |n| S.file_input(n) }
      # #76〜#78・#80・#86 で範囲に入った例は、sh3_collections_・sh3_struct_enum_・sh3_loader_・sh3_defer_block_・
      # sh3_host_diff_test.rb が比べる
      # (ここでは範囲外として数えない)。
      rest = Dir.glob("examples/**/*.lm", base: S::ROOT).sort - CASES::IN_SCOPE_FILES -
             DiffSh3CollectionInputs::IN_SCOPE_FILES - DiffSh3StructEnumInputs::IN_SCOPE_FILES -
             DiffSh3LoaderInputs::IN_SCOPE_FILES - DiffSh3DeferInputs::IN_SCOPE_FILES -
             DiffSh3GenericsInputs::IN_SCOPE_FILES - DiffSh3HostInputs::IN_SCOPE_FILES
      in_scope + rest.map { |n| S.file_input(n, scope: :out) }
    end

    def input(group, name) = inputs(group).find { |i| i.name == name }

    def output_of(runner, input) = runner.call(S::MODE, input.path)
  end

  def c1_output(group, name) = self.class.output_of(self.class.c1, self.class.input(group, name))

  # 受け入れ条件3・5(spec 3節・7節 SH3): 範囲内の入力すべてで、C1 の .lbc が C0 とバイト一致する。
  def test_valid_programs_produce_byte_identical_lbc
    report = self.class.report(:valid)
    assert_equal CASES::VALID.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    # 一致が空の出力どうしでないこと(.lbc が実際に作られている)。
    CASES::VALID.each_key do |name|
      lbc, err, code = c1_output(:valid, name)
      assert_equal [0, ""], [code, err], name
      assert lbc.start_with?("{\n  \"format\": \"luma-bytecode\",\n  \"format_version\": 1,\n"), name
      assert lbc.end_with?("}\n"), name
    end
  end

  # 受け入れ条件3: `examples/` のうち範囲内のもの(と bench のワークロード)で、バイト一致する。
  def test_in_scope_examples_produce_byte_identical_lbc
    in_scope = self.class.inputs(:examples).select { |i| i.scope == :in }
    assert_equal CASES::IN_SCOPE_FILES.size, in_scope.size
    results = H.compare(in_scope, c0: self.class.c0, c1: self.class.c1, modes: [S::MODE])
    assert_equal in_scope.size, results.count(:match), results.to_s
  end

  # 受け入れ条件2: 範囲外(文字列・配列・構造体・列挙型・module 等)の入力は「未対応」と表示して非0。成功を装わない。
  # examples/ の残りも、C1 が(一致するのでなければ)未対応と明示する。
  def test_out_of_scope_examples_are_reported_unsupported
    out = self.class.inputs(:examples).select { |i| i.scope == :out }
    # #78・#86 で範囲に入った分を足す
    in_other_tests = DiffSh3LoaderInputs::IN_SCOPE_FILES.size + DiffSh3HostInputs::IN_SCOPE_FILES.size
    assert_operator out.size + in_other_tests, :>=, 15
    results = H.parallel_map(out.map { |i| [i] }) { |input| [input, self.class.output_of(self.class.c1, input)] }
    results.each do |input, (lbc, err, code)|
      assert_match UNSUPPORTED, err, input.name
      assert_equal ["", 2], [lbc, code], input.name
    end
  end

  def test_out_of_scope_syntax_is_reported_unsupported_and_no_file_is_made
    report = self.class.report(:out)
    assert_equal CASES::UNSUPPORTED.size, report.results.size
    assert_equal CASES::UNSUPPORTED.size, report.count(:out_of_scope), report.to_s
    CASES::UNSUPPORTED.each_key do |name|
      lbc, err, code = c1_output(:out, name)
      assert_equal ["", 2], [lbc, code], name
      assert_match UNSUPPORTED, err, name
    end
  end

  def test_unsupported_message_names_the_first_unsupported_construct
    self.class.report(:out) # 並列に走らせて結果を覚えさせる
    CASES::UNSUPPORTED.each do |name, (_text, what)|
      err = c1_output(:out, name)[1]
      assert_match UNSUPPORTED, err, name
      assert_includes err[UNSUPPORTED, :what], what, name
      assert_includes err[UNSUPPORTED, :where], "#{name}.lm:", name
    end
  end

  # 受け入れ条件4: 型エラー(未初期化の読み出し、型の違う再代入、Bool 条件以外 ほか)・字句・構文エラーの診断が C0 と一致する。
  # 診断は stderr、終了コード2、.lbc は作られない。
  def test_diagnostics_match_c0_with_the_expected_codes
    report = self.class.report(:error)
    assert_equal CASES::ERRORS.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    CASES::ERRORS.each do |name, (_text, code)|
      lbc, err, status = c1_output(:error, name)
      assert_equal ["", 2], [lbc, status], name
      assert_includes err, "error[#{code}]", name
      assert_equal 1, err.lines.size, "#{name}: 最初の診断だけを出す"
    end
  end

  def test_error_catalog_covers_the_required_diagnostic_codes
    codes = CASES::ERRORS.values.map(&:last).uniq
    %w[LUMA-T001 LUMA-T002 LUMA-T003 LUMA-T004 LUMA-T005 LUMA-T006 LUMA-T007 LUMA-T008 LUMA-T009 LUMA-T012 LUMA-T046
       LUMA-L002 LUMA-P001 LUMA-P003].each { |c| assert_includes codes, c }
  end

  # 受け入れ条件3: exec した結果と trap(0除算、再帰上限など)も一致する。C0 の exec で、C0 の .lbc と C1 の .lbc を動かして比べる。
  def test_exec_results_and_traps_match
    self.class.report(:valid)
    results = CASES::EXEC.to_h do |name|
      [name, [self.class.c0, self.class.c1].map { |runner| exec_lbc_of(runner, name) }]
    end
    results.each { |name, (from_c0, from_c1)| assert_equal from_c0, from_c1, name }
    traps = %w[trap_div_zero trap_rem_zero trap_recursion_limit].map { |n| results.fetch(n)[1].last }
    assert_equal [1, 1, 1], traps
  end

  # runner が作る .lbc を C0 の `exec` で動かした [stdout, stderr, 終了コード]。
  def exec_lbc_of(runner, name)
    lbc = self.class.output_of(runner, self.class.input(:valid, name)).first
    Dir.mktmpdir do |dir|
      file = File.join(dir, "#{name}.lbc")
      File.binwrite(file, lbc)
      run_luma("exec", file)
    end
  end

  # spec 3節(決定的な出力): 同じ入力・同じ引数なら同じバイト列。cwd・指定の仕方(相対/絶対)・出力先で変わらない。
  def test_output_is_deterministic_across_cwd_and_path_spelling
    self.class.report(:valid)
    input = self.class.input(:valid, "fib")
    first = self.class.output_of(self.class.c1, input)
    assert_equal first, S.build_with([*H::Runners.ruby_cmd, "exec", self.class.lbc, "--"], input.path)
    assert_equal first.first, build_in_other_directory(input)
    assert_includes first.first, "\"path\": \"fib.lm\""
    refute_includes first.first, S.inputs_dir
  end

  # 相対パス(別の cwd)で指定しても、埋め込まれるソースの識別は basename だけ。
  def build_in_other_directory(input)
    Dir.mktmpdir do |dir|
      FileUtils.cp(input.path, File.join(dir, "fib.lm"))
      cmd = [*H::Runners.ruby_cmd, "exec", self.class.lbc, "--", "build", "fib.lm", "-o", "o.lbc"]
      _o, err, status = Open3.capture3(*cmd, chdir: dir)
      assert_equal ["", 0], [err, status.exitstatus]
      File.binread(File.join(dir, "o.lbc"))
    end
  end

  # 引数の処理(C0 の run_build・with_source)。-o の位置・欠落・余分な引数・--json・読込み失敗・書込み失敗が C0 と一致する。
  def test_build_arguments_match_c0
    ok = S.write_input("args_ok", "def main: Int\n  1\nend\n")
    other = S.write_input("args_other", "def main: Int\n  2\nend\n")
    out = File.join(S.inputs_dir, "args_out.lbc")
    missing = "/nonexistent/dir/missing.lm"
    cases = [[], [ok], [ok, "-o"], ["-o", out], ["-o"], [ok, other, "-o", out], ["-o", out, ok],
             ["--json", ok, "-o", out], [ok, "-o", out, "--json"], [missing, "-o", out],
             [ok, "-o", "/nonexistent/dir/out.lbc"], [S.inputs_dir, "-o", out], [ok, "-o", S.inputs_dir]]
    results = H.parallel_map(cases.map { |args| [args] }) do |args|
      [args, run_luma("build", *args), run_luma("exec", self.class.lbc, "--", "build", *args)]
    end
    results.each { |args, c0, c1| assert_equal c0, c1, "build #{args.inspect}" }
    assert_equal 2, run_luma("exec", self.class.lbc, "--", "build", ok).last
  end

  # CLI の使い方の表示にも build が載っている(C0 と同じ USAGE)。
  def test_usage_error_for_build_without_output_matches_c0
    _o, err, code = run_luma("exec", self.class.lbc, "--", "build", "x.lm")
    assert_equal 2, code
    assert err.start_with?("luma: build needs -o <program.lbc>\nusage: luma tokens"), err
  end

  # 受け入れ条件8: C1 の build の実行が Ruby 製の Resolver・TypeChecker・Compiler・Loader・Lexer・Parser を読み込まない。
  # Verifier(と Serializer の読込み側・VM)は、C1 自身の .lbc を exec で読み込むときに必ず使う実行基盤の部品なので読み込まれる
  # (C1 が Verifier を移植する範囲は、この単位に含めない。ADR 0088)。
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    out_list, *argv = ARGV
    Luma::CLI.new(argv, stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out_list, $LOADED_FEATURES.join("\n"))
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  def test_c1_build_does_not_load_ruby_compiler_parts
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, "def main: Int\n  1 + 2\nend\n")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", src, "-o", File.join(dir, "p.lbc"))
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      assert_includes files, "luma/bytecode/verifier.rb"
      assert File.file?(File.join(dir, "p.lbc"))
    end
  end

  # CLI を別プロセスで動かし、そこで読み込まれた luma 配下のファイル(lib からの相対パス)を返す。
  def loaded_features_of(*argv)
    Dir.mktmpdir do |dir|
      list = File.join(dir, "features.txt")
      lib = File.join(S::ROOT, "lib")
      _o, err, status = Open3.capture3(RbConfig.ruby, "--disable-gems", "-I#{lib}", "-e", FEATURE_SCRIPT, list, *argv)
      assert_predicate status, :success?, err
      File.read(list).split("\n").select { |f| f.start_with?("#{lib}/") }.map { |f| f.delete_prefix("#{lib}/") }
    end
  end

  # ADR 0091: C0 の .lbc の書出しは、json gem の版(2.6.3 と 3.3.2)で空の配列の書式が違わない。
  # RUBYOPT 等を外し、--disable-gems の子が標準の json(2.6.3)を読むようにする(bundle exec の下では 3.3.2 になるため)。
  def test_c0_lbc_empty_tables_are_the_same_under_both_json_versions
    clean = { "RUBYOPT" => nil, "RUBYLIB" => nil, "BUNDLE_GEMFILE" => nil }
    texts = [[clean, "--disable-gems"], [{}]].map { |env, *flags| c0_lbc_text(env, flags) }
    assert_equal texts[0], texts[1]
    assert_includes texts[0], "\"structs\": [],\n"
    assert_includes texts[0], "\"params\": [],\n"
    refute_includes texts[0], "[\n\n"
  end

  def c0_lbc_text(env, flags)
    Dir.mktmpdir do |dir|
      out = File.join(dir, "f.lbc")
      cmd = [RbConfig.ruby, *flags, "-I#{File.join(S::ROOT, 'lib')}", File.join(S::ROOT, "bin/luma"), "build",
             File.join(S::ROOT, "examples/functions.lm"), "-o", out]
      _o, err, status = Open3.capture3(env, *cmd, chdir: S::ROOT)
      assert_predicate status, :success?, err
      File.binread(out)
    end
  end
end

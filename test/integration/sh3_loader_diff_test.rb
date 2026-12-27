# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #78(SH3: Loader・Resolver: module・require・名前解決 `A::b`・複数ファイルの決定的な展開順): C1 の `build <file> -o <out.lbc>` を、
# C0 と比べる。根拠: docs/spec/self_hosting.md 3節(決定的な出力)・4節・7節 SH3・8節(差分テスト)、ADR 0023・0024・0025・0088・0093・0100・0102。
# 比べるもの: .lbc のバイト列(関数表の順序・ソース表)、診断(code・位置・文言)、終了コード、`exec` した結果と trap。診断の code の期待値は
# DiffSh3LoaderInputs::ERRORS に、C0 の規則(ADR 0024 の表)から手で固定している。
class SH3LoaderDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3LoaderInputs
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  GROUP_SOURCES = { valid: :loader_valid_inputs, error: :loader_error_inputs, out: :loader_unsupported_inputs,
                    warning: :loader_warning_inputs, dot_dot: :loader_dot_dot_inputs }.freeze

  class << self
    def lbc = S.shared_c1_lbc

    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    def c1 = @c1 ||= H::Runners.memoize(S.c1_runner(lbc))

    def report(group)
      (@reports ||= {})[group] ||= H.compare(inputs(group), c0: c0, c1: c1, modes: [S::MODE])
    end

    def inputs(group)
      (@inputs ||= {})[group] ||= if group == :examples
                                    CASES::IN_SCOPE_FILES.map { |n| S.file_input(n) }
                                  else
                                    S.public_send(GROUP_SOURCES.fetch(group))
                                  end
    end

    def input(group, name) = inputs(group).find { |i| i.name == name }

    def output_of(runner, input) = runner.call(S::MODE, input.path)
  end

  def c1_output(group, name) = self.class.output_of(self.class.c1, self.class.input(group, name))

  def c0_output(group, name) = self.class.output_of(self.class.c0, self.class.input(group, name))

  def lbc_json(name) = JSON.parse(c1_output(:valid, name).first)

  # 受け入れ条件1・3(spec 3節・7節 SH3、ADR 0023・0024): module・静的 require・`A::b` の入力すべてで、C1 の .lbc が C0 とバイト一致する。
  def test_valid_programs_produce_byte_identical_lbc
    report = self.class.report(:valid)
    assert_equal CASES::VALID.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 一致が空の出力どうしでないこと(.lbc が実際に作られ、stderr は空)。
  def test_valid_programs_really_write_an_lbc
    self.class.inputs(:valid).each do |input|
      lbc, err, code = self.class.output_of(self.class.c1, input)
      assert_equal [0, ""], [code, err], input.name
      assert lbc.start_with?("{\n  \"format\": \"luma-bytecode\",\n"), input.name
    end
  end

  # 受け入れ条件2(spec 3節3、ADR 0024 第2節): 複数ファイルの関数表は、Loader の展開順(深さ優先、require の書かれた位置に依存先を展開)。
  # モジュールの関数は `Module::name` に平らにして、モジュールを書いた位置に並べる。
  def test_function_table_follows_the_loader_expansion_order
    self.class.report(:valid)
    names = lbc_json("req_expansion_order_is_depth_first_in_require_position")["functions"].map { |f| f["name"] }
    assert_equal %w[m1 a_first C::h A::f m2 B::g b_last main], names
    flat = lbc_json("mod_table_order_follows_declaration_order")["functions"].map { |f| f["name"] }
    assert_equal %w[first B::b2 B::b1 middle A::a1 main], flat
    diamond = lbc_json("req_diamond_dependency_is_loaded_once")["functions"].map { |f| f["name"] }
    assert_equal %w[Base::v Left::f Right::g main], diamond
  end

  # 受け入れ条件2(ADR 0024 第6節): 読み込んだファイルが2つ以上のとき、.lbc にソース本文を埋め込まない(`source` キーなし)。1ファイルなら
  # 従来どおり、入口の basename と本文を埋め込む。
  def test_source_is_embedded_only_for_a_single_file
    self.class.report(:valid)
    refute_includes lbc_json("req_basic_two_files"), "source"
    refute_includes lbc_json("req_std_bytes_module"), "source"
    one = lbc_json("mod_basic_qualified_call")["source"]
    assert_equal "main.lm", one["path"]
    assert_equal CASES::VALID.fetch("mod_basic_qualified_call").fetch("main.lm"), one["text"]
  end

  # 受け入れ条件2: 同じ入力は、作業ディレクトリ・入口の指定の仕方(相対/絶対)が違っても、C0・C1 とも同じバイト列になる(spec 3節5)。
  def test_lbc_is_the_same_for_any_working_directory_and_path_spelling
    self.class.report(:valid)
    name = "req_nested_requires_use_the_project_root"
    input = self.class.input(:valid, name)
    reference = c1_output(:valid, name).first
    refute_empty reference
    cmds = { "c0" => H::Runners.ruby_cmd, "c1" => [*H::Runners.ruby_cmd, "exec", self.class.lbc, "--"] }
    cmds.each do |label, cmd|
      [[File.dirname(input.path), "main.lm"], [File.dirname(input.path, 2), "#{name}/main.lm"],
       [Dir.tmpdir, input.path]].each do |cwd, spelling|
        assert_equal reference, build_in(cmd, cwd, spelling), "#{label} cwd=#{cwd} path=#{spelling}"
      end
    end
  end

  def build_in(cmd, cwd, path)
    Dir.mktmpdir("luma-sh3-cwd") do |dir|
      out = File.join(dir, "out.lbc")
      _stdout, err, status = Open3.capture3(*cmd, "build", path, "-o", out, chdir: cwd)
      assert_equal [0, ""], [status.exitstatus, err], "cwd=#{cwd}"
      File.binread(out)
    end
  end

  # 受け入れ条件1: Loader・Resolver の診断(T048〜T051・P・L・T005・T046・T047 ほか)が C0 と一致する(code・位置・文言)。stderr は1行で、
  # 終了コード2、.lbc は作らない。ライブラリの診断は、プロジェクトroot相対の名前(`lib/u.lm`)で出る(ADR 0102)。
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

  def test_error_catalog_covers_the_loader_and_resolver_diagnostics
    codes = CASES::ERRORS.values.map(&:last).uniq
    %w[LUMA-T048 LUMA-T049 LUMA-T050 LUMA-T051 LUMA-T005 LUMA-T046 LUMA-T047 LUMA-T012 LUMA-P001 LUMA-P005 LUMA-L002
       LUMA-T007 LUMA-T002].each { |c| assert_includes codes, c }
  end

  # 受け入れ条件1(ADR 0102): ライブラリの診断は、入口の位置ではなく、そのファイルの名前(`u.lm`・`std/...`)と位置で出る。
  def test_diagnostics_in_libraries_name_the_library_file
    self.class.report(:error)
    {
      "t048_in_a_library_is_reported_in_that_file" => "u.lm:4:9: error[LUMA-T048]",
      "t050_two_files" => "b.lm:2:1: error[LUMA-T050]: require cycle: a -> b -> a",
      "t050_self_require" => ":1:1: error[LUMA-T050]: require cycle: main -> main",
      "t050_library_requires_the_entry" => "a.lm:1:1: error[LUMA-T050]: require cycle: main -> a -> main",
      "t050_three_files_chain_in_the_message" => "c.lm:1:1: error[LUMA-T050]: require cycle: b -> c -> b",
      "t051_expression_in_a_library" => "a.lm:1:1: error[LUMA-T051]",
      "t046_in_a_library_without_the_module_it_needs" => "a.lm:3:5: error[LUMA-T046]: undefined module 'B'",
      "t007_type_error_inside_a_library_module" => "a.lm:3:5: error[LUMA-T007]: function 'A::f' must return Int"
    }.each do |name, expected|
      err = c1_output(:error, name)[1]
      assert_includes err, expected, name
      assert_equal c0_output(:error, name)[1], err, name
    end
  end

  # 受け入れ条件1(ADR 0024 第2節): require のパスの形の違反 T048 は、パスを Ruby の inspect と同じ形で表示する(`"` `\` の escape、
  # 非ASCIIはそのまま)。
  def test_invalid_path_message_uses_the_inspected_path
    self.class.report(:error)
    assert_includes c1_output(:error, "t048_space_and_quote_are_inspected")[1], "invalid require path \"a b\\\"c\": use"
    assert_includes c1_output(:error, "t048_escapes_and_non_ascii_are_inspected")[1],
                    "invalid require path \"a\\tb\\\\c#x\u00e9\u3042\": use"
  end

  # 受け入れ条件1(ADR 0024 第2節・第4節): 読込みの順序。入口の構文エラーは、ライブラリを読む前に出る。T049 は、後ろのライブラリの構文エラーより
  # 先に出る(展開は書かれた順に深さ優先)。
  def test_load_errors_are_reported_in_expansion_order
    self.class.report(:error)
    entry_error = c1_output(:error, "p_entry_error_comes_before_any_library_is_read")[1]
    assert_includes entry_error, "main.lm:4:1: error[LUMA-P001]"
    assert_includes c1_output(:error, "t049_before_a_later_library_syntax_error")[1], "main.lm:1:9: error[LUMA-T049]"
    assert_includes c1_output(:error, "p_first_failing_library_in_expansion_order")[1], "c.lm:1:7: error[LUMA-P005]"
  end

  # 受け入れ条件1(ADR 0023): 名前の表の衝突(T005)は、呼出しの解決(T046・T047)より先に、プログラム全体で検査する。
  def test_name_collisions_are_reported_before_resolution_errors
    self.class.report(:error)
    err = c1_output(:error, "t005_module_collision_is_checked_before_resolution_errors")[1]
    assert_includes err, "main.lm:9:1: error[LUMA-T005]: module 'M' is already defined"
  end

  # 受け入れ条件1(ADR 0016・0102): 警告(W001)は、読み込んだファイルの名前と位置で stderr へ出て、検査を止めない。内容は C0 と一致し、.lbc も一致する。
  def test_warnings_in_libraries_name_the_library_file_and_match_c0
    report = self.class.report(:warning)
    assert_equal CASES::WARNINGS.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    lbc, err, status = c1_output(:warning, "w001_warning_in_a_library_module")
    assert_equal 0, status
    assert_match(/\Aa\.lm:9:10: warning\[LUMA-W001\]/, err)
    assert lbc.start_with?("{\n")
  end

  # 受け入れ条件1(ADR 0102): 入口のパスの綴り(`sub/../main.lm`)が違っても、ファイルの同一性は字句の正規化で C0 と同じ結論になる
  # (自分自身への require は循環 T050、ライブラリはプロジェクトroot=入口のあるディレクトリから読む)。
  def test_entry_path_spelled_with_dot_dot_is_normalized_like_c0
    report = self.class.report(:dot_dot)
    assert_equal CASES::DOT_DOT_ENTRY.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    %w[t050_entry_spelled_with_dot_dot t050_entry_spelled_with_doubled_slash].each do |name|
      assert_includes c1_output(:dot_dot, name)[1], "error[LUMA-T050]: require cycle: main -> main", name
    end
    assert_equal 0, c1_output(:dot_dot, "req_entry_spelled_with_dot_dot_reads_the_project_root")[2]
  end

  # 受け入れ条件1: `examples/modules.lm`・`examples/requires/main.lm` と、`stdlib/` のうちこの範囲のもの(error・bytes・text)が、バイト一致する。
  def test_in_scope_examples_and_stdlib_produce_byte_identical_lbc
    report = self.class.report(:examples)
    assert_equal CASES::IN_SCOPE_FILES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 受け入れ条件3: `stdlib/` の Luma ソースを require する入力(std/error・std/bytes・std/text)が、全件バイト一致する。要求は
  # プロジェクトrootではなく標準ライブラリroot(`stdlib/`)から読まれる。
  def test_std_requiring_inputs_match_and_run
    names = CASES::VALID.keys.grep(/\Areq_std/)
    assert_equal 4, names.size
    report = self.class.report(:valid)
    names.each { |n| assert_equal :match, report.results.find { |r| r.input.name == n }.status, n }
    results = %w[req_std_bytes_module req_std_and_project_libraries_together].map { |n| exec_pair(n) }
    results.each do |from_c0, from_c1|
      assert_equal from_c0, from_c1
      assert_equal 0, from_c1.last
    end
  end

  # 受け入れ条件(範囲外の明示、ADR 0088 決定1): interface・impl・defer・ジェネリック関数・do ブロックを含む入力(std/io・std/file を
  # require する入力を含む)は、「未対応」と表示して非0。表示は最初に見つかった範囲外のファイルと位置を指す。成功を装わない。
  def test_out_of_scope_syntax_is_reported_unsupported_naming_the_first_construct_and_file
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

  # 受け入れ条件3: `exec` した結果と trap が C0 と一致する。
  def test_exec_results_match
    self.class.report(:valid)
    CASES::EXEC.each do |name|
      from_c0, from_c1 = exec_pair(name)
      assert_equal from_c0, from_c1, name
      assert_equal 0, from_c1.last, name
    end
  end

  def exec_pair(name)
    [self.class.c0, self.class.c1].map { |runner| exec_lbc_of(runner, name) }
  end

  def exec_lbc_of(runner, name)
    lbc = self.class.output_of(runner, self.class.input(:valid, name)).first
    Dir.mktmpdir do |dir|
      file = File.join(dir, "#{name}.lbc")
      File.binwrite(file, lbc)
      run_luma("exec", file)
    end
  end

  # ADR 0100 決定5: C1 の Verifier は構造体・列挙型の命令を未対応として検証せずに書き出す。代わりに、C1 が書いた複数ファイルの .lbc を、
  # C0 の Verifier(`luma verify`)が受理する。
  def test_lbc_written_by_c1_is_accepted_by_the_verifier_of_c0
    self.class.report(:valid)
    %w[req_basic_two_files req_diamond_dependency_is_loaded_once req_std_error_struct_and_enum
       mod_method_call_and_try_over_module_results].each do |name|
      Dir.mktmpdir do |dir|
        file = File.join(dir, "#{name}.lbc")
        File.binwrite(file, c1_output(:valid, name).first)
        out, err, code = run_luma("verify", file)
        assert_equal [0, ""], [code, err], "#{name}: #{err}"
        assert_match(/\Aok: verified \d+ instructions/, out, name)
      end
    end
  end

  # 受け入れ条件3(ADR 0024): C1 の Loader が読める複数ファイルの木。`compiler/` の実ファイル(span・source・diagnostic・token)を
  # 別のプロジェクトへ複製して require の木を作る(C1 が C1 自身のソースを読む形)。C0 と .lbc がバイト一致する。
  TREE_FILES = %w[span.lm source.lm].freeze

  def test_tree_of_compiler_files_is_read_and_matches_c0
    Dir.mktmpdir("luma-sh3-tree") do |dir|
      TREE_FILES.each { |f| FileUtils.cp(File.join(S::COMPILER, f), File.join(dir, f)) }
      main = File.join(dir, "main.lm")
      File.write(main, "require \"source\"\nrequire \"span\"\n\ndef main: Int\n  " \
                       "s = Luma::Source.make(0, \"x\", to_bytes(\"ab\\ncd\"))\n  " \
                       "s.line_starts.len() + Luma::Span.length(Luma::Span.make(0, 1, 5))\nend\n")
      c0 = S.build_with(H::Runners.ruby_cmd, main)
      c1 = S.build_with([*H::Runners.ruby_cmd, "exec", self.class.lbc, "--"], main)
      assert_equal [0, ""], c0.last(2).reverse, c0[1]
      assert_equal c0, c1
      assert_operator JSON.parse(c1.first)["functions"].size, :>=, 8
    end
  end

  # 受け入れ条件6: C1 の build の実行が、Ruby 製の Resolver・TypeChecker・Compiler・Loader・Lexer・Parser を読み込まない(module・require を含む入力でも)。
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    out_list, *argv = ARGV
    Luma::CLI.new(argv, stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out_list, $LOADED_FEATURES.join("\n"))
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  def test_c1_build_of_modules_and_requires_does_not_load_ruby_compiler_parts
    input = self.class.input(:valid, "req_nested_requires_use_the_project_root")
    Dir.mktmpdir do |dir|
      out = File.join(dir, "p.lbc")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", input.path, "-o", out)
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      assert_includes File.read(out), "\"Shapes::area\""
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

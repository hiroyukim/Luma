# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #76(SH3: String・Bytes・Array・Map のコンパイル): C1 の `build <file> -o <out.lbc>` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(差分テスト)、ADR 0057・0058・0059・0061・0062・
# 0093〜0095。比べるもの: .lbc のバイト列(命令・定数表・配列型表・Map型表・列挙型表 Option[T])、診断(code・位置・文言)、終了コード、
# `exec` した結果と trap。診断の code の期待値は DiffSh3CollectionInputs::ERRORS に、C0 の規則から手で固定している。
class SH3CollectionsDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3CollectionInputs
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  class << self
    def lbc = S.shared_c1_lbc

    def c0 = @c0 ||= H::Runners.memoize(S.c0_runner)

    def c1 = @c1 ||= H::Runners.memoize(S.c1_runner(lbc))

    def report(group)
      (@reports ||= {})[group] ||= H.compare(inputs(group), c0: c0, c1: c1, modes: [S::MODE])
    end

    def inputs(group)
      (@inputs ||= {})[group] ||= case group
                                  when :valid then S.collection_valid_inputs
                                  when :error then S.collection_error_inputs
                                  when :out then S.collection_unsupported_inputs
                                  when :examples then CASES::IN_SCOPE_FILES.map { |n| S.file_input(n) }
                                  when :rest then rest_files
                                  end
    end

    # #75 の範囲に残る examples と、この単位の範囲外の examples・stdlib(module・require・case などを使う。C1 は「未対応」と明示する)。
    def rest_files
      names = Dir.glob("{examples,stdlib}/**/*.lm", base: S::ROOT).sort
      core = DiffSh3Inputs::IN_SCOPE_FILES
      names -= core + CASES::IN_SCOPE_FILES + DiffSh3StructEnumInputs::IN_SCOPE_FILES +
               DiffSh3LoaderInputs::IN_SCOPE_FILES + DiffSh3DeferInputs::IN_SCOPE_FILES +
               DiffSh3GenericsInputs::IN_SCOPE_FILES + DiffSh3HostInputs::IN_SCOPE_FILES +
               DiffSh3HostInputs::STDLIB_ENTRIES
      names.map { |n| S.file_input(n, scope: :out) }
    end

    def input(group, name) = inputs(group).find { |i| i.name == name }

    def output_of(runner, input) = runner.call(S::MODE, input.path)
  end

  def c1_output(group, name) = self.class.output_of(self.class.c1, self.class.input(group, name))

  # 受け入れ条件1・4(spec 3節・7節 SH3): 文字列・Bytes・Array・Map の入力すべてで、C1 の .lbc が C0 とバイト一致する。
  def test_valid_programs_produce_byte_identical_lbc
    report = self.class.report(:valid)
    assert_equal CASES::VALID.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    CASES::VALID.each_key do |name|
      lbc, err, code = c1_output(:valid, name)
      assert_equal [0, ""], [code, err], name
      assert lbc.start_with?("{\n  \"format\": \"luma-bytecode\",\n"), name
    end
  end

  # 受け入れ条件1: 型の表(配列型表・Map型表・列挙型表 Option[T])が、使うときだけ、使った順で .lbc に書かれる(ADR 0017・0059・0061・0062)。
  def test_type_tables_are_written_when_used_and_in_emission_order
    self.class.report(:valid)
    tables = %w[arr_type_table_in_emission_order map_type_table_in_emission_order
                arr_pop_option_types_in_function_order str_literal].to_h do |n|
      [n, JSON.parse(c1_output(:valid, n).first)]
    end
    # 関数を定義順に出し、入れ子は内側の NEW_ARRAY が先(後置順)。引数にしか現れない Array[String] は、リテラルを作る位置で載る。
    assert_equal ["Array[Int]", "Array[Array[Int]]", "Array[String]", "Array[Bool]"],
                 tables.fetch("arr_type_table_in_emission_order")["array_types"]
    assert_equal ["Map[Int,Int]", "Map[String,Int]"], tables.fetch("map_type_table_in_emission_order")["map_types"]
    enum_names = tables.fetch("arr_pop_option_types_in_function_order")["enums"].map { |e| e["name"] }
    assert_equal ["Option[Int]", "Option[String]", "Option[Array[Int]]"], enum_names
    refute tables.fetch("str_literal").key?("map_types"), "Map を使わない .lbc に map_types を書かない(C0 と同じ)"
    assert_equal [], tables.fetch("str_literal")["array_types"]
  end

  # 単相化の順序: メソッドの結果 Option[V] は引数より先、組込み string_from_utf8 の Option[String] は引数より後(C0 の検査順)。
  def test_option_instances_follow_the_checking_order_of_c0
    self.class.report(:valid)
    names = lambda do |n|
      JSON.parse(c1_output(:valid, n).first)["enums"].map { |e| e["name"] }
    end
    assert_equal %w[Option[Int] Option[String]], names.call("bytes_string_from_utf8_arg_instantiates_first")
    assert_equal %w[Option[String] Option[Bool]], names.call("map_get_arg_instantiates_after_result")
  end

  # 受け入れ条件3: `examples/` のうち、この範囲(文字列・配列)のもの全件で、バイト一致する。
  def test_in_scope_examples_produce_byte_identical_lbc
    report = self.class.report(:examples)
    assert_equal CASES::IN_SCOPE_FILES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 受け入れ条件3: 残りの `examples/` と `stdlib/`(module・require・Host の組込み・ジェネリック関数などを使う。
  # defer・do ブロックは #80 で範囲内)は、この範囲外。C1 は一致を装わず
  # 「未対応」と明示して非0で終わる。#77 で範囲に入った例(構造体・列挙型・case・try のもの)は sh3_struct_enum_diff_test.rb が比べる。
  def test_files_outside_the_range_are_reported_unsupported
    out = self.class.inputs(:rest)
    # #78・#79・#80 で範囲に入った stdlib・examples は、sh3_loader_・sh3_generics_・sh3_defer_block_diff_test.rb が比べる。
    # 範囲が広がるたびに範囲外は減る(#86 で Host の組込み `host_*` が範囲に入り、`stdlib/` の全件と Host の組込みを使う例は
    # sh3_host_diff_test.rb が比べる。残りは `open_resource`・`close_resource` を使う例とジェネリックの境界を使う例の3件)ので、
    # 下限は空でないことの番人。
    assert_operator out.size, :>=, 3
    assert(out.any? { |i| i.name == "examples/defer.lm" })
    results = H.parallel_map(out.map { |i| [i] }) { |input| [input, self.class.output_of(self.class.c1, input)] }
    results.each do |input, (lbc, err, code)|
      assert_match UNSUPPORTED, err, input.name
      assert_equal ["", 2], [lbc, code], input.name
    end
  end

  # 受け入れ条件1: 型エラー(文字列・Bytes・Array・Map・Option[T] の型検査)の診断が C0 と一致する。stderr・終了コード2・.lbc なし。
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

  def test_error_catalog_covers_the_diagnostics_of_the_range
    codes = CASES::ERRORS.values.map(&:last).uniq
    %w[LUMA-T001 LUMA-T002 LUMA-T003 LUMA-T004 LUMA-T005 LUMA-T006 LUMA-T007 LUMA-T008 LUMA-T009 LUMA-T012 LUMA-T022
       LUMA-T024 LUMA-T025 LUMA-T044 LUMA-T069 LUMA-L003 LUMA-L004].each { |c| assert_includes codes, c }
  end

  # 受け入れ条件2: 範囲外の添字・bytes_get・bytes_slice などの trap の `run` 結果(stdout・stderr・終了コード)が C0 と一致する。
  # C0 の `exec` で、C0 の .lbc と C1 の .lbc を動かして比べる。trap は終了コード1で、診断 LUMA-R… が stderr に出る。
  def test_exec_results_and_traps_match
    self.class.report(:valid)
    results = CASES::EXEC.to_h do |name|
      [name, [self.class.c0, self.class.c1].map { |runner| exec_lbc_of(runner, name) }]
    end
    results.each { |name, (from_c0, from_c1)| assert_equal from_c0, from_c1, name }
    assert_traps(results)
    (CASES::EXEC - CASES::TRAPS).each { |name| assert_equal 0, results.fetch(name)[1].last, name }
  end

  def assert_traps(results)
    CASES::TRAPS.each do |name|
      stdout, stderr, code = results.fetch(name)[1]
      assert_equal [1, ""], [code, stdout], name
      assert_match(/error\[LUMA-R\d+\]/, stderr, name)
    end
  end

  # `run`(C0 の既定経路の AST 実行)でも、C1 が作った .lbc の `exec` 結果と同じ(値の一致の参照)。
  def test_exec_of_c1_lbc_matches_run_of_the_source
    self.class.report(:valid)
    %w[arr_push_set_len map_insertion_order_keys combo_word_lengths interp_each_displayable_type
       trap_array_index_out_of_range].each do |name|
      path = self.class.input(:valid, name).path
      # `run` は診断にソースのパスを付け、`exec` は .lbc に埋め込んだ basename を付ける。それ以外(stdout・終了コード)は同じ。
      from_run = run_luma("run", path).map { |v| v.is_a?(String) ? v.gsub("#{File.dirname(path)}/", "") : v }
      assert_equal from_run, exec_lbc_of(self.class.c1, name), name
    end
  end

  def exec_lbc_of(runner, name)
    lbc = self.class.output_of(runner, self.class.input(:valid, name)).first
    Dir.mktmpdir do |dir|
      file = File.join(dir, "#{name}.lbc")
      File.binwrite(file, lbc)
      run_luma("exec", file)
    end
  end

  # 受け入れ条件(範囲外の明示): 範囲外の構文(Option 型の注釈・host_* 組込み・do ブロック・case など)は「未対応」と表示して非0。
  # 表示は、最初に見つかった範囲外の構文を指す。
  def test_out_of_scope_syntax_is_reported_unsupported_naming_the_first_construct
    report = self.class.report(:out)
    assert_equal CASES::UNSUPPORTED.size, report.results.size
    assert_equal CASES::UNSUPPORTED.size, report.count(:out_of_scope), report.to_s
    CASES::UNSUPPORTED.each do |name, (_text, what)|
      lbc, err, code = c1_output(:out, name)
      assert_equal ["", 2], [lbc, code], name
      assert_match UNSUPPORTED, err, name
      assert_includes err[UNSUPPORTED, :what], what, name
      assert_includes err[UNSUPPORTED, :where], "#{name}.lm:", name
    end
  end

  # 受け入れ条件6: C1 の build の実行が、Ruby 製の Resolver・TypeChecker・Compiler・Loader・Lexer・Parser を読み込まない
  # (文字列・配列・Map を含む入力でも)。Verifier(と読込み側の Serializer・VM)は、C1 自身の .lbc を exec するための実行基盤なので読み込まれる。
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    out_list, *argv = ARGV
    Luma::CLI.new(argv, stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out_list, $LOADED_FEATURES.join("\n"))
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  def test_c1_build_of_collections_does_not_load_ruby_compiler_parts
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, <<~'LUMA')
        def main: Int
          xs = [1, 2]
          m = Map[String, Int]()
          m.set("a", xs.len())
          bytesize("a#{m.len()}")
        end
      LUMA
      out = File.join(dir, "p.lbc")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", src, "-o", out)
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      assert_includes files, "luma/bytecode/verifier.rb"
      assert_includes File.read(out), "\"map_types\""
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

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #80(SH3: defer と do ブロック(最小閉包)のコンパイル): C1 の `build <file> -o <out.lbc>` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(差分テスト)、設計書3.4(defer)・3.6(do ブロック)、
# ADR 0016・0020・0021・0079・0088・0093〜0096・0100・0101。比べるもの: .lbc のバイト列(DEFER・MAKE_BLOCK・CALL_BLOCK・ブロック型表・命令)、
# 診断と警告(code・位置・文言)、終了コード、`exec` した結果と trap。診断の code の期待値は DiffSh3DeferInputs::ERRORS に、C0 の規則から手で固定している。
class SH3DeferBlockDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3DeferInputs
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  GROUP_SOURCES = { valid: :defer_valid_inputs, warning: :defer_warning_inputs, error: :defer_error_inputs,
                    out: :defer_unsupported_inputs }.freeze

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

  def lbc_json(name) = JSON.parse(c1_output(:valid, name).first)

  def ops_of(name) = lbc_json(name)["instructions"].map { |i| [i["op"], i["operand"]] }

  # 受け入れ条件1・4(spec 3節・7節 SH3): defer・do ブロックの入力すべてで、C1 の .lbc が C0 とバイト一致する。
  def test_valid_programs_produce_byte_identical_lbc
    report = self.class.report(:valid)
    assert_equal CASES::VALID.size + CASES::VALID_TRAPS.size, report.results.size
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

  # 受け入れ条件1(ADR 0020): defer の展開位置と命令列。`DEFER 終端`(終端は DEFER_END の添字)、本体、POP(値を捨てる)、DEFER_END、
  # そして式としての Unit(CONST)。本体は関数の命令列の途中に置き、登録の逆順に実行するのは VM の仕事。
  def test_defer_is_expanded_in_place_as_defer_body_pop_defer_end_unit
    self.class.report(:valid)
    ops = ops_of("df_basic_runs_at_exit")
    start = ops.index { |op, _| op == "DEFER" }
    refute_nil start
    finish = ops[start][1]
    assert_equal "DEFER_END", ops[finish][0]
    assert_equal "POP", ops[finish - 1][0]
    assert_equal "CONST", ops[finish + 1][0]
    assert_equal "POP", ops[finish + 2][0], "式文として値を捨てる"
    assert_equal(1, ops.count { |op, _| op == "DEFER" })
  end

  # 受け入れ条件1: 3つの defer は、登録した順に3組の DEFER..DEFER_END になる(LIFO は VM)。
  def test_each_defer_statement_makes_its_own_pair
    self.class.report(:valid)
    ops = ops_of("df_lifo_three").map(&:first)
    assert_equal 3, ops.count("DEFER")
    assert_equal 3, ops.count("DEFER_END")
  end

  # 受け入れ条件1(ADR 0021): do ブロックは `MAKE_BLOCK [終端, ブロック型表の添字]`、引数を最後から STORE_LOCAL、本体、BLOCK_END。
  # 呼出し `block(x)` は `CALL_BLOCK [slot, 引数の個数]`。
  def test_do_block_is_make_block_params_body_block_end_and_calls_are_call_block
    self.class.report(:valid)
    ops = ops_of("bk_two_parameter_block")
    make = ops.index { |op, _| op == "MAKE_BLOCK" }
    finish, type_index = ops[make][1]
    assert_equal "BLOCK_END", ops[finish][0]
    assert_equal 0, type_index
    assert_equal(%w[STORE_LOCAL STORE_LOCAL], ops[make + 1, 2].map(&:first))
    assert_operator ops[make + 1][1], :>, ops[make + 2][1], "最後の引数から取る(slot は積んだ順の逆)"
    assert_includes ops, ["CALL_BLOCK", [1, 2]]
  end

  # 受け入れ条件1(ADR 0021): ブロック型表は MAKE_BLOCK を出した順に並び、同じ型は共有する。名前は `Fn[引数の型,...,戻り型]`。
  # 内側のブロックは、外側より先に表に載る(本体を出した後に添字を決める)。
  def test_block_type_table_is_in_emission_order_and_shared
    self.class.report(:valid)
    assert_equal %w[Fn[Int,Int,Unit] Fn[Int,Int]], lbc_json("bk_block_types_table_order_and_sharing")["block_types"]
    assert_equal ["Fn[Int]"], lbc_json("bk_no_parameter_block")["block_types"]
    assert_equal ["Fn[Int,Unit]"], lbc_json("bk_each_over_array")["block_types"]
  end

  # 受け入れ条件1(ADR 0021): 関数表の仮引数の型に、ブロックの関数型が `Fn[...]` で載る。
  def test_function_table_names_the_block_parameter_type
    self.class.report(:valid)
    fns = lbc_json("bk_map_like_returns_value")["functions"]
    assert_equal ["Array[Int]", "Int", "Fn[Int,Int]"], fns.first["params"]
  end

  # 受け入れ条件1(ADR 0021): `array.each do |x| ... end` は、配列・閉包・添字を隠し slot に置き、長さを反復のたびに読む(`ARRAY_LEN`)。
  def test_each_is_a_loop_over_hidden_slots_with_len_read_every_iteration
    self.class.report(:valid)
    ops = ops_of("bk_each_over_array").map(&:first)
    assert_includes ops, "ARRAY_LEN"
    assert_includes ops, "CALL_BLOCK"
    assert_includes ops, "INDEX_GET"
    assert_equal 1, ops.count("JUMP_IF_FALSE")
  end

  # 受け入れ条件2: 型エラー・誤用の診断(defer・ブロック・関数型)が C0 と一致する。stderr・終了コード2・.lbc なし。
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

  # 受け入れ条件2: 範囲の診断が、defer・ブロックの規則を一通り覆う。
  def test_error_catalog_covers_the_diagnostics_of_the_range
    codes = CASES::ERRORS.values.map(&:last).uniq
    %w[LUMA-T001 LUMA-T002 LUMA-T003 LUMA-T004 LUMA-T005 LUMA-T009 LUMA-T012 LUMA-T020 LUMA-T027 LUMA-T028 LUMA-T029
       LUMA-T040 LUMA-T041 LUMA-T042 LUMA-T043 LUMA-T044].each { |c| assert_includes codes, c }
  end

  # 受け入れ条件2(#50 の不変条件): ブロックの中の外側ローカルへの型違いの代入は T004(関数が呼ぶブロックでも `each` でも、defer でも)。
  def test_assignment_to_an_outer_local_with_another_type_is_rejected_inside_blocks_and_defer
    %w[t004_block_assigns_wrong_type_to_outer_local t004_block_assigns_wrong_type_in_a_user_block
       t004_defer_assigns_wrong_type_to_outer_local].each do |name|
      _lbc, err, status = c1_output(:error, name)
      assert_equal 2, status, name
      assert_match(/error\[LUMA-T004\]: cannot assign \w+ to '\w+' of type \w+/, err, name)
    end
  end

  # 受け入れ条件2(ADR 0021): ブロック引数が同名のローカルを隠すと LUMA-W003 の警告。検査は止まらず、.lbc も C0 と一致する。
  def test_warnings_match_c0_and_do_not_stop_the_build
    report = self.class.report(:warning)
    assert_equal CASES::WARNINGS.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    CASES::WARNINGS.each do |name, (_text, code)|
      lbc, err, status = c1_output(:warning, name)
      assert_equal 0, status, name
      assert_includes err, "warning[#{code}]", name
      assert_equal 1, err.lines.size, name
      assert lbc.start_with?("{\n"), name
    end
  end

  # 受け入れ条件3: `exec` した結果(defer の実行順・ブロックの値・外側ローカルの更新)と trap が、C0 が作った .lbc の `exec` と同じ。
  def test_exec_results_and_traps_match
    self.class.report(:valid)
    results = CASES::EXEC.to_h do |name|
      [name, [self.class.c0, self.class.c1].map { |runner| exec_lbc_of(runner, name) }]
    end
    results.each { |name, (from_c0, from_c1)| assert_equal from_c0, from_c1, name }
    check_exec_outcomes(results)
  end

  def check_exec_outcomes(results)
    CASES::TRAPS.each do |name|
      stdout, stderr, code = results.fetch(name)[1]
      assert_equal [1, ""], [code, stdout], name
      assert_match(/error\[LUMA-R\d+\]/, stderr, name)
    end
    (CASES::EXEC - CASES::TRAPS).each { |name| assert_equal 0, results.fetch(name)[1].last, name }
  end

  # 受け入れ条件3(設計書3.4): defer は登録と逆の順に実行される。値は C0 の `run`(参照評価器)と同じで、手で固定した期待値でも確かめる。
  EXPECTED_EXIT_VALUES = { "df_lifo_three" => "321", "df_basic_runs_at_exit" => "701",
                           "df_registered_in_while_loop" => "3210", "df_runs_on_try_early_err" => "120",
                           "bk_nested_blocks" => "99", "bk_each_over_array" => "60",
                           "bk_map_like_returns_value" => "80", "bk_block_in_defer_body" => "105121" }.freeze

  def test_exec_of_c1_lbc_gives_the_values_fixed_by_the_rules_of_defer_and_blocks
    self.class.report(:valid)
    EXPECTED_EXIT_VALUES.each do |name, value|
      stdout, stderr, code = exec_lbc_of(self.class.c1, name)
      assert_equal [value, "", 0], [stdout.strip, stderr, code], name
    end
  end

  # `run`(C0 の既定経路の AST 実行)でも、C1 が作った .lbc の `exec` 結果と同じ。
  def test_exec_of_c1_lbc_matches_run_of_the_source
    self.class.report(:valid)
    %w[df_runs_on_early_return bk_each_nested_in_each bk_defer_in_function_that_takes_a_block].each do |name|
      path = self.class.input(:valid, name).path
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

  # ADR 0108(ADR 0100 決定5を置き換え): C1 の build は defer・ブロックの命令・型の表も検証して書き出す。C0 の `luma verify` は全件受理する。
  # その代わり、C1 が書いた .lbc は、C0 の Verifier(`luma verify`)が全件受理する。
  def test_lbc_written_by_c1_is_accepted_by_the_verifier_of_c0
    self.class.report(:valid)
    CASES::VALID.each_key do |name|
      lbc = c1_output(:valid, name).first
      Dir.mktmpdir do |dir|
        file = File.join(dir, "#{name}.lbc")
        File.binwrite(file, lbc)
        out, err, code = run_luma("verify", file)
        assert_equal [0, ""], [code, err], "#{name}: #{err}"
        assert_match(/\Aok: verified \d+ instructions/, out, name)
      end
    end
  end

  # ADR 0108(ADR 0100 決定5・ADR 0101 決定6を置き換え): C1 の `verify` は、defer・ブロックの命令・ブロック型表・関数型の仮引数を含む .lbc を、
  # 「未対応」とせず検証し、C0 の `verify` と同じく受理する(合格の1行まで同じ)。
  def test_c1_verify_accepts_defer_and_block_lbc_like_c0
    self.class.report(:valid)
    %w[df_basic_runs_at_exit bk_two_parameter_block
       bk_function_with_a_block_parameter_never_given_a_block].each do |name|
      lbc = c1_output(:valid, name).first
      Dir.mktmpdir do |dir|
        file = File.join(dir, "#{name}.lbc")
        File.binwrite(file, lbc)
        out, err, status = Open3.capture3(*H::Runners.ruby_cmd, "exec", self.class.lbc, "--", "verify", file, chdir: S::ROOT)
        expected_out, expected_err, expected_code = run_luma("verify", file)
        assert_equal [expected_out, expected_err, expected_code], [out, err, status.exitstatus], name
        assert_equal 0, status.exitstatus, name
        refute_match(/未対応/, err, name)
      end
    end
  end

  # 受け入れ条件1: `examples/` のうち、この範囲(defer・do ブロック)のもの全件で、バイト一致する。
  def test_in_scope_examples_produce_byte_identical_lbc
    report = self.class.report(:examples)
    assert_equal CASES::IN_SCOPE_FILES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 受け入れ条件(範囲外の明示): 範囲外の構文(ジェネリック関数・Host の組込み・module)は「未対応」と表示して非0。defer・do ブロックの中も見る。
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

  # `defer` と `do` ブロックを含む入力が「範囲外」ではなく範囲内として扱われる(未対応の表示に出ない)。
  def test_defer_and_do_block_are_no_longer_reported_unsupported
    %w[df_basic_runs_at_exit bk_each_over_array].each do |name|
      _lbc, err, code = c1_output(:valid, name)
      assert_equal [0, ""], [code, err], name
    end
  end

  # 受け入れ条件6: C1 の build の実行が、Ruby 製の Resolver・TypeChecker・Compiler・Loader・Lexer・Parser を読み込まない
  # (defer・do ブロックを含む入力でも)。Verifier(と読込み側の Serializer・VM)は、C1 自身の .lbc を exec するための実行基盤。
  FEATURE_SCRIPT = <<~'RUBY'
    require "luma"
    require "stringio"
    out_list, *argv = ARGV
    Luma::CLI.new(argv, stdout: StringIO.new, stderr: StringIO.new, stdin: StringIO.new).run
    File.write(out_list, $LOADED_FEATURES.join("\n"))
  RUBY

  COMPILER_PARTS = %r{\Aluma/(lexer|parser|resolver|resolver_names|type_checker|typecheck|compiler|loader|ast|
                              ast_printer|hir|mir|interfaces)(\.rb|/)}x

  NO_RUBY_COMPILER_SOURCE = <<~LUMA
    def each_to(n: Int, f: (Int) -> Unit): Unit
      i = 0
      while i < n
        f(i)
        i = i + 1
      end
    end
    def main: Int
      acc: Array[Int] = []
      defer do
        acc.push(1)
      end
      total = 0
      each_to(3) do |i|
        total = total + i
      end
      [1, 2].each do |x|
        total = total + x
      end
      total
    end
  LUMA

  def test_c1_build_of_defer_and_blocks_does_not_load_ruby_compiler_parts
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, NO_RUBY_COMPILER_SOURCE)
      out = File.join(dir, "p.lbc")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", src, "-o", out)
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      text = File.read(out)
      %w[DEFER MAKE_BLOCK CALL_BLOCK BLOCK_END].each { |op| assert_includes text, "\"#{op}\"" }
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

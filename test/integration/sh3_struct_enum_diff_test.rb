# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #77(SH3: 構造体・列挙型・case/in・Option/Result・try のコンパイル): C1 の `build <file> -o <out.lbc>` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(差分テスト)、ADR 0013・0016・0018・0019・0079・
# 0088・0093〜0096・0100。比べるもの: .lbc のバイト列(構造体表・列挙型表・命令・定数表)、診断と警告(code・位置・文言)、終了コード、
# `exec` した結果と trap。診断の code の期待値は DiffSh3StructEnumInputs::ERRORS に、C0 の規則から手で固定している。
class SH3StructEnumDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3StructEnumInputs
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  GROUP_SOURCES = { valid: :struct_enum_valid_inputs, limit: :struct_enum_limit_inputs,
                    warning: :struct_enum_warning_inputs, error: :struct_enum_error_inputs,
                    out: :struct_enum_unsupported_inputs }.freeze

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

  # 受け入れ条件1・3(spec 3節・7節 SH3): 構造体・列挙型・case/in・Option/Result・try の入力すべてで、C1 の .lbc が C0 とバイト一致する。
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

  # 受け入れ条件1(ADR 0016・0019、T022): 単相化の上限 128 は、ジェネリックな具体的な型(Option・Result)だけを数える。ユーザーの列挙型は
  # 数えない。128 個ちょうど(+ユーザーの列挙型 2 個)は通り、129 個目で T022(ERRORS の t022_... が C0 と一致)。
  def test_instance_limit_counts_only_generic_instances
    report = self.class.report(:limit)
    assert_equal report.results.size, report.count(:match), report.to_s
    enums = JSON.parse(self.class.output_of(self.class.c1, self.class.inputs(:limit).first).first)["enums"]
    assert_equal 130, enums.size
    assert_equal(%w[E1 E2], enums.first(2).map { |e| e["name"] })
  end

  # 受け入れ条件1: 構造体表は宣言順(ADR 0013)、フィールドは宣言順で型の名前つき。
  def test_struct_table_follows_declaration_order
    self.class.report(:valid)
    assert_equal(%w[Second First], lbc_json("st_two_structs_table_order")["structs"].map { |s| s["name"] })
    rec = lbc_json("st_field_types_and_table_order")["structs"].first
    assert_equal "Rec", rec["name"]
    assert_equal([%w[name String], %w[ok Bool], %w[data Bytes], %w[xs Array[Int]], %w[m Map[String,Int]], %w[u Unit]],
                 rec["fields"].map { |f| [f["name"], f["type"]] })
    assert_equal [], lbc_json("en_unit_variants")["structs"]
  end

  # 受け入れ条件1(ADR 0018・0019): 列挙型表は、宣言順に作り(ユーザーの列挙型が先、その payload の中のジェネリックな型は作る時点)、
  # 構造体のフィールドの型は列挙型より後、本体の使用はさらに後。コンストラクタ名・payload の型の名前つき。
  def test_enum_table_follows_instantiation_order_with_variants
    self.class.report(:valid)
    names = ->(n) { lbc_json(n)["enums"].map { |e| e["name"] } }
    assert_equal %w[B2 A2], names.call("en_constructors_two_enums_table_order")
    assert_equal ["Holder", "Option[Int]", "Result[Bool,String]", "Option[String]"],
                 names.call("op_enum_payload_with_option_table_order")
    assert_equal ["Option[Int]", "Option[Option[Int]]", "Result[Option[Int],String]"],
                 names.call("op_nested_generics_table_order")
  end

  # 受け入れ条件1: 変種の名前とペイロードの型(宣言順)が列挙型表に載る。
  def test_enum_table_lists_variants_with_payload_types
    self.class.report(:valid)
    pairs = ->(e) { e["variants"].map { |v| [v["name"], v["fields"]] } }
    shape = lbc_json("en_payload_and_binding")["enums"].first
    assert_equal "Shape", shape["name"]
    assert_equal([["Circle", ["Int"]], ["Rect", %w[Int Int]], ["Empty", []]], pairs.call(shape))
    result = lbc_json("op_result_ok_err")["enums"].first
    assert_equal([["Ok", ["Int"]], ["Err", ["String"]]], pairs.call(result))
  end

  # 受け入れ条件1(ADR 0018): タグ(コンストラクタの宣言順の添字)とペイロードの命令。Circle=0・Rect=1・Empty=2、Rect の2番目の
  # フィールドの取り出しは [列挙型の添字, 変種の添字, 位置]、case の最後の腕は判定を省く(網羅済み)。
  def test_variant_tags_payload_fields_and_last_arm_without_test
    self.class.report(:valid)
    ops = lbc_json("en_payload_and_binding")["instructions"].map { |i| [i["op"], i["operand"]] }
    assert_includes ops, ["NEW_VARIANT", [0, 0]]
    assert_includes ops, ["NEW_VARIANT", [0, 1]]
    assert_includes ops, ["NEW_VARIANT", [0, 2]]
    assert_includes ops, ["GET_VARIANT_FIELD", [0, 1, 1]]
    assert_equal 2, ops.count { |op, _| op == "IS_VARIANT" }, "3つの腕のうち、最後の腕は判定しない(関数 area の2回分)"
  end

  # 受け入れ条件1(設計書3.6、ADR 0019): try は Ok の中身を取り出し、Err は関数の戻り型の Err として作り直して RETURN_UNWIND で返る。
  def test_try_compiles_to_an_early_return_with_unwind
    self.class.report(:valid)
    ops = lbc_json("op_try_in_the_middle_of_an_expression")["instructions"].map { |i| i["op"] }
    assert_operator ops.count("RETURN_UNWIND"), :>=, 2
    assert_includes ops, "GET_VARIANT_FIELD"
  end

  # 受け入れ条件1: 型エラー・宣言の診断(構造体・列挙型・case/in・Option/Result・try)が C0 と一致する。stderr・終了コード2・.lbc なし。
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
    %w[LUMA-T001 LUMA-T002 LUMA-T003 LUMA-T004 LUMA-T005 LUMA-T007 LUMA-T008 LUMA-T009 LUMA-T012 LUMA-T013 LUMA-T014
       LUMA-T015 LUMA-T016 LUMA-T017 LUMA-T018 LUMA-T019 LUMA-T021 LUMA-T022 LUMA-T024 LUMA-T026 LUMA-T046
       LUMA-P003].each { |c| assert_includes codes, c }
  end

  # 受け入れ条件1(ADR 0016・0018): 警告(LUMA-W001 束縛が同名のローカルを隠す・LUMA-W002 到達できない else)が、検査を止めずに
  # stderr へ出る。内容(位置・文言)は C0 と一致し、.lbc も C0 と一致する。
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

  # 受け入れ条件3: exec した結果と trap(case の腕の中の0除算、構造体の配列フィールドの添字、try の後の0除算)が C0 と一致する。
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

  # `run`(C0 の既定経路の AST 実行)でも、C1 が作った .lbc の `exec` 結果と同じ(値の一致の参照)。
  def test_exec_of_c1_lbc_matches_run_of_the_source
    self.class.report(:valid)
    %w[en_payload_and_binding op_try_chain_and_early_err st_arguments_evaluated_left_to_right].each do |name|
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

  # ADR 0100: C1 の Verifier は構造体・列挙型の命令を未対応として検証せずに書き出す(C0 の build も検証しない)。その代わり、C1 が
  # 書いた .lbc は、C0 の Verifier(`luma verify`)が全件受理する。
  def test_lbc_written_by_c1_is_accepted_by_the_verifier_of_c0
    self.class.report(:valid)
    names = CASES::VALID.keys.first(10) + CASES::VALID.keys.last(10)
    names.each do |name|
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

  # 受け入れ条件3: `examples/` のうち、この範囲(構造体・列挙型・case・Option/Result・try)のもの全件で、バイト一致する。
  def test_in_scope_examples_produce_byte_identical_lbc
    report = self.class.report(:examples)
    assert_equal CASES::IN_SCOPE_FILES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 受け入れ条件(範囲外の明示): 範囲外の構文(ジェネリックな enum・Host の組込み・module・require。defer・do ブロックは #80 で範囲内)は
  # 「未対応」と表示して非0。表示は最初に見つかった範囲外の構文を指し、case の腕・構造体の初期値・try の中も見る。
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
  # (構造体・列挙型・case・try を含む入力でも)。Verifier(と読込み側の Serializer・VM)は、C1 自身の .lbc を exec するための実行基盤。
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
    struct P
      x: Int
    end
    def f(n: Int): Result[Int, String]
      if n > 0
        Ok(n)
      else
        Err("neg")
      end
    end
    def g(n: Int): Result[P, String]
      v = try(f(n))
      Ok(P.new(x: v))
    end
    def main: Int
      case g(2)
      in Ok(p)
        p.x
      in Err(_)
        0
      end
    end
  LUMA

  def test_c1_build_of_structs_and_enums_does_not_load_ruby_compiler_parts
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, NO_RUBY_COMPILER_SOURCE)
      out = File.join(dir, "p.lbc")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", src, "-o", out)
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      assert_includes File.read(out), "\"RETURN_UNWIND\""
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

# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "sh3_helpers"

# Issue #79(SH3: ジェネリック関数の単相化と interface/impl のコンパイル。境界 `[T: Iface]` は範囲外): C1 の `build <file> -o <out.lbc>` を、C0 と比べる。
# 根拠: docs/spec/self_hosting.md 3節(決定的な出力)・4節(サブセット)・7節 SH3・8節(差分テスト)、ADR 0006 第3節・0016 第3節・0022・0026・0079・
# 0088・0093〜0096・0100・0103。比べるもの: .lbc のバイト列(関数表の順序と名前 `f[Int]`・`Type@Iface.method`、命令、型の表)、診断と警告
# (code・位置・文言)、終了コード、`exec` した結果と trap。診断の code の期待値は DiffSh3GenericsInputs::ERRORS に、C0 の規則から手で固定している。
class SH3GenericsDiffTest < Minitest::Test # rubocop:disable Metrics/ClassLength -- 仕様の項目ごとに1テスト(対応表)
  include LumaTestHelper

  H = DiffHarness
  S = SH3Helpers
  CASES = DiffSh3GenericsInputs
  UNSUPPORTED = /\Aluma: build は C1 では未対応です\((?<where>[^()\n]*:\d+:\d+: (?<what>[^\n]*))\)\n\z/

  GROUP_SOURCES = { valid: :generics_valid_inputs, warning: :generics_warning_inputs,
                    error: :generics_error_inputs, out: :generics_unsupported_inputs }.freeze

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

  def function_names(name) = lbc_json(name)["functions"].map { |f| f["name"] }

  # 受け入れ条件1・5(spec 3節・7節 SH3): ジェネリック関数・interface/impl の入力すべてで、C1 の .lbc が C0 とバイト一致する。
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

  # 受け入れ条件1(ADR 0022): 特殊化は、呼出しを検査した順に、普通の関数の後ろへ並ぶ(関数名 `f[Int]`。型引数はカンマ区切りで空白なし)。
  # 同じ型引数の特殊化は1つに共有され、使われないジェネリック関数は関数表に載らない。
  def test_instances_follow_the_plain_functions_in_first_use_order
    self.class.report(:valid)
    assert_equal %w[main helper twice[Int] twice[Bool]], function_names("g_instance_table_order_follows_first_use")
    assert_equal %w[main], function_names("g_unused_generic_adds_no_function")
    assert_equal %w[main id[Int]], function_names("g_same_instance_is_shared")
    assert_equal %w[main second[Int,Bool] first[Int,String] second[String,Int]], function_names("g_two_type_params")
    assert_equal %w[a main id[Bool] id[Int] id[String]], function_names("g_instance_from_a_plain_function_and_main")
  end

  # 受け入れ条件1: 特殊化が別の特殊化を作るときの順序は、検査待ちの先入れ先出し(幅優先)。main が h[Int]・g[Bool]・f[String] を作り、
  # h[Int] が g[Int]、g[Bool] が f[Bool]、g[Int] が f[Int] を作る。
  def test_nested_instances_follow_the_first_in_first_out_check_order
    self.class.report(:valid)
    assert_equal %w[main h[Int] g[Bool] f[String] g[Int] f[Bool] f[Int]],
                 function_names("g_generic_calls_generic_instances_follow_check_order")
    assert_equal ["main", "id[Array[Int]]", "id[Map[String,Int]]", "id[Option[Int]]"],
                 function_names("g_nested_and_collection_type_args")
  end

  # 受け入れ条件1: 型引数に Option を使うと、列挙型表に Option[Int] が載る(特殊化の署名を解決した時点)。型パラメータを不透明な型にした検査の
  # 副作用(Option[T] など)は、表に残らない。
  def test_opaque_type_checks_leave_no_trace_in_the_enum_table
    self.class.report(:valid)
    assert_equal(["Option[Int]"], lbc_json("g_option_and_default_value")["enums"].map { |e| e["name"] })
    assert_equal [], lbc_json("g_unused_generic_adds_no_function")["enums"]
  end

  # 受け入れ条件3(ADR 0026): impl のメソッドは `Type@Iface.method` という通常の関数になり、普通の関数の後ろ・特殊化の前に並ぶ(impl が
  # 先に書かれていても)。メソッド呼出しは、その関数への CALL(引数は self が先頭)になる。
  def test_impl_methods_are_lowered_after_the_plain_functions_and_before_instances
    self.class.report(:valid)
    assert_equal %w[helper main Rect@Shape.area], function_names("i_impl_methods_follow_plain_functions_in_the_table")
    assert_equal %w[main Pipe@Reader.read Pipe@Writer.write Other@Reader.read],
                 function_names("i_two_interfaces_on_one_type_and_two_types_on_one")
    assert_equal %w[main Box@Get.get id[Int] id[Box]], function_names("i_generic_instance_created_inside_a_method")
    assert_includes lbc_json("i_struct_method_basic")["instructions"].map { |i| i["op"] }, "CALL"
  end

  # 受け入れ条件3: メソッドの署名(self が先頭の仮引数の型・戻り型)が関数表に載る。
  def test_method_signatures_carry_self_first
    self.class.report(:valid)
    area = lbc_json("i_struct_method_basic")["functions"].find { |f| f["name"] == "Rect@Shape.area" }
    assert_equal ["Rect"], area["params"]
    assert_equal "Int", area["return_type"]
    scale = lbc_json("i_method_calls_method_and_takes_arguments")["functions"].find do |f|
      f["name"] == "Rect@Shape.scale"
    end
    assert_equal %w[Rect Int], scale["params"]
  end

  # 受け入れ条件1・2(ADR 0006・0022): 特殊化の総数は 256 まで。256 個ちょうどは上限に達せず(その後の型エラー T001 に進む)、257 個目は T022。
  # 両方とも C0 と一致する(ERRORS の名前の入力。呼出しの後ろに型エラーを置くので、特殊化の本体の検査・コード生成の前に止まる)。
  def test_instance_limit_boundary
    self.class.report(:error)
    exact = c1_output(:error, "t001_after_exactly_256_instances_the_limit_is_not_reached")
    over = c1_output(:error, "t022_more_than_256_instances")
    assert_includes exact[1], "error[LUMA-T001]"
    assert_includes over[1], "error[LUMA-T022]"
    assert_equal 257, CASES.distinct_types(257).uniq.size
    assert_equal 256, CASES::ERRORS.fetch("t001_after_exactly_256_instances_the_limit_is_not_reached").first.scan(/^f\[/).size
  end

  # 受け入れ条件2・3: 診断(型引数の個数・不一致・未解決・宣言・インターフェースの適合・メソッドの解決)が C0 と一致する。
  # stderr・終了コード2・.lbc なし。最初の診断だけを出す。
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
    %w[LUMA-T001 LUMA-T002 LUMA-T005 LUMA-T007 LUMA-T009 LUMA-T012 LUMA-T022 LUMA-T023 LUMA-T024 LUMA-T045 LUMA-T060
       LUMA-T061 LUMA-T062 LUMA-T063 LUMA-T064 LUMA-T065 LUMA-T066 LUMA-T067 LUMA-T068].each do |c|
      assert_includes codes,
                      c
    end
  end

  # 受け入れ条件2(ADR 0022): T009 の文言は、特殊化の名前(`id[Int]`)で関数を指す。T022(多相再帰・深さ・総数)は別々の文言。
  def test_instance_names_appear_in_the_messages_of_c1
    self.class.report(:error)
    assert_includes c1_output(:error, "t009_wrong_number_of_arguments_names_the_instance")[1],
                    "function 'id[Int]' takes 1 argument(s)"
    assert_includes c1_output(:error, "t022_polymorphic_self_call")[1], "polymorphic recursion is not supported"
    assert_includes c1_output(:error, "t022_mutual_recursion_exceeds_the_depth_limit")[1], "depth limit exceeded"
    assert_includes c1_output(:error, "t022_more_than_256_instances")[1], "more than 256 specializations"
  end

  # 受け入れ条件1(C0 の warnings.uniq!): 同じ警告は、不透明な型の検査と各特殊化で重複しても1つだけ出る。.lbc も C0 と一致する。
  def test_warnings_are_deduplicated_across_validation_and_instances
    report = self.class.report(:warning)
    assert_equal CASES::WARNINGS.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
    CASES::WARNINGS.each do |name, (_text, code, lines)|
      lbc, err, status = c1_output(:warning, name)
      assert_equal 0, status, name
      assert_includes err, "warning[#{code}]", name
      assert_equal lines, err.lines.size, name
      assert lbc.start_with?("{\n"), name
    end
  end

  # 受け入れ条件5: exec した結果と trap(ジェネリック関数・メソッドの中の0除算)が C0 と一致する。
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
    %w[g_generic_calls_generic_instances_follow_check_order i_method_chain_and_field_receiver
       i_two_interfaces_on_one_type_and_two_types_on_one].each do |name|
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

  # ADR 0100 決定5(ADR 0103 で継続): C1 の Verifier は範囲外の命令・表を未対応として検証せずに書き出す。その代わり、C1 が書いた .lbc は、
  # C0 の Verifier(`luma verify`)が受理する(関数名 `f[Int]`・`Type@Iface.method` を含む)。
  def test_lbc_written_by_c1_is_accepted_by_the_verifier_of_c0
    self.class.report(:valid)
    %w[g_id_basic g_generic_calls_generic_instances_follow_check_order g_two_type_params i_struct_method_basic
       i_two_interfaces_on_one_type_and_two_types_on_one i_generic_instance_created_inside_a_method].each do |name|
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

  # 受け入れ条件1: `examples/` のうち、この範囲(ジェネリック関数・interface/impl)のもの全件で、バイト一致する。
  def test_in_scope_examples_produce_byte_identical_lbc
    report = self.class.report(:examples)
    assert_equal CASES::IN_SCOPE_FILES.size, report.results.size
    assert_equal report.results.size, report.count(:match), report.to_s
  end

  # 受け入れ条件4(ADR 0080・0087、#79): 境界つきの入力は「未対応」と表示して非0(成功を装わない)。.lbc は作らない。範囲外の構文(ジェネリックな
  # enum・defer・do ブロック)も同様。表示は最初に見つかった範囲外を指す。
  def test_bounded_type_parameters_and_other_out_of_scope_syntax_are_reported_unsupported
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

  # 受け入れ条件4: 境界の位置を指す(`def f[T: Show]` の def の先頭)。
  def test_bounded_input_names_the_definition
    err = c1_output(:out, "bounded_type_parameter")[1]
    assert_includes err, "bounded_type_parameter.lm:4:1:"
    assert_includes err, "境界つき型パラメータ"
  end

  # 受け入れ条件7: C1 の build の実行が、Ruby 製の Resolver・TypeChecker・Compiler・Loader・Lexer・Parser・interfaces を読み込まない
  # (ジェネリック関数・interface/impl を含む入力でも)。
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
    interface Get
      def get: Int
    end
    struct B
      v: Int
    end
    impl Get for B
      def get: Int
        self.v
      end
    end
    def id[T](x: T): T
      x
    end
    def main: Int
      id[B](B.new(v: 4)).get() + id[Int](1)
    end
  LUMA

  def test_c1_build_of_generics_and_interfaces_does_not_load_ruby_compiler_parts
    Dir.mktmpdir do |dir|
      src = File.join(dir, "p.lm")
      File.write(src, NO_RUBY_COMPILER_SOURCE)
      out = File.join(dir, "p.lbc")
      files = loaded_features_of("exec", self.class.lbc, "--", "build", src, "-o", out)
      assert_empty files.grep(COMPILER_PARTS)
      assert_includes files, "luma/vm.rb"
      assert_includes File.read(out), "\"id[B]\""
      assert_includes File.read(out), "\"B@Get.get\""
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

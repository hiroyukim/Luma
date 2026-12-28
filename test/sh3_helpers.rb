# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"
require "diff_harness"
require "diff_sh3_inputs"
require "diff_sh3_collections_inputs"
require "diff_sh3_struct_enum_inputs"
require "diff_sh3_generics_inputs"
require "diff_sh3_loader_inputs"
require "diff_sh3_defer_inputs"
require "diff_sh3_host_inputs"

# Issue #75(SH3 の最初の縦スライス)のテストで共有する補助。C0 の `build` と C1(compiler/main.lm を C0 で build した .lbc を
# `exec` したもの)の `build` を、別Rubyプロセス(--disable-gems)で動かし、[.lbc の内容, stderr, 終了コード] を返す実行器にする。
# DiffHarness.compare(Issue #64、ADR 0076)の実行器の形(call(mode, path))に合わせるので、差分テスト基盤(test/diff_harness.rb)は
# 変えずに使う。
module SH3Helpers # rubocop:disable Metrics/ModuleLength -- 行数の大半は、各単位の入力を並べる短い補助メソッド
  H = DiffHarness
  ROOT = H::ROOT
  COMPILER = File.join(ROOT, "compiler")
  MODE = ["build"].freeze

  module_function

  # C1 の .lbc(compiler/ から C0 が作る)。dir を変えると、変異を入れたコピーから作る。
  # 出力先の一時ディレクトリは、変異ごとに作られて漏れていた(全テストで数百件・数GB)。プロセス終了時にまとめて消す。
  # at_exit は Minitest の実行より先に走る(後入れ先出し)ので、テストの後に走る after_run へ登録する。
  Minitest.after_run { H::Scratch.cleanup }

  def build_c1(dir = COMPILER)
    out_dir = H::Scratch.dir("luma-c1")
    H::C1Build.build(dir, File.join(out_dir, "c1.lbc"))
  end

  # 出力先を一時ディレクトリにして build を動かし、.lbc の内容(作られなければ空文字列)・stderr・終了コードを返す。stdout も空であること
  # を確かめるため、stdout に出たものは .lbc の前に付ける(通常は空)。
  # cmd: 実行するコマンドの配列(別プロセス)、または常駐の C1(DiffHarness::C1Pool。Issue #87)。結果は同じ形。
  def build_with(cmd, path, extra_args = [])
    Dir.mktmpdir("luma-sh3-out") do |dir|
      out_path = File.join(dir, "out.lbc")
      args = ["build", path, "-o", out_path, *extra_args]
      stdout, stderr, code = if cmd.respond_to?(:capture)
                               cmd.capture(args)
                             else
                               o, e, status = Open3.capture3(*cmd, *args, chdir: ROOT)
                               [o, e, status.exitstatus]
                             end
      lbc = File.file?(out_path) ? File.binread(out_path) : ""
      ["#{stdout}#{lbc}", stderr, code]
    end
  end

  def c0_runner
    ->(_mode, path) { build_with(H::Runners.ruby_cmd, path) }
  end

  # C1 の build は `exec c1.lbc -- build PATH -o OUT`。`--` の後ろは host_args になる。
  # 常駐の C1(Issue #87)で動かす。結果は `exec` を毎回起こしたときと同じ(C1PoolTest)。
  def c1_runner(lbc)
    pool = H::C1Pool.shared(lbc)
    ->(_mode, path) { build_with(pool, path) }
  end

  # テスト用の入力(固定の名前、一時ディレクトリ)。プロセス終了時に消す。
  def inputs_dir
    @inputs_dir ||= Dir.mktmpdir("luma-sh3-in").tap do |dir|
      at_exit { FileUtils.remove_entry(dir) if File.directory?(dir) }
    end
  end

  def write_input(name, text)
    path = File.join(inputs_dir, "#{name}.lm")
    File.binwrite(path, text)
    path
  end

  # scope: :in は C0 と完全に一致しなければならない。:out は C1 が「未対応」と表示して非0で終わる(成功を装わない)。
  def input(name, text, scope:, kind:)
    H::Input.new(name: name, path: write_input(name, text), kind: kind, scope: scope)
  end

  def valid_inputs = DiffSh3Inputs::VALID.map { |n, text| input(n, text, scope: :in, kind: :sh3_valid) }

  def error_inputs = DiffSh3Inputs::ERRORS.map { |n, (text, _code)| input(n, text, scope: :in, kind: :sh3_error) }

  def unsupported_inputs
    DiffSh3Inputs::UNSUPPORTED.map { |n, (text, _what)| input(n, text, scope: :out, kind: :sh3_out) }
  end

  # Issue #76(String・Bytes・Array・Map)の入力。診断の入力の名前は t... で始まり、ERRORS・UNSUPPORTED は #75 の入力と名前が重ならない。
  def collection_valid_inputs
    DiffSh3CollectionInputs::VALID.map { |n, text| input(n, text, scope: :in, kind: :sh3_collections_valid) }
  end

  def collection_error_inputs
    DiffSh3CollectionInputs::ERRORS.map { |n, (text, _code)| input(n, text, scope: :in, kind: :sh3_collections_error) }
  end

  def collection_unsupported_inputs
    DiffSh3CollectionInputs::UNSUPPORTED.map { |n, (text, _what)| input(n, text, scope: :out, kind: :sh3_collections_out) }
  end

  # Issue #77(構造体・列挙型・case/in・Option/Result・try)の入力。警告つきの入力(WARNINGS)は、stderr の警告まで C0 と一致する。
  def struct_enum_valid_inputs
    all = DiffSh3StructEnumInputs::VALID.merge(DiffSh3StructEnumInputs::VALID_TRAPS)
    all.map { |n, text| input(n, text, scope: :in, kind: :sh3_struct_enum_valid) }
  end

  def struct_enum_limit_inputs
    DiffSh3StructEnumInputs::LIMIT_VALID.map { |n, text| input(n, text, scope: :in, kind: :sh3_struct_enum_limit) }
  end

  def struct_enum_warning_inputs
    DiffSh3StructEnumInputs::WARNINGS.map { |n, (text, _c)| input(n, text, scope: :in, kind: :sh3_struct_enum_warning) }
  end

  def struct_enum_error_inputs
    DiffSh3StructEnumInputs::ERRORS.map { |n, (text, _c)| input(n, text, scope: :in, kind: :sh3_struct_enum_error) }
  end

  def struct_enum_unsupported_inputs
    DiffSh3StructEnumInputs::UNSUPPORTED.map { |n, (text, _w)| input(n, text, scope: :out, kind: :sh3_struct_enum_out) }
  end

  # Issue #79(ジェネリック関数の単相化と interface/impl。境界なし)の入力。警告つきの入力(WARNINGS)は、stderr の警告まで C0 と一致する。
  def generics_valid_inputs
    DiffSh3GenericsInputs::VALID.map { |n, text| input(n, text, scope: :in, kind: :sh3_generics_valid) }
  end

  def generics_warning_inputs
    DiffSh3GenericsInputs::WARNINGS.map { |n, (text, _c)| input(n, text, scope: :in, kind: :sh3_generics_warning) }
  end

  def generics_error_inputs
    DiffSh3GenericsInputs::ERRORS.map { |n, (text, _c)| input(n, text, scope: :in, kind: :sh3_generics_error) }
  end

  def generics_unsupported_inputs
    DiffSh3GenericsInputs::UNSUPPORTED.map { |n, (text, _w)| input(n, text, scope: :out, kind: :sh3_generics_out) }
  end

  # Issue #78(Loader・Resolver)の入力。複数ファイルのプロジェクトを、入力ごとの一時ディレクトリへ書く(入口は main.lm)。ライブラリの診断は
  # プロジェクトroot相対の名前(`lib/u.lm`)で出る(ADR 0102)ので、ファイル名は入力の間で同じでよい。
  def write_project(name, files)
    root = File.join(inputs_dir, name)
    files.each do |rel, text|
      path = File.join(root, rel)
      FileUtils.mkdir_p(File.dirname(path))
      File.binwrite(path, text)
    end
    File.join(root, "main.lm")
  end

  def project_input(name, files, scope:, kind:)
    H::Input.new(name: name, path: write_project(name, files), kind: kind, scope: scope)
  end

  def loader_valid_inputs
    DiffSh3LoaderInputs::VALID.map { |n, files| project_input(n, files, scope: :in, kind: :sh3_loader_valid) }
  end

  def loader_error_inputs
    DiffSh3LoaderInputs::ERRORS.map { |n, (files, _code)| project_input(n, files, scope: :in, kind: :sh3_loader_error) }
  end

  def loader_warning_inputs
    DiffSh3LoaderInputs::WARNINGS.map { |n, (files, _c)| project_input(n, files, scope: :in, kind: :sh3_loader_warning) }
  end

  # 入口を `<project>/sub/../main.lm` と綴る入力(C0 の `File.expand_path` と、C1 の字句の正規化が同じ結論になること)。
  def loader_dot_dot_inputs
    DiffSh3LoaderInputs::DOT_DOT_ENTRY.map do |n, files|
      path = write_project(n, files)
      dir = File.dirname(path)
      spelled = n.include?("doubled_slash") ? "#{dir}//main.lm" : File.join(dir, "sub", "..", "main.lm")
      H::Input.new(name: n, path: spelled, kind: :sh3_loader_dot_dot, scope: :in)
    end
  end

  def loader_unsupported_inputs
    DiffSh3LoaderInputs::UNSUPPORTED.map { |n, (files, _what, _file)| project_input(n, files, scope: :out, kind: :sh3_loader_out) }
  end

  # Issue #80(defer と do ブロック)の入力。警告つきの入力(WARNINGS)は、stderr の警告まで C0 と一致する。
  def defer_valid_inputs
    all = DiffSh3DeferInputs::VALID.merge(DiffSh3DeferInputs::VALID_TRAPS)
    all.map { |n, text| input(n, text, scope: :in, kind: :sh3_defer_valid) }
  end

  def defer_warning_inputs
    DiffSh3DeferInputs::WARNINGS.map { |n, (text, _c)| input(n, text, scope: :in, kind: :sh3_defer_warning) }
  end

  def defer_error_inputs
    DiffSh3DeferInputs::ERRORS.map { |n, (text, _c)| input(n, text, scope: :in, kind: :sh3_defer_error) }
  end

  def defer_unsupported_inputs
    DiffSh3DeferInputs::UNSUPPORTED.map { |n, (text, _w)| input(n, text, scope: :out, kind: :sh3_defer_out) }
  end

  # Issue #86(Host 組込み host_*・std/io・std/file・std/fs・std/memio の require)の入力。プロジェクト形式(ADR 0104)。
  def host_valid_inputs
    DiffSh3HostInputs::VALID.map { |n, files| project_input(n, files, scope: :in, kind: :sh3_host_valid) }
  end

  def host_error_inputs
    DiffSh3HostInputs::ERRORS.map { |n, (files, _code)| project_input(n, files, scope: :in, kind: :sh3_host_error) }
  end

  def host_unsupported_inputs
    DiffSh3HostInputs::UNSUPPORTED.map { |n, (files, _what, _file)| project_input(n, files, scope: :out, kind: :sh3_host_out) }
  end

  # C1 の .lbc を、同じプロセスの中で1回だけ作る(テストクラスごとに作り直さない。時間を伸ばさないため)。
  def shared_c1_lbc = @shared_c1_lbc ||= build_c1

  def file_input(name, scope: :in)
    H::Input.new(name: name, path: File.join(ROOT, name), kind: :example, scope: scope)
  end
end

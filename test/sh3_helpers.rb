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

# Issue #75(SH3 の最初の縦スライス)のテストで共有する補助。C0 の `build` と C1(compiler/main.lm を C0 で build した .lbc を
# `exec` したもの)の `build` を、別Rubyプロセス(--disable-gems)で動かし、[.lbc の内容, stderr, 終了コード] を返す実行器にする。
# DiffHarness.compare(Issue #64、ADR 0076)の実行器の形(call(mode, path))に合わせるので、差分テスト基盤(test/diff_harness.rb)は
# 変えずに使う。
module SH3Helpers
  H = DiffHarness
  ROOT = H::ROOT
  COMPILER = File.join(ROOT, "compiler")
  MODE = ["build"].freeze

  module_function

  # C1 の .lbc(compiler/ から C0 が作る)。dir を変えると、変異を入れたコピーから作る。
  # 出力先の一時ディレクトリは、変異ごとに作られて漏れていた(全テストで数百件・数GB)。プロセス終了時にまとめて消す。
  C1_TMPDIRS = Queue.new # 変異を並列に評価するスレッドから積むので、スレッド安全な Queue
  # at_exit は Minitest の実行より先に走る(後入れ先出し)ので、テストの後に走る after_run へ登録する。
  Minitest.after_run { FileUtils.rm_rf(C1_TMPDIRS.pop) until C1_TMPDIRS.empty? }

  def build_c1(dir = COMPILER)
    out_dir = Dir.mktmpdir("luma-c1")
    C1_TMPDIRS << out_dir
    H::C1Build.build(dir, File.join(out_dir, "c1.lbc"))
  end

  # 出力先を一時ディレクトリにして build を動かし、.lbc の内容(作られなければ空文字列)・stderr・終了コードを返す。stdout も空であること
  # を確かめるため、stdout に出たものは .lbc の前に付ける(通常は空)。
  def build_with(cmd, path, extra_args = [])
    Dir.mktmpdir("luma-sh3-out") do |dir|
      out_path = File.join(dir, "out.lbc")
      stdout, stderr, status = Open3.capture3(*cmd, "build", path, "-o", out_path, *extra_args, chdir: ROOT)
      lbc = File.file?(out_path) ? File.binread(out_path) : ""
      ["#{stdout}#{lbc}", stderr, status.exitstatus]
    end
  end

  def c0_runner
    ->(_mode, path) { build_with(H::Runners.ruby_cmd, path) }
  end

  # C1 の build は `exec c1.lbc -- build PATH -o OUT`。`--` の後ろは host_args になる。
  def c1_runner(lbc)
    cmd = [*H::Runners.ruby_cmd, "exec", lbc, "--"]
    ->(_mode, path) { build_with(cmd, path) }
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

  # C1 の .lbc を、同じプロセスの中で1回だけ作る(テストクラスごとに作り直さない。時間を伸ばさないため)。
  def shared_c1_lbc = @shared_c1_lbc ||= build_c1

  def file_input(name, scope: :in)
    H::Input.new(name: name, path: File.join(ROOT, name), kind: :example, scope: scope)
  end
end

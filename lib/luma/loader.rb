# frozen_string_literal: true

module Luma
  # `require` の静的読込み(設計書3.6・9・12節、ADR 0024)。入口のProgramの `require "path"` を、コンパイル時に
  # 再帰的に読み込み、依存先の定義を先に並べた1つのProgramへまとめる。Rubyのrequire/loadは使わず、ファイルは
  # 注入されたHost::FileSystem(read)だけで読む。探索先は標準ライブラリrootとプロジェクトrootの2つだけ。
  class Loader
    # program: Requireを取り除いて平らにしたProgram。sources: Spanのsource_idで引けるSourceFileの配列。
    Result = Struct.new(:program, :sources, keyword_init: true)

    SEGMENT = /\A[a-z][a-z0-9_]*\z/
    STD = "std"
    EXTENSION = ".lm"
    # ライブラリファイルのトップレベルに置ける項目(設計書3.3節)。式文などの任意処理は置けない。
    DEFINITIONS = [AST::Def, AST::StructDef, AST::EnumDef, AST::ModuleDef, AST::InterfaceDef, AST::ImplDef].freeze

    # 読み込んだファイル(失敗した場合も、そこまでの分)。診断のSpanのsource_idで引く。
    attr_reader :sources

    # requireはLoaderが読み込んで取り除く。残っていれば、Loaderを通していない(読込み忘れ)ので拒否する。
    def self.reject_unloaded(program)
      pending = program.items.find { |item| item.is_a?(AST::Require) }
      return unless pending

      message = "require #{pending.path.inspect} was not loaded (compile through Luma::Loader)"
      raise CompileError, Diagnostic.new(code: "LUMA-T052", message: message, primary_span: pending.span)
    end

    def self.default_std_root = File.expand_path("../../stdlib", __dir__)

    def initialize(file_system:, std_root: self.class.default_std_root)
      @fs = file_system
      @std_root = std_root
    end

    # entryは入口のSourceFile(CLIが読む)。プロジェクトrootは入口のあるディレクトリ。
    def load(entry)
      @sources = [entry]
      @project_root = File.dirname(File.expand_path(entry.path))
      entry_file = File.expand_path(entry.path)
      @loaded = { entry_file => true }
      @stack = [[entry_file, File.basename(entry.path, EXTENSION)]] # 読込み中のファイルの列(循環の検出)
      program = parse(entry)
      Result.new(program: AST::Program.new(items: expand(program.items), span: program.span), sources: @sources)
    end

    private

    def parse(source) = Parser.new(Lexer.new(source).tokens).parse

    # 項目列のRequireを、読み込んだ依存先の項目で置き換える(その場で、書かれた順)。
    def expand(items)
      items.flat_map { |item| item.is_a?(AST::Require) ? load_library(item) : [item] }
    end

    def load_library(requirement)
      file = locate(requirement)
      reject_cycle(file, requirement)
      return [] if @loaded[file] # 菱形の依存は1回だけ読む

      @loaded[file] = true
      program = parse(read_source(file, requirement))
      reject_actions(program)
      @stack.push([file, requirement.path])
      expand(program.items)
    ensure
      @stack.pop if @stack.last&.first == file
    end

    # パスの形を検査してから、標準ライブラリroot(`std/` 始まり)かプロジェクトrootのファイルへ変える。
    # 小文字の名前を `/` で区切った形だけを通すので、`..`・絶対パス・`.`・拡張子・空の区間は入らない(ADR 0024 第2節)。
    def locate(requirement)
      segments = requirement.path.split("/", -1)
      valid = !segments.empty? && segments.all?(SEGMENT) && segments != [STD]
      message = "invalid require path #{requirement.path.inspect}: use lowercase names separated by '/'"
      fail_at("LUMA-T048", message, requirement.path_span) unless valid
      return File.join(@std_root, *segments.drop(1)) + EXTENSION if segments.first == STD

      File.join(@project_root, *segments) + EXTENSION
    end

    def reject_cycle(file, requirement)
      start = @stack.index { |entry| entry.first == file }
      return unless start

      chain = @stack.drop(start).map(&:last) + [requirement.path]
      fail_at("LUMA-T050", "require cycle: #{chain.join(' -> ')}", requirement.span)
    end

    def read_source(file, requirement)
      text = @fs.read(file)
      # 診断・Spanに出す識別は、requireのパスから作るプロジェクトroot相対の名前(`lib/shapes.lm`・`std/io.lm`)。絶対パスは、
      # ホストや作業ディレクトリで変わる(決定的な出力、self_hosting.md 3節。C1 はcwdを知らないので同じ名前を作る。ADR 0102)。
      source = SourceFile.new(path: "#{requirement.path}#{EXTENSION}", text: text, id: @sources.length)
      @sources << source
      source
    rescue SystemCallError
      fail_at("LUMA-T049", "cannot find file for require #{requirement.path.inspect}", requirement.path_span)
    end

    # ライブラリファイルは定義と明示的requireだけ(式文などは実行せず、診断にする)。
    def reject_actions(program)
      bad = program.items.find { |item| !item.is_a?(AST::Require) && DEFINITIONS.none? { |type| item.is_a?(type) } }
      return unless bad

      fail_at("LUMA-T051", "a required file may only contain definitions and 'require' at top level", bad.span)
    end

    def fail_at(code, message, span)
      raise CompileError, Diagnostic.new(code: code, message: message, primary_span: span)
    end
  end
end

# frozen_string_literal: true

module C1Scale
  # 入口の `require "x"` の閉包(標準ライブラリを含む)。ファイル数と合計バイト数を数える。
  class Closure
    def initialize(root, std_root)
      @root = root
      @std_root = std_root
    end

    def files(entry_requires)
      seen = {}
      entry_requires.each { |name| visit(name, seen) }
      seen.keys
    end

    def path_of(name)
      return File.join(@std_root, "#{name.delete_prefix('std/')}.lm") if name.start_with?("std/")

      File.join(@root, "#{name}.lm")
    end

    def bytes(entry_requires) = files(entry_requires).sum { |name| File.size(path_of(name)) }

    private

    def visit(name, seen)
      return if seen.key?(name)

      seen[name] = true
      File.read(path_of(name)).scan(%r{^require "([a-z0-9_/]+)"}).flatten.each { |dep| visit(dep, seen) }
    end
  end
end

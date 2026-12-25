# frozen_string_literal: true

require "tmpdir"
require "array_helpers"
require "bytes_builtins_programs"
require "bytes_builtins_values"
require "bytes_builtins_traps"

# Issue #53(Bytes と String の組込み5つ)のテストで共有する補助。
module BytesBuiltinsHelpers
  include ArrayHelpers

  def self.included(base) = base.extend(ClassMethods)

  module ClassMethods
    def slug(name) = name.gsub(/\W/, "_")
  end

  def type_of(text) = Luma::TypeChecker.new.check(parse(text)).type

  def code_of_source(body) = error_of(main_of(body)).code

  def text_at(text, diagnostic) = text.byteslice(diagnostic.primary_span.start_byte...diagnostic.primary_span.end_byte)

  def with_program(text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, text)
      yield path
    end
  end
end

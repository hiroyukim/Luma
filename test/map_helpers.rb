# frozen_string_literal: true

require "array_helpers"
require "map_programs"

# Map(Issue #52)のテストで共有する補助。
module MapHelpers
  include ArrayHelpers

  def self.included(base) = base.extend(ClassMethods)

  module ClassMethods
    def slug(name) = name.gsub(/\W/, "_")
  end

  def type_of(text) = Luma::TypeChecker.new.check(parse(text)).type

  def code_of_source(body) = error_of(main_of(body)).code

  def text_at(text, diagnostic)
    text.byteslice(diagnostic.primary_span.start_byte...diagnostic.primary_span.end_byte)
  end

  # CLIは別Rubyプロセスで検査する(一時ファイルのパスを渡す)。
  def with_program(text)
    Dir.mktmpdir do |dir|
      path = File.join(dir, "p.lm")
      File.write(path, text)
      yield path
    end
  end
end

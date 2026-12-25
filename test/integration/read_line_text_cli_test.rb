# frozen_string_literal: true

require "minitest/autorun" unless defined?(Minitest::Test)
require "test_helper"
require "tmpdir"

# Issue #61(単位2)。--disable-gems の別プロセスで、実ファイルを read_line と read_text で読む。
# 根拠: ADR 0070、self_hosting.md 7節 SH1(行数プログラムが fd 経由で動く)、compiler_blueprint 9節。
class ReadLineTextCLITest < Minitest::Test
  include LumaTestHelper

  LINES_PROGRAM = <<~'LUMA'
    require "std/io"
    require "std/file"

    def main: Result[Unit, Error]
      args = host_args()
      f = case Std::File.open(args[0], 0)
      in Ok(file)
        file
      in Err(e)
        return Err(Std::IO.to_error(e))
      end
      n = 0
      done = false
      while done == false
        case Std::File.read_line(f)
        in Ok(o)
          case o
          in Some(s)
            n = n + 1
            puts("#{n}: #{s}")
          in None
            done = true
          end
        in Err(e)
          Std::File.close_quietly(f)
          return Err(Std::IO.to_error(e))
        end
      end
      Std::File.close_quietly(f)
      Ok(())
    end
  LUMA

  def run_lines(content, *flags)
    Dir.mktmpdir do |dir|
      data = File.join(dir, "d.txt")
      prog = File.join(dir, "p.lm")
      File.binwrite(data, content)
      File.write(prog, LINES_PROGRAM)
      return run_luma("run", *flags, prog, "--", data)
    end
  end

  def test_read_line_numbers_lines_of_a_real_file_with_crlf_and_multibyte
    out, err, code = run_lines("日本\r\nbeta\ngamma".b)
    assert_equal ["1: 日本\n2: beta\n3: gamma\n", "", 0], [out, err, code]
  end

  def test_read_line_with_gc_stress_gives_the_same_result
    out, err, code = run_lines("a\nb\n", "--gc-stress")
    assert_equal ["1: a\n2: b\n", "", 0], [out, err, code]
  end

  def test_read_line_reports_invalid_utf8_as_an_error_with_exit_code_one
    out, err, code = run_lines("ok\n\xFF\n".b)
    assert_equal ["1: ok\n", "error: line is not valid UTF-8\n", 1], [out, err, code]
  end

  def test_read_text_of_invalid_utf8_file_is_an_error_with_the_old_message
    Dir.mktmpdir do |dir|
      data = File.join(dir, "bad.bin")
      File.binwrite(data, "a\xFF".b)
      prog = File.join(dir, "p.lm")
      File.write(prog, "require \"std/fs\"\ndef main: Result[Unit, Error]\n  " \
                       "text = try(Std::FS.read_text(\"#{data}\"))\n  Ok(())\nend\n")
      out, err, code = run_luma("run", prog)
      assert_equal ["", "error: cannot read #{data}: not valid UTF-8\n", 1], [out, err, code]
    end
  end
end

# frozen_string_literal: true

require "interface_programs"

# Reader/Writer契約(設計書9節)を interface/impl で書いたプログラム(Issue #22、ADR 0026)。
# IoError は利用者の列挙型(標準のIoErrorは #25)。
module InterfaceIoPrograms
  # Reader/Writer契約(設計書9節)。IoError は利用者の列挙型(標準のIoErrorは #25)。
  IO_CONTRACT = <<~LUMA
    enum IoError
      Closed
      Failed(String)
    end
    interface Reader
      def read(max: Int): Result[Option[Bytes], IoError]
    end
    interface Writer
      def write(bytes: Bytes): Result[Int, IoError]
    end
    struct Source
      left: Int
    end
    impl Reader for Source
      def read(max: Int): Result[Option[Bytes], IoError]
        if self.left <= 0
          Ok(None)
        elsif self.left > 100
          Err(Failed("too much"))
        else
          Ok(Some(to_bytes("ab")))
        end
      end
    end
    struct Sink
      limit: Int
    end
    impl Writer for Sink
      def write(bytes: Bytes): Result[Int, IoError]
        n = byte_length(bytes)
        if n > self.limit
          Ok(self.limit)
        else
          Ok(n)
        end
      end
    end
    struct Pipe
      id: Int
    end
    impl Reader for Pipe
      def read(max: Int): Result[Option[Bytes], IoError]
        Ok(Some(to_bytes("xyz")))
      end
    end
    impl Writer for Pipe
      def write(bytes: Bytes): Result[Int, IoError]
        Err(Closed)
      end
    end
    def drain(src: Source): Int
      case src.read(8)
      in Ok(chunk)
        case chunk
        in Some(b)
          byte_length(b)
        in None
          0
        end
      in Err(_)
        -1
      end
    end
    def put(sink: Sink, text: String): Int
      case sink.write(to_bytes(text))
      in Ok(n)
        n
      in Err(_)
        -1
      end
    end
  LUMA

  IO_MAIN = <<~LUMA
    p = Pipe.new(id: 1)
    got = case p.read(1)
          in Ok(o)
            case o
            in Some(b)
              byte_length(b)
            in None
              0
            end
          in Err(_)
            -9
          end
    closed = case p.write(to_bytes("q"))
             in Ok(_)
               0
             in Err(_)
               100
             end
    drain(Source.new(left: 1)) * 1000 + drain(Source.new(left: 0)) * 100 + put(Sink.new(limit: 2), "hello") * 10 + got + closed + drain(Source.new(left: 500))
  LUMA
  IO_PROGRAM = "#{IO_CONTRACT}#{InterfacePrograms.main_text(IO_MAIN)}".freeze
  # 2*1000 + 0 + 2*10 + 3 + 100 + (-1)
  IO_VALUE = 2122
end

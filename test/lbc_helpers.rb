# frozen_string_literal: true

require "m4_helpers"
require "json"
require "bytes_builtins_programs"
require "host_fd_programs"

# .lbc(Issue #24, ADR 0015)のテストで共有するソースと補助。
module LbcHelpers
  include M4Helpers

  # 全opcodeを使うプログラム群。分岐・関数・構造体・文字列・任意精度整数を含む。
  PROGRAMS = {
    big_int: "def main: Int\n  x = 100000000000000000000 * 100000000000000000000\n  x / 3 - x % 7 + -5\nend\n",
    bool_unit: "def main: Int\n  a = 1 < 2\n  b = a == true\n  c = 3 >= 4\n  d = 5 != 6\n  e = 2 <= 2\n  " \
               "f = 2 > 1\n  g = 1 == 1\n  if b && c || d\n    1\n  else\n    0\n  end\nend\n",
    strings: "def main: Int\n  name = \"世界\"\n  greeting = \"こんにちは, \#{name}!\"\n  " \
             "n = bytesize(greeting) + scalar_count(greeting)\n  b = to_bytes(greeting)\n  " \
             "n + byte_length(b) + bytesize(\"n=\#{n}\")\nend\n",
    structs: File.read(File.join(LumaTestHelper::ROOT, "examples/structs.lm")),
    functions: File.read(File.join(LumaTestHelper::ROOT, "examples/functions.lm")),
    loops: "def main: Int\n  i = 0\n  s = 0\n  while i < 10\n    s = s + i\n    i = i + 1\n  end\n  s\nend\n",
    arrays: File.read(File.join(LumaTestHelper::ROOT, "examples/arrays.lm")),
    enums: File.read(File.join(LumaTestHelper::ROOT, "examples/enums.lm")),
    # ARRAY_POP(ADR 0059)。`len` は既存の ARRAY_LEN。
    array_pop: "def main: Int\n  xs = [1, 2, 3]\n  case xs.pop()\n  in Some(v)\n    v * 10 + xs.len()\n  " \
               "in None\n    0\n  end\nend\n",
    # NEW_MAP・MAP_SET・MAP_GET・MAP_HAS・MAP_REMOVE・MAP_LEN・MAP_KEYS(ADR 0061)。
    maps: <<~LUMA,
      def main: Int
        m = Map[String, Int]()
        m.set("a", 1)
        m.set("b", 2)
        m.remove("a")
        ks = m.keys()
        case m.get(ks[0])
        in Some(v)
          if m.has("b")
            v + m.len()
          else
            0
          end
        in None
          0
        end
      end
    LUMA
    bytes_builtins: BytesBuiltinsPrograms::LBC_SOURCE, # BYTES_*・STR_FROM_BYTES(ADR 0062)
    host_fd: HostFdPrograms::LBC_SOURCE, # FD_*・HOST_ARGS・HOST_TAKE_ERROR・HOST_TAKE_BYTES(ADR 0066)
    host_exit: "def main: Int\n  host_exit(2)\n  0\nend\n", # HOST_EXIT(ADR 0073・0074)
    # TERM_RAW・TERM_SIZE・POLL(ADR 0107・0113。Issue #102)。直列化の検査はコンパイルだけで、実行しない。
    host_term: "def main: Int\n  a = host_term_raw(0, 1)\n  b = host_term_size(1)\n  c = host_poll(0, 50)\n  " \
               "a + b + c\nend\n",
    result_try: File.read(File.join(LumaTestHelper::ROOT, "examples/result.lm")), # RETURN_UNWIND(ADR 0019)
    defer: File.read(File.join(LumaTestHelper::ROOT, "examples/defer.lm")), # DEFER・DEFER_END・RES_*(ADR 0020)
    blocks: File.read(File.join(LumaTestHelper::ROOT, "examples/blocks.lm")), # ブロックの命令(ADR 0021)
    # BYTES_TO_ARRAY(ADR 0025)。札方式の HOST_WRITE・HOST_READ・HOST_TAKE・HOST_ERROR は ADR 0071 で廃止した。
    host: "def main: Int\n  bytes = byte_array(to_bytes(\"ab\"))\n  bytes[1] + bytes[0]\nend\n",
    expression: "1 + 2 * 3 - 4 / 2",
    trap: "def main: Int\n  1 / 0\nend\n"
  }.freeze

  SPAN = { "source_id" => 0, "start_byte" => 3, "end_byte" => 2 }.freeze
  MUTATIONS = {
    "constants not array" => ->(d) { d["constants"] = {} },
    "missing instructions" => ->(d) { d.delete("instructions") },
    "unknown constant type" => ->(d) { d["constants"][0] = { "type" => "float", "value" => "1.5" } },
    "int as JSON number" => ->(d) { d["constants"][0] = { "type" => "int", "value" => 5 } },
    "int with junk" => ->(d) { d["constants"][0] = { "type" => "int", "value" => "12abc" } },
    "int with leading zero" => ->(d) { d["constants"][0] = { "type" => "int", "value" => "007" } },
    "int with plus" => ->(d) { d["constants"][0] = { "type" => "int", "value" => "+7" } },
    "empty int" => ->(d) { d["constants"][0] = { "type" => "int", "value" => "" } },
    "bool as string" => ->(d) { d["constants"][0] = { "type" => "bool", "value" => "true" } },
    "opcode not string" => ->(d) { d["instructions"][0]["op"] = 7 },
    "opcode malformed" => ->(d) { d["instructions"][0]["op"] = "drop table" },
    "operand float" => ->(d) { d["instructions"][0]["operand"] = 1.5 },
    "operand string" => ->(d) { d["instructions"][0]["operand"] = "1" },
    "operand bool" => ->(d) { d["instructions"][0]["operand"] = true },
    "operand long array" => ->(d) { d["instructions"][0]["operand"] = [1, 2, 3, 4] }, # 3個は列挙型命令用(ADR 0018)
    "span key missing" => ->(d) { d["instructions"][0].delete("span") },
    "span not object" => ->(d) { d["instructions"][0]["span"] = 5 },
    "span negative" => ->(d) { d["instructions"][0]["span"] = SPAN.merge("start_byte" => -1) },
    "span inverted" => ->(d) { d["instructions"][0]["span"] = SPAN },
    "function name not string" => ->(d) { d["functions"][0]["name"] = 3 },
    "function params not array" => ->(d) { d["functions"][0]["params"] = "Int" },
    "function entry string" => ->(d) { d["functions"][0]["entry"] = "0" },
    "struct fields not array" => ->(d) { d["structs"][0]["fields"] = 1 },
    "struct field malformed" => ->(d) { d["structs"][0]["fields"][0] = ["only"] },
    "top_locals negative" => ->(d) { d["top_locals"] = -1 },
    "source not object" => ->(d) { d["source"] = "x" }
  }.freeze

  def lbc_of(text, path: "test.lm")
    src = source(text, path: path)
    program = Luma::Compiler.new.compile(Luma::TypeChecker.new.check(
                                           Luma::Parser.new(Luma::Lexer.new(src).tokens).parse
                                         ))
    [program, src, Luma::Bytecode::Serializer.dump(program, source: src)]
  end

  TABLES = %i[instructions spans functions structs enums array_types map_types block_types top_locals].freeze

  # 構造・型まで含めて等しいか(1 と true、String と Bytes を区別する)。
  def same_program?(left, right)
    TABLES.all? { |table| left.public_send(table) == right.public_send(table) } &&
      same_constants?(left.constants, right.constants)
  end

  def same_constants?(left, right)
    left.length == right.length &&
      left.zip(right).all? { |a, b| a.instance_of?(b.class) && a == b && a.to_s.encoding == b.to_s.encoding }
  end

  def load_error(text)
    Luma::Bytecode::Serializer.load(text)
    flunk "expected a CompileError"
  rescue Luma::CompileError => e
    e.diagnostic
  end

  def with_files(&)
    Dir.mktmpdir(&)
  end
end

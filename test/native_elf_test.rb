# frozen_string_literal: true

require "test_helper"
require_relative "native_helpers"

# 最小の ELF64 実行ファイル(ADR 0121 N1-0 の受け入れ条件1・2、ADR 0122 未決9・10)。ヘッダの各フィールドを検査する。
class NativeElfTest < Minitest::Test
  # mov edi, 42 ; mov eax, 60 ; syscall(exit(42))。12 バイト。
  CODE = ["bf2a000000b83c0000000f05"].pack("H*")

  def elf = Luma::Native::ELF.build(CODE)

  def test_minimal_elf_is_one_hundred_thirty_two_bytes
    assert_equal 132, elf.bytesize
    assert_equal 64 + 56 + 12, elf.bytesize
  end

  def test_elf_header_fields
    e = elf
    assert_equal "\x7fELF".b, e.byteslice(0, 4)
    assert_equal [2, 1, 1], e.byteslice(4, 3).unpack("C3") # ELFCLASS64, 小エンディアン, 版 1
    type, machine, version, entry, phoff, shoff, flags, ehsize, phentsize, phnum, shentsize, shnum, shstrndx =
      e.byteslice(16, 48).unpack("S<S<L<Q<Q<Q<L<S<S<S<S<S<S<")
    assert_equal [2, 62, 1], [type, machine, version] # ET_EXEC, EM_X86_64
    assert_equal 0x400000 + 120, entry
    assert_equal [64, 0, 0, 64, 56, 1], [phoff, shoff, flags, ehsize, phentsize, phnum]
    assert_equal [64, 0, 0], [shentsize, shnum, shstrndx]
  end

  def test_program_header_is_one_load_segment_rx
    ptype, pflags, offset, vaddr, paddr, filesz, memsz, align = elf.byteslice(64, 56).unpack("L<L<Q<Q<Q<Q<Q<Q<")
    assert_equal 1, ptype # PT_LOAD
    assert_equal 5, pflags # PF_R | PF_X。書込み可にしない(ADR 0122 未決10)
    assert_equal [0, 0x400000, 0x400000], [offset, vaddr, paddr]
    assert_equal [132, 132, 0x1000], [filesz, memsz, align]
  end

  def test_code_follows_headers
    assert_equal CODE, elf.byteslice(120, 12)
  end

  def test_layout_lists_every_header_field
    names = Luma::Native::ELF.layout(12).map(&:first)
    assert_equal %w[e_ident e_type e_machine e_version e_entry e_phoff e_shoff e_flags e_ehsize e_phentsize
                    e_phnum e_shentsize e_shnum e_shstrndx p_type p_flags p_offset p_vaddr p_paddr p_filesz
                    p_memsz p_align], names
  end

  def test_build_is_deterministic
    assert_equal elf, elf
  end

  def test_minimal_elf_runs_and_exits_with_forty_two
    NativeHelpers.when_runnable("minimal elf") do
      Dir.mktmpdir do |dir|
        path = File.join(dir, "e")
        File.binwrite(path, elf, perm: 0o755)
        _out, _err, status = Open3.capture3(path)
        assert_equal 42, status.exitstatus
      end
    end
  end
end

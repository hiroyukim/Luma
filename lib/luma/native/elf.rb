# frozen_string_literal: true

module Luma
  module Native
    # 最小の ELF64 実行ファイルの書出し(ADR 0121 N1-0、ADR 0122 未決9・10)。ELF ヘッダ(64バイト)+ プログラムヘッダ1個
    # (56バイト)+ 機械語。セクションヘッダ・動的リンク・libc は無い。PT_LOAD は1個で、ファイル全体を 0x400000 に
    # 読み込み・実行(R+X)で写す。書込み可のデータ領域は持たない(N1-0 は、定数を機械語の後ろに置き、可変の値はスタックに置く)。
    # 時刻・パス・乱数・ハッシュ順序を入れないので、同じ機械語から同じバイト列ができる。
    module ELF
      BASE = 0x400000
      EHDR_SIZE = 64
      PHDR_SIZE = 56
      CODE_OFFSET = EHDR_SIZE + PHDR_SIZE # 120。ヘッダのアラインメントは詰めない(ADR 0122)
      PF_R = 4
      PF_X = 1
      PAGE = 0x1000

      module_function

      # [フィールド名, ファイル内のオフセット, バイト数, 値] の表。バイト列はこの表から作る(教材もこの表を引用する)。
      def layout(code_size)
        total = CODE_OFFSET + code_size
        [["e_ident", 0, 16, "\x7fELF\x02\x01\x01".b.ljust(16, "\0")], # ELFCLASS64・小エンディアン・版1・System V
         ["e_type", 16, 2, 2], ["e_machine", 18, 2, 62], ["e_version", 20, 4, 1], # ET_EXEC・EM_X86_64
         ["e_entry", 24, 8, BASE + CODE_OFFSET], ["e_phoff", 32, 8, EHDR_SIZE], ["e_shoff", 40, 8, 0],
         ["e_flags", 48, 4, 0], ["e_ehsize", 52, 2, EHDR_SIZE], ["e_phentsize", 54, 2, PHDR_SIZE],
         ["e_phnum", 56, 2, 1], ["e_shentsize", 58, 2, 64], ["e_shnum", 60, 2, 0], ["e_shstrndx", 62, 2, 0],
         ["p_type", 64, 4, 1], ["p_flags", 68, 4, PF_R | PF_X], ["p_offset", 72, 8, 0], ["p_vaddr", 80, 8, BASE],
         ["p_paddr", 88, 8, BASE], ["p_filesz", 96, 8, total], ["p_memsz", 104, 8, total], ["p_align", 112, 8, PAGE]]
      end

      def build(code)
        out = "".b
        layout(code.bytesize).each do |_name, _offset, size, value|
          out << (value.is_a?(String) ? value : [value].pack(PACK.fetch(size)))
        end
        (out + code.b).freeze
      end

      PACK = { 2 => "S<", 4 => "L<", 8 => "Q<" }.freeze
    end
  end
end

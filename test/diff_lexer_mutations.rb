# frozen_string_literal: true

# Issue #65・#64 受け入れ条件4: C1 の Lexer(compiler/lexer.lm・token_print.lm・inspect.lm)へ入れる、わざとの誤り。
# 差分テストが「不一致」を出す(= 検査が働く)ことを、test/integration/sh2_lexer_mutation_test.rb と `rake diff:mutate` で確かめる。
# from は、そのファイルで最初に現れる位置が置換される。Stale(from が見つからない)は失敗になるので、ソースを直したらここも直す。
# 分類: 位置のずれ(span)、トークン種別の取り違え、UTF-8の列計算の誤り、診断の位置・幅、エスケープ、出力の形。
module DiffLexerMutations
  LIST = [
    { name: "span-end-off-by-one", file: "lexer.lm",
      from: "Luma::Span.make(st.src.id, start, stop)))", to: "Luma::Span.make(st.src.id, start, stop + 1)))" },
    { name: "token-type-le-as-ge", file: "lexer.lm",
      from: "Some(TkLe)", to: "Some(TkGe)" },
    { name: "column-counts-bytes-not-scalars", file: "token_print.lm",
      from: "            column = column + 1\n", to: "            column = column + d.width\n" },
    # L002 の Span の幅(終端)は診断の表示(開始位置だけ)に出ないので、幅だけの変異は差分テストでは検出できない(同値変異)。
    # 見える形に変える: 診断の文字(message)が、先頭1バイトで切れる。
    { name: "unexpected-char-text-cut-to-1-byte", file: "lexer.lm",
      from: "bytes_slice(st.bytes, pos, d.width)", to: "bytes_slice(st.bytes, pos, 1)" },
    { name: "crlf-newline-is-one-byte", file: "lexer.lm",
      from: "newline(st, pos, pos + 2)", to: "newline(st, pos, pos + 1)" },
    { name: "escape-hash-not-accepted", file: "lexer.lm",
      from: "nb == 92 || nb == 35", to: "nb == 92" },
    { name: "unterminated-reports-outermost-quote", file: "lexer.lm",
      from: "start = st.opens[st.opens.len() - 1]", to: "start = st.opens[0]" },
    { name: "invalid-utf8-position-off-by-one", file: "lexer.lm",
      from: "bad = pos\n", to: "bad = pos + 1\n" },
    { name: "integer-truncated-at-40-digits", file: "lexer.lm",
      from: "while p < n && is_digit(bytes_get(st.bytes, p))",
      to: "while p < n && p < pos + 40 && is_digit(bytes_get(st.bytes, p))" },
    { name: "inspect-interp-hash-not-escaped", file: "inspect.lm",
      from: "bytes_get(b, pos + 1) == 123 ||", to: "bytes_get(b, pos + 1) == 124 ||" },
    { name: "json-line-column-swapped", file: "token_print.lm",
      from: "member(\"line\", JInt(loc.line)), member(\"column\", JInt(loc.column))",
      to: "member(\"column\", JInt(loc.column)), member(\"line\", JInt(loc.line))" },
    { name: "keyword-while-is-identifier", file: "lexer.lm",
      from: "      TkWhile\n", to: "      TkIdentifier\n" }
  ].freeze

  # 変異の検出に使う入力(境界入力の名前)。各変異が通る経路を、少なくとも1つ含む。
  EDGES = %w[operators multibyte_string crlf unexpected_multibyte unexpected_emoji invalid_utf8_after_multibyte
             unterminated_nested escapes huge_integer nested_interpolation hash_in_string invalid_escape lone_cr
             many_newlines keywords_and_identifiers semicolons_comments].freeze
end

# M1: 構文解析(再帰下降Parser)

## 解く問題
トークン列を、優先順位と結合性を反映した不変ASTへ変換する。文法は設計書3.2節。

## 対応
- `expression` / `term` / `unary` / `primary` が `Luma::Parser` の同名メソッドに対応する。
- 左結合は `parse_binary` のループで左辺を畳み込んで実現する。
- 改行の継続はParserの文脈で判断する。括弧内(`@paren_depth`)と二項演算子直後は読み飛ばし、それ以外はSEPとして扱う。

## 例
```ruby
Luma::Parser.new(Luma::Lexer.new(source).tokens).parse.to_s
# "1 + 2 * 3" -> Program(Add(Int(1), Mul(Int(2), Int(3))))
# "10-3-2"    -> Program(Sub(Sub(Int(10), Int(3)), Int(2)))
# "(1\n+\n2)" -> Program(Add(Int(1), Int(2)))
```

## 失敗例
- `1\n2` と `1\n+ 2`: LUMA-P003(式の後の余分なトークン)
- 空入力、`;` のみ、`1 +`: LUMA-P001
- `(1 + 2`: LUMA-P002

## 制約
M1は一つの式のみ。診断codeとノード名は暫定(ADR 0002)。`luma ast` コマンドは m1-ast-command.md。

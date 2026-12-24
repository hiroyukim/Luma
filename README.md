# Luma(仮称)

Rubyで実装する教育用プログラミング言語。設計は [docs/spec/compiler_blueprint.md](docs/spec/compiler_blueprint.md)、開発ルールは [CLAUDE.md](CLAUDE.md)。名称の重複・商標は未調査。

## 現在の状態: M0 完了

| 機能 | 状態 |
|---|---|
| SourceFile / Span / Diagnostic / Token | あり(M0の土台) |
| `luma tokens` | あり。算術式の字句解析のみ |
| `luma ast` | **未対応**(M1で実装。実行すると終了コード2) |
| Parser / 評価器 / VM / 型検査 など | 未実装 |

## 検証した環境

- Ruby 3.2.3 (x86_64-linux) / Bundler 4.1.2。`.ruby-version` に記録。
- 言語本体はRuby標準ライブラリ(`json`)のみ。詳細は [docs/dependencies.md](docs/dependencies.md)。

## 実行方法

```sh
# 言語本体: 通常のrubyだけで動く(bundle不要)
ruby -Ilib bin/luma tokens examples/arithmetic.lm
ruby -Ilib bin/luma tokens --json examples/arithmetic.lm
ruby --disable-gems -Ilib bin/luma tokens examples/arithmetic.lm   # gemなしスモーク

# 開発道具(Minitest / RuboCop)
bundle install
bundle exec ruby -Ilib:test test/run.rb
bundle exec rubocop
```

sandbox等で `/var/lib/gems` へ書けない場合は `bundle config set --local path vendor/bundle` を使う(gitignore済み)。

stdoutが通常出力、診断はstderr。終了コード: 成功0、コンパイル・CLI不正2。

## 教材

- [字句解析(M0)](docs/lessons/m0-lexing.md)

# 依存関係

確認したRuby版: 3.2.3

## 言語本体(bin/, lib/, stdlib/)

| require名 | 用途 | 区分 | 直接依存 |
|---|---|---|---|
| `json` | `luma tokens --json` の出力 | Ruby標準ライブラリ | lib/luma/cli.rb |

`--disable-gems` で `ruby --disable-gems -Ilib bin/luma tokens examples/arithmetic.lm` と `--json` が動くことを確認した(Ruby 3.2.3)。本体は開発gem、`bundler/setup`、`Bundler.require` を読み込まない。

## 開発gem(Gemfile の `group :development, :test`)

| gem | 用途 | 指定 | Gemfile.lockで解決した版 |
|---|---|---|---|
| minitest | テスト基盤 | ~> 5.16 | 5.27.0 |
| rake | タスク起動補助(現時点でRakefileなし) | ~> 13.0 | 13.4.2 |
| rubocop | 静的検査 | ~> 1.60 | 1.93.0 |

rubocopの推移依存(parser, prism, ast 等)はRuboCop用であり、Lumaの構文解析には使わない。テスト側のみ `test/` で `open3` / `rbconfig` / `tmpdir` / `json` を使う。

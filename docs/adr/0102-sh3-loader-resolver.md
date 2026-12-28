# ADR 0102: SH3 の Loader・Resolver: module・require・名前解決 `A::b`・複数ファイルの決定的な展開順を C1(Luma)に移す(Issue #78、暫定)

日付: 2026-12-27 / 状態: 承認済み(2026-12-28 にユーザーが承認。決定4を含む。以下は承認前の注記。Issue #78 の実装で、仕様(`docs/spec/`)と既存 ADR に無い判断を、下の決定に記録した。特に決定2・3・4は C0 の挙動(診断に出すファイル名)を変える。承認されなければ決定4を差し戻し、C1 の読込み診断を絶対パスで出す設計(Host に作業ディレクトリを足す、ADR 0065 の見直し)が必要になる)。根拠: `docs/spec/self_hosting.md` 3節(決定的な出力。複数ファイルの関数表の順序は Loader の展開順)・4節・7節 SH3・8節、ADR 0023(module・名前解決)・0024(require・循環・展開順)・0025(名前空間・prelude)・0065・0068・0079・0081・0086・0088・0093・0100、Issue #78。仕様と ADR 0090 は書き換えない。

## 何を作ったか
ADR 0100 の範囲(Int・Bool・Unit・String・Bytes・Array・Map・構造体・列挙型・Option/Result・case/in・try)に、**module・静的 require・修飾名の呼出し・複数ファイルの展開**を足した。工程は、字句 → 構文 → **Loader(入口を読み、require を展開)** → [C1 だけ: 範囲の検査] → **Resolver(モジュールの平坦化・名前解決)** → 型検査 → コード生成 → `.lbc`。

| 追加 | C0(Ruby) | C1(Luma、`compiler/`) |
|---|---|---|
| Loader(`require` の展開・循環・重複・T048〜T051) | `lib/luma/loader.rb` | `loader.lm`(新設。ファイルは SH1 の `Std::File` で読む) |
| Resolver(T005・T046・T047・`puts` の短縮形・平坦化) | `lib/luma/resolver.rb`・`resolver_names.rb` | `resolver.lm`(全面書換え。以前は T046 の検査だけ) |
| 診断を出すファイルの選択・警告 | `CLI#source_for` | `Luma::Loader.source_for`、`build.lm`・`cli.lm` |
| `.lbc` に `source` を埋め込まない(読んだファイルが2つ以上) | `run_build` の `source: nil` | `Luma::Lbc.dump_with(embed)` |

## 決定
1. **範囲**: 上の表。`interface`・`impl`・ジェネリック関数・`[T: Iface]` は引き続き範囲外(#79。`defer`・`do` ブロックは #80 で範囲内になり、Resolver はその本体も歩く。C1 は「未対応」と表示して終了コード2。`std/io`・`std/file`・`std/fs`・`std/memio` はこれらを使うので、`require` する入力は未対応。位置は、そのファイルの名前で出す)。`std/error`・`std/bytes`・`std/text` を `require` する入力は C0 とバイト一致する。Resolver の T052(Loader を通していない Program に `require` が残る)は、C1 の Loader が必ず取り除くので起きない(実装しない)。
2. **標準ライブラリroot は、`stdlib`(C1 を動かす作業ディレクトリからの相対)に固定する**(暫定判断)。C0 の既定は「リポジトリの `stdlib/`」(`Loader.default_std_root`)。C1 の Host(ADR 0065・`docs/spec/self_hosting.md` 6節)には、作業ディレクトリも実行ファイルの場所も取る操作が無い(`env`・`stat` は含めないと決めている)ので、C1 は自分の `.lbc` の位置を知れない。リポジトリのルートで動かす(テスト・`bootstrap/` の手順と同じ)ことを前提にする。別の場所から動かすと `std/...` は `LUMA-T049`(見つからない)になる。引数で root を渡す口は、公開機能を増やさないため作らなかった。
3. **ファイルの同一性は、字句だけの正規化で判断する**(暫定判断)。C0 は `File.expand_path`(絶対パス)で、菱形の依存・自己 `require`・入口への `require` を判定する。C1 は絶対パスを作れないので、「入口の指定」「入口のあるディレクトリ + パスの区間」「`stdlib` + パスの区間」を、`.`・空の区間・`dir/..` を除いて比べる。**差が出る場合**: 入口を絶対パスで、標準ライブラリを相対の `stdlib` で参照するなど、同じファイルを別の綴り(絶対と相対)で指す入力。このとき C1 は同じファイルを2回読み、T005 になりうる。シンボリックリンクは、C0 も C1 も解決しない。
4. **C0 も、`require` で読んだファイルの名前を、絶対パスから「`require` のパス + `.lm`」(`lib/shapes.lm`・`std/io.lm`)に変える**(暫定判断。**C0 の挙動変更**)。C1 は絶対パスを作れないので、C0 の診断・Span の `source` のパスが絶対パスのままだと、診断の文言(`path:行:列:`)が C0 と一致しない。絶対パスは、ホスト・作業ディレクトリで変わる(spec 3節5の趣旨にも合わない)。入口は、これまでどおり指定したパスのまま(C0・C1 とも)。**影響**: 既存のテスト7か所(`require_cli_test`・`ir_module_cli_m8_test`・`require_resolution_m7_test`)の「絶対パスの末尾 `/b.lm:`」の検査を、「診断の先頭が `b.lm:`」へ直した(`\A` つきの検査へ強めた。弱めていない)。`.lbc` は、読んだファイルが2つ以上のとき `source` を持たないので、変わらない。
5. **読込みの診断は C0 と同じ規則・同じ順序**(ADR 0024): 入口の字句・構文エラーが最初。`require` は書かれた位置で深さ優先に展開し、T048(パスの形)→ T050(循環)→ 重複なら読まない → T049(読めない。C0 は `SystemCallError` すべて、C1 は読込みの `Err` すべて)→ 字句・構文 → T051(ライブラリのトップレベルが定義と `require` 以外)。T048 のメッセージのパスは、Ruby の `inspect` と同じ形(`Luma::Inspect`。未割当ての符号位置は、status.md の既知の制約と同じで C0 と違いうる)。
6. **`.lbc`**: 読んだファイルが入口の1つだけなら、従来どおり入口の basename と本文を `source` に埋め込む。2つ以上なら埋め込まない(C0 と同じ。ADR 0024 第6節)。関数表の順序は、Loader の展開順(依存先が先、モジュールはその位置に `Module::name` の関数の列として並ぶ)。
7. **範囲の検査(`subset.lm`)は、Resolver より先**(ADR 0088 決定1と同じ): 範囲外の構文(`interface` など)が、Resolver の診断(T005・T046・T047)より後ろにあっても、C1 は「未対応」を先に出す。C0 は Resolver の診断を出す。ADR 0088 決定1で認めた差に含める。
8. **Verifier**: 新しい命令・表は足さない(ADR 0100 決定5の挙動を保つ。範囲外の命令・表を含む `.lbc` は、検証せずに書く)。複数ファイルの `.lbc` を C0 の `luma verify` が受理することを、テストで確かめる。Verifier の見直しは #81。
9. **C1 自身のソースの読込み**: `compiler/main.lm` の `require` 木(約35ファイル、約320KB)は、C1 の Loader が最後まで読む。その後、`std/io.lm` の `interface Reader` で「未対応」になる(C1 自身が `std/file`(`impl`・`defer`)を使うため。#79・#80 の後に広がる)。この確認は、読込みだけで数分かかる(C1 が Ruby 製VM上で動くので 約1KB/秒)ため、通常のテストには入れず、短い木(`compiler/` の2ファイルを複製した `require` の木)で通常テストに入れる。

## 決定の根拠・影響
- 決定2〜4は、仕様に明文が無い。「C1 の Host に作業ディレクトリが無い」という制約から、C0 に合わせて挙動を変えたのは決定4だけで、それ以外の差は status.md の「残る差」に書く。
- テストの時間: 差分テスト(範囲内26件・診断59件・警告1件・綴りの違う入口3件・範囲外5件・`examples/`・`stdlib/` 8件)と変異テスト74件を足した。#75〜#77 の変異の登録簿のうち、Resolver の `walk` を書き換える11件は、新しい `rewrite` の対応する行へ `from`/`to` を直した(検出する入力・意図は同じ。全件検出)。#75〜#77 の「範囲外」の入力のうち、`module`・`require` を「未対応」の見本にしていた5件は、module の中のジェネリック関数に変えた(範囲内になったため。範囲外の表から外すだけで、検査は弱めていない)。計測値は `docs/test-time.md`。
- 教材: `docs/lessons/sh3-loader-resolver.md`。

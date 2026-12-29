# ADR 0109: C1 の大入力でのメモリ・時間の診断と削減(Issue #104、暫定)

日付: 2026-12-29 / 状態: **承認済み(2026-12-29、luma-cycleが自動承認。ユーザー委任。全テスト4553 runs 0 failures、RuboCop、性能比1.03/1.01を確認)**。根拠: Issue #104、`docs/spec/self_hosting.md` 7節 SH3・8節、ADR 0088・0100・0102・0104・0105。仕様(`docs/spec/`)は変えない。**C1 の出力(`.lbc` のバイト列)・診断・終了コードは変えない**(C0 との差分テストが全て通る。`compiler/main.lm` の木全体も C0 とバイト一致を確かめた)。測定の詳細は [docs/selfhost/c1-scale.md](../selfhost/c1-scale.md)。

## 問題
`compiler/main.lm` の `require` 木(41ファイル・約475KB。`std/*` を含む)を C1 が `build` すると、前半の木(112KB)で RSS 5.8GB、全体は15GBでも完走しなかった(ADR 0104 決定6、原因は未診断)。

## 診断(段階1。測ったものだけ)
- 入力の大きさ(6〜41ファイル)ごと・段階ごとに、命令数・確保回数・回収回数・生存オブジェクト数・RSS の最大を測る道具 `bench/c1_scale.rb` を追加した(壁時計は参考値、決定的な量で判定)。
- **メモリの急増の原因**: `.lbc` の書出し(`compiler/json.lm` の整形)が、配列・オブジェクトの要素ごとに「それまでの全文 + 新要素」の文字列を作り直していた。確保バイトが要素数の二乗になり、自作 GC が確保の**個数**で回収を決めるため、大きい文字列が回収の前に積み上がった。15ファイルの測定で、書出しの段階だけ RSS が 130MB から 1639MB に跳ね上がった(他の段階は 75〜130MB)。
- **命令数の二乗の項**: コード生成の定数表の追加(`Luma::Bc.add_const`)が、定数1個ごとに表全体を走査していた(codegen の命令数が、入力に対して約1.95乗)。
- 他の段階(Loader・字句・構文・型検査・名前解決・Verifier)の命令数は、入力に対してほぼ線形(指数 1.04〜1.29)。GC のルート走査・スタック・フレームの保持は原因ではない(最大スタック 29、最大フレーム 157)。

## 決めたこと(段階2)
1. `compiler/json.lm`: 文字列の列を半分ずつつなぐ `join` を足し、`write_array`・`write_object`・`quote` で、`text = "#{text}..."` の繰り返しをやめて部分文字列を配列に集めて `join` する。出力のバイト列は同じ。各バイトのコピーは約 log2 n 回。
2. `compiler/bytecode.lm`: 定数表の索引(鍵 → 添字の `Map[String, Int]`)を使う `add_const(consts, index, c)` にした。鍵は種類の頭文字 + 値(`"i<n>"`・`"b1"`/`"b0"`・`"u"`・`"s<本文>"`)。重複の判定(同じ種類で等しい値。Int の 1 と Bool の true は別)と並び順(最初に使われた順)は、走査していたときと同じ。`compiler/codegen.lm` の `CgState` に `const_index` を足した。使われなくなった `same_const` は削除した(ADR 0094 の記述にある名前。意味は `const_key` が引き継ぐ)。
3. 回帰テスト(`test/integration/c1_scale_test.rb`、`test/c1_scale_helpers.rb`): 壁時計に頼らず、決定的な指標(確保した文字列のバイト数の累計、命令数)で検査する。(a) Json 整形の確保バイトが要素数にほぼ線形(4倍で 7倍未満。削減前は 14.8倍)・出力の60倍以内、(b) 定数表の追加の命令数が線形(定数4倍で 5倍未満。削減前は 15.8倍)・重複排除を保つ、(c) C1 の `build` 全体で、確保した文字列が `.lbc` の60倍以内で、入力2倍に対し確保バイト・命令数が 2.4倍未満。削減前のコードで3件とも失敗し、削減後に通ることを確かめた。
4. 変異テスト(`test/diff_sh3_mutations.rb` の2件と、`test/diff_sh3_collections_mutations.rb` の2件)を、新しい形に合わせた(`string-constants-never-shared` は、鍵が本文でなく長さだけの変異 `string-constants-keyed-by-length-only` に置き換えた。`constants-never-shared`: 索引を引かない変異、`int-and-bool-constants-confused`: Bool の true の鍵を Int の 1 と同じにする変異。どちらも差分テストが検出する)。**検出力は落としていない**(元の変異の意図は同じ)。

## ADR にない判断(暫定判断。ユーザー承認待ち)
- 回帰テストの閾値(確保バイトの60倍・成長 2.4倍・命令数 5.0倍など)は、削減後の実測(確保バイト/`.lbc` 約 28、成長 約 2.0)に余裕を持たせ、削減前の実測(約 184〜350、成長 約 3.5)で確実に失敗する値として決めた。閾値の根拠は実測のみで、理論値ではない。
- 計測の `bench/c1_scale.rb` は Linux の `/proc/self/clear_refs`(VmHWM のリセット)を使う(使えなければ最大値は段階をまたいで累積する)。開発道具なので `lib/` には入れない。
- C1 の入口(`compiler/main.lm`)の木全体の完走は、**通常のテスト・CI に入れない**(約585M 命令、機体の共有込みで約44分)。重い比較は、常駐 C1 の小さい入力で行う(ADR 0105)。

## 影響
- 変更: `compiler/{json,bytecode,codegen}.lm`、`test/diff_sh3_mutations.rb`。追加: `bench/c1_scale.rb`・`bench/c1_scale/`、`test/c1_scale_helpers.rb`・`test/c1_scale_programs.rb`、`test/integration/c1_scale_test.rb`、`docs/selfhost/c1-scale.md`・`c1-scale-measurements.json`、`docs/lessons/sh3-c1-scale.md`。
- C1 の `.lbc`(8.5MB)の命令数は、`join` の分だけ増える(`serialize` 段階が約 +4M 命令、15ファイル)。codegen は定数の索引で減る(15ファイル 4.3M → 2.9M、41ファイル 138.8M → 60.5M)。

## 結果(測ったもの)
`compiler/main.lm` の木全体(41ファイル): 削減前は15GB超で未完走 → 削減後は RSS 最大 **2.4GB**、585M 命令、C0 と `.lbc` が**バイト一致**(8,494,077 バイト)。

## 残る課題(別 Issue 案)
- codegen の `Luma::Bc.type_index` が、表の要素ごとに型の名前を作り直す(41ファイルで `Ty::name` 32.7M 命令)。残る二乗の項。
- 時間は VM の速さ(#90)が支配的: `Token::code`(66M)、`Json::quote`(82M)、`Std::Bytes::match_at`。
- 生存オブジェクトの数(最大 315万)を減らす表現の見直し。

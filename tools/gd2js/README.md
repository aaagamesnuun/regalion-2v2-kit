# gd2js：ルールとボットを JavaScript へ自動変換して、Node で速く回す

画面に依存しない GDScript（`src/tag/` のルール・札・ボット）を、字句解析 → 構文木 → JS 生成で自動変換する。手で写した JS は無い。`.gd` が増えたり変わったりしたら、変換し直すだけでよい（`play.mjs` と `check.mjs` は、古ければ自分で作り直す）。

**状態（2026-12-25、枝 `w/gd2js`）**：動く。作者の「キリがいいところで」の指示で、ここで一区切りにした。作りかけで動かない物は無い。ただし、下の「この版では確かめ直していない」範囲が残っている。

## 命令（作業フォルダの根で）

```
node tools/gd2js/convert.mjs                      # 変換だけ（束は build/rules.mjs。build/ は git に入らない）
node tools/gd2js/play.mjs --pattern=night_k --build=preset --brain0=yomi --brain1=old --seed-from=1 --seed-count=10 [--workers=4] [--out=ファイル]
nice -n 10 node tools/gd2js/check.mjs             # 採点（refuse → spec → fuzz → games → break）
nice -n 10 node tools/gd2js/check.mjs --stages=games --patterns=night_k --builds=any --brains=old,yomi --seeds=1,2
```

- `play.mjs` は「1試合の記録」を JSONL で出す。欄の説明はファイルの先頭にある。`max` は `src/tag/bot_max.gd` がある枝だけで使え、無い枝では1行のエラーで止まる。
- どちらも `--root=<別の作業フォルダ>` で、ほかの木の `.gd` を使える。採点は Godot を動かすので、ほかの枝は `git archive` で別の場所へ書き出したものを渡す（作業フォルダに `.godot` を書かせないため）。
- `check.mjs` は Godot を1本ずつ・1回60秒以内で動かし、答えを `build/traces/` に取っておく。`.gd` が同じあいだは使い回す。

## できた所

- 変換器、実行時の補助、対戦の実行、採点の命令。
- 変換できない書き方は、ファイル名と行を出して止まる（`spec/refuse.mjs` に 68 種の確かめ）。
- 採点は、1手ごとに、手・状態・出来事・選べる手の指紋と、状態の JSON、結果を比べる。食い違えば最初の1手と、状態のどこが違うかを出す。
- `fuzz` の段：でたらめに作った GDScript を両方に解かせて比べる。今回これで、試合では出ていなかった読み違いを見つけて直した。主な物：
  - `f(1).g(f(2))` は、Godot では引数が受け手より先
  - `-2 ** 2` は 4（符号ごと1つの数）、`-x ** 2` は `-(x ** 2)`
  - `const 表 := [7]` の `var x := 表[0]` は int になる（あとで `x *= 1.5` とすると切り捨てる）
  - `表[f()] = 値` は、値が先・鍵があと
  - `"" in "abc"` は false、int の `0 * -3` は -0 でなく 0

## 一致を確かめた範囲

**この版（この README と同じ commit）で確かめた物**

| 段 | 範囲 | 結果 |
|---|---|---|
| refuse | 対応していない書き方 68 種、実行時に止まるはずの使い方 51 回 | 見のがし 0 |
| spec | 小さな答え合わせ 418 件（ふつう・検査つきの両方の変換） | 食い違い 0。数学の関数は 8018 個のうち 12 個が末尾の1桁だけ違う |
| fuzz | 種 1〜3、関数 600 個（両方の変換） | 食い違い 0 |
| games | 19 パターン全部 × preset・swap × old・yomi、種 1：86 試合 5843 手（両方の変換） | 食い違い 0 |
| break | わざと壊した変換 12 種 | 12 種とも見つけた |

**一つ前の版（`6b8195b`）で一致したが、この版では確かめ直していない物**

| 範囲 | 結果（`6b8195b`） |
|---|---|
| any（くじ引きの山）× old、19 パターン：19 試合 1393 手 | 食い違い 0 |
| any × yomi、19 パターン：19 試合 1503 手 | 食い違い 0 |
| sealed・taba・draft・round × old、11 パターン：23 試合 1293 手 | 食い違い 0 |
| old 対 yomi（両方の向き）、6 パターン × 種 2：12 試合 724 手 | 食い違い 0 |
| `w/bot-max` の `8628bac`（bot_max 第2版）、preset × 19 パターン：19 試合 1370 手 | 手と状態は食い違い 0。4 手だけ `gain` の末尾の1桁が違う |
| `w/set2` の書き出し（新しい箱 night_u）：20 試合 1154 手 | 食い違い 0（変換器の手直しなしで通った） |

この版の変換器で、上の `w/bot-max` と `w/set2` の `.gd` が変換できる所までは確かめた。試合は進めていない。

## 残る食い違い

- **tanh・exp・log・sin・cos など**：OS の数学ライブラリと、末尾の1桁がまれに違う。`bot_max.gd` は tanh を使うので、読みの値打ち（`gain`）の末尾が違うことがある。同点の近くでは手が変わりうる（確かめた 1370 手では起きていない）。
- **`辞書.名前 = 値` で新しくできた鍵**：Godot では StringName になる。JS では String のまま。違いが出るのは `str(辞書)`・`typeof(鍵)`・`鍵 is String`・鍵の並べ替えだけ。今のルールとボットを読んだかぎり、影響する所は無い。`compiler.mjs` の `isTest` の注釈は、この点の説明が不正確なまま残っている。
- **速い方の変換**（`play.mjs` の既定）は、整数の足し算・引き算が 2^53 を超えたときと、辞書に無い鍵を直書きで読んだときに止まらない。`--checked` なら止まる。

## 未確認

- yomi の sealed・taba・draft・round。bot_max の preset 以外と、種 1 以外。
- この版の速さ（下の数字は一つ前の版）。
- `--workers` を3以上にした対戦。2 では、1 と同じ中身が出た（`6b8195b`）。

## 速さ（`6b8195b` で測定。1本どうし・同じ種・同じボット・preset、M1 Max、ほかの仕事も動いている状態）

| ボット・試合数 | Godot（`tools/bench.gd`） | JS（`play.mjs`） | 比 |
|---|---|---|---|
| old、night_k 99 試合 | 8.22 秒（12.0 試合/秒） | 0.59 秒（168 試合/秒） | 約 14 倍 |
| yomi、night_k 30 試合 | 20.66 秒（1.45 試合/秒） | 1.57 秒（19 試合/秒） | 約 13 倍 |
| max 第2版、night_k 10 試合 | 19.41 秒（0.52 試合/秒） | 1.40 秒（7.1 試合/秒） | 約 14 倍 |
| yomi、v040 15 試合 | 10.04 秒 | 1.22 秒 | 約 8 倍 |

起動の時間を含む。このあと「引数を先に計算する」などの直しを入れたので、少し変わっている可能性がある。

## 再開の一手目

1. この版で確かめ直していない範囲を回す。この PC なら Godot の答えが `build/traces/` にあるので、ほぼ JS 側だけで済む。
   ```
   nice -n 10 node tools/gd2js/check.mjs --stages=games --builds=any --brains=old
   nice -n 10 node tools/gd2js/check.mjs --stages=games --builds=any --brains=yomi
   nice -n 10 node tools/gd2js/check.mjs --stages=games --builds=sealed,taba,draft,round --brains=old
   nice -n 10 node tools/gd2js/check.mjs --stages=games --builds=preset --brains=old-yomi,yomi-old --seeds=2 --patterns=night_k,v040,purse,secret,hue,night_c
   ```
2. `w/bot-max` と `w/set2` の最新を `git archive` で書き出し、`--root=<書き出し先>` で採点する（bot_max は `--brains=max --builds=preset`）。
3. 速さを測り直す。`play.mjs` と `tools/bench.gd` を、同じ `--pattern=night_k --build=preset --brain=old --seed-from=1 --seed-count=99` で1本ずつ。

そのあと、時間を取れるときに：`--seeds` と `--fuzz` の種を増やした採点、`--workers` を増やした対戦。

## 気をつけること

- `tools/bench.gd:45` は `Patterns.apply` に作り方を渡していない（この枝ではそのまま。`w/bot-max` では直っている）。`play.mjs` は渡しているので、作り方ごとの決まり（BUILD_RULES）がある箱の swap・sealed は、同じ種でも bench.gd と違う試合になる。
- 組み込みの関数を足すときは、`builtins.mjs` の表、`runtime.mjs` の補助、`spec/` の答え合わせの3つをそろえる。
- 新しい書き方を通すときは、`spec/refuse.mjs` の「止まるはず」の行も見直す。

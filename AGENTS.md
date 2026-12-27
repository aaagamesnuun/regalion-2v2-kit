# カードプール作りの手引き（AI エージェント向け）

利用者は、カードゲーム「レガリオン 2vs2」のカードプール（箱）を作りたい人です。プログラムを書いたことがない人も多いので、専門用語を避けて日本語で話します。

## 進め方
1. **先に相談する。** 札を量産する前に、芯を1文・採用するキーワードと言葉・札の見本を数枚（その札で生まれる盤面の問題の例つき）を見せて、返事をもらう。
2. `python3 tools/box.py new <id> <名前>` → `boxes/<id>.txt` を書く。
3. `python3 tools/box.py build <id>` を、誤りが0になるまで直す。
4. `node tools/measure.mjs <id>` で測り、`out/<id>.md` の「強すぎ」「弱すぎ」と先後の片寄りだけを直して、測り直す。前後の数字を利用者に伝える。
5. 遊び方（Godot で `project.godot` を開いて F5）を案内する。

6. 「送って」と言われたら、`git add boxes/<id>.txt` だけを commit し、`git pull --rebase` → `git push`（main へ）。ほかの生成物（`docs/boxes/`・`src/tag/`）は GitHub 側が作り直すので、`git restore docs/boxes src/tag` で戻し、自分の `src/tag/pools/box_<id>.gd` は消してから pull する。強制の push はしない。

## 読む物
- 面白い箱にするための考え方：`docs/TIPS.md`（**相談の前に必ず読む**）
- 書式と頭の行：`docs/HOWTO.md`／使える文：`docs/WORDS.md`（ここに無い言い回しは誤りになる）／見本：`boxes/mihon.txt`／ルール：`docs/RULES.md`
- 絵：`art/cards.json`（id・名前・種類・動き・使用中の箱）。探すのは `python3 tools/box.py art <語> [--free]`。選んだら `art/thumbs/` の絵を実際に見て、名前と合うか確かめる。**絵は作らない・描かない。**

## 決まり
- 芯は「盤面を解決するパズルを、仲間と話し合いながら解く」。言葉と札は、面白いパズルが生まれるかで選ぶ。
- 直すのは `boxes/<id>.txt` だけ。`src/tag/pools/box_*.gd` と、`pool_list.gd`・`patterns.gd` の `boxes` の印の間は、道具が書く。ほかの人の箱と、前からある箱は変えない。
- 新しいキーワードがどうしても要るときだけ `docs/KEYWORDS.md`（コードを書く。先に利用者に断る）。
- 測った数字は、試合数といっしょに伝える。ボットの数字を「面白さ」と言わない。

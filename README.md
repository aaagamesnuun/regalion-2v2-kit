# レガリオン 2vs2　カードプールを作るキット

2人1組で盤面を解くカードゲーム「レガリオン 2vs2」の、**カードプール（箱）を、友達なら誰でも作れる**ようにした物です。
ここは招待された人だけが見られる場所です。リンクを外に送っても、招待されていない人には開けません。
書くのは札の表1つだけ。絵 1,131枚と、バランスを見るためのボットが最初から入っています。

- **絵は選ぶだけ** … 焼き上がった絵が入っています。描画も画像生成も要りません → [絵の一覧を見る](docs/art/README.md)
- **ボットがバランスを見る** … 数千戦を1〜数分で打って、強すぎる札と、先攻・後攻の片寄りを出します
- **みんなの箱が見られる** … 送られた箱は、札の絵つきで並びます → [みんなの箱](docs/boxes/README.md)
- **そのまま遊べる** … 作った箱はゲームに入り、ボット3人を相手に試せます

## いちばん楽な始め方：AI に頼む

このリポジトリを手元に置き、そのフォルダで Claude Code や Codex を開いて、こう頼みます（決まりは [AGENTS.md](AGENTS.md) に書いてあり、AI が自分で読みます）。

> 「海の生き物が、相方と入れかわりながら戦う」カードプールを作りたい。まずコンセプトと札の見本を見せて。

## 自分で作る

要る物：[Git](https://git-scm.com)・[GitHub CLI](https://cli.github.com)・[Python 3.9 以上](https://www.python.org)・[Node.js 22 以上](https://nodejs.org)。遊ぶときだけ [Godot 4.7](https://godotengine.org/download)（どれも無料）。

```sh
gh auth login                            # 最初の1回だけ。招待された GitHub アカウントで
gh repo clone aaagamesnuun/regalion-2v2-kit -- --depth 1
cd regalion-2v2-kit

python3 tools/box.py new umi 海の箱      # ひな形ができる → boxes/umi.txt を書く
python3 tools/box.py art 魚              # 絵を探す
python3 tools/box.py build umi           # 検査して、ゲームに入れる
node tools/measure.mjs umi               # ボットでバランスを見る → out/umi.md
```

Windows では `python3` を `python` に読みかえます。

- 札の書き方 → [docs/HOWTO.md](docs/HOWTO.md)
- 面白い箱にするための Tips → [docs/TIPS.md](docs/TIPS.md)
- 札に書ける文 → [docs/WORDS.md](docs/WORDS.md)
- 見本 → [boxes/mihon.txt](boxes/mihon.txt)（40枚の小さな箱）
- ゲームのルール → [docs/RULES.md](docs/RULES.md)、いまある箱の札 → [docs/cards/](docs/cards/README.md)

## 遊ぶ

Godot でこのフォルダの `project.godot` を開き、F5 を押します（最初だけ読みこみに少しかかります）。題の画面の右下「ほかの箱・作り方」から自分の箱を選びます。
このキットはひとり用（ボットが3人入る）です。オンラインの部屋にはつながりません。

## できた箱を送る

`boxes/<id>.txt` の1ファイルを `main` に入れるだけです。1〜2分で [みんなの箱](docs/boxes/README.md) に札の絵つきで出ます。直す所が残っていても出るので、途中の物でも送れます。

- **ブラウザだけで**：[boxes フォルダ](boxes) を開き、`Add file` → `Upload files` でファイルを置き、`Commit changes` を押す。
- **AI に**：「箱をみんなの所に送って」と頼む。
- **コマンドで**：`git add boxes/<id>.txt && git commit -m "箱：<名前>" && git pull --rebase && git push`

ほかの人の箱は直さず、感想は [Issues](../../issues) に書いてください。

## 素材について

札の絵は [Ink Studio](https://github.com/siliconjungle/shapeshift-labs-ink-studio)（MIT）で作った物です。曲と音は [audio/bgm/CREDITS.md](audio/bgm/CREDITS.md)・[audio/sets/CREDITS.md](audio/sets/CREDITS.md)、字は [fonts/](fonts/) の各ライセンスを見てください。

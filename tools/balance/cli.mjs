#!/usr/bin/env node
// バランス調整の口。使い方は tools/balance/README.md。
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { openDesk } from './lib/flow.mjs';
import { gamesFor } from './lib/findings.mjs';
import { STEP, headline, lean, toHtml } from './lib/report.mjs';

const HELP = `箱を1つ渡すと、外れた札 → 理由 → 直す案 → 直したらどうなるか、までを調べます。

  node tools/balance/cli.mjs <命令> --pattern=<箱の id> [--build=…] [--brain=…]

命令
  plan      試合を回さず、何戦いるかと、回す命令を出す
  look      試合を足して測る（--games=N。0 なら、いまの記録で報告だけ作り直す）
  try       直す案を、同じ種・同じ山で差し替えて測る（--pairs=N 案1つの組の目安。--cards=id,id か --patch='nk025.cost=2;nk025.hp=2' で名指し）
  confirm   選んだ案を、使っていない種で確かめ直す（--pairs=N。--patch='nk025.cost=2' で名指し）
  flow      look → try → confirm を続けて行う

どこで・だれが
  --build=preset|swap|sealed|draft|round|taba|lot   山の作り方（lot＝くじ引きの山。どの札も同じくらい出る）
  --brain=yomi        ボット（src/tag/bot_<名前>.gd と old。いちばん強いのは learned）。yomi,old と書くと、2つめ以降はくらべるために測る
  --rule.coins=1      その卓のルールの上書き（Game.CFG の名前）
  --targets=<file>    目標と許す幅（既定は tools/balance/targets.json ＋ targets/<箱の id>.json）
  --runner=node|godot|fake   試合を回す口（既定は node。変換器が無ければ godot。fake は作り物の箱）

どれだけ
  --seconds=50        命令ぜんぶの時間の上限（続きは同じ命令で）
  --jobs=4            この PC で同時に回す数（既定 1）
  --pcs=all           ほかの PC にも手伝ってもらう（gk sim）
  --records=a.jsonl   よそで貯めた記録を取りこむ（rules に、確定したルールが全部書いてある物だけ）
  --prior=a.jsonl     札を読んで付けた点（1行に cid と score）を、弱い見立てとして混ぜる。混ぜて判定が変わった札は報告に出る
  --out=<フォルダ>    置き場（既定 qa/balance/<箱>@<作り方>@<ボット>）　--fresh 最初から　--json 結果を JSON で標準出力に
`;
const COMMANDS = ['plan', 'look', 'try', 'confirm', 'flow'], KNOWN = ['_', 'rules', 'help', 'pattern', 'build', 'brain', 'targets', 'runner', 'games', 'pairs', 'rounds', 'cards', 'patch', 'seconds', 'jobs', 'pcs', 'records', 'out', 'fresh', 'json', 'prior'];
function parse(argv) {
  const o = { rules: {}, _: [] };
  for (const a of argv) {
    const m = a.match(/^--([^=]+)(?:=([\s\S]*))?$/);
    if (!m) { o._.push(a); continue; }
    if (m[1].startsWith('rule.')) o.rules[m[1].slice(5)] = /^-?\d+$/.test(m[2]) ? +m[2] : m[2]; else o[m[1]] = m[2] ?? true;
  }
  return o;
}
const list = (v, sep = ',') => (typeof v === 'string' ? v.split(sep).map(s => s.trim()).filter(Boolean) : []);
const num = (o, k, d) => { if (o[k] === undefined) return d; const n = Number(o[k]); if (!Number.isFinite(n) || n < 0) throw new Error(`--${k} は 0 以上の数で：${o[k]}`); return n; };
const pt = x => `${x >= 0 ? '+' : '−'}${Math.abs(100 * x).toFixed(1)}`, pc = x => `${(100 * x).toFixed(1)}%`;

// 端末に出す短いまとめ（くわしくは HTML と JSON）
function print(J, files) {
  const out = [], b = J.box;
  out.push(`■ ${b.name}（${b.pattern}・${b.build}）　${J.brain} どうし ${J.data.games.toLocaleString()} 戦${J.data.tries ? `・差し替え ${J.data.tries.toLocaleString()} 組` : ''}${J.data.confirms ? `・確かめ直し ${J.data.confirms.toLocaleString()} 組` : ''}`, `  ${headline(J)}`);
  for (const h of J.health) out.push(`  ${{ in: '○', unsure: '○', edge: '△', out: '×' }[h.state]} ${h.name} ${h.show === 'pc' ? `${pc(h.v)}（幅 ${pc(h.lo)}〜${pc(h.hi)}）` : `${h.v.toFixed(1)}（幅 ${h.lo.toFixed(1)}〜${h.hi.toFixed(1)}）`}　目標 ${h.show === 'pc' ? h.goal.map(x => `${(100 * x).toFixed(0)}`).join('〜') + '%' : h.goal.join('〜')}`);
  if (J.top.length) out.push('', '直す候補（点＝引いたときの勝率の差。同じ山の平均の札が 0）');
  J.top.slice(0, 8).forEach((t, i) => {
    out.push(` ${i + 1}. 《${t.name}》 コスト${t.cost}${t.stats ? ` ${t.stats}` : ''}　${lean(t.delta, t.tier)} ${pt(t.delta)}（幅 ${pt(t.lo)}〜${pt(t.hi)}）　${{ out: '外れ', maybe: '疑い', in: '幅の中', unsure: 'まだ分からない' }[t.tier] || t.tier}・${STEP[t.step]}`);
    if (t.by.swap) out.push(`    1枠の入れ替え ${pt(t.by.swap.v)}（±${(196 * t.by.swap.se).toFixed(1)}・${t.by.swap.n} 組）／見た記録だけなら ${pt(t.by.look.v)}`);
    if (t.why[0]) out.push(`    理由：${t.why.slice(0, 2).map(w => w.text).join(' ／ ')}`);
    // 決まった案（無ければ、いちばん上の案）と、名指しで測った案
    const f0 = t.fixes.find(x => x.choice) || t.fixes[0], named = t.fixes.filter(x => x.kinds?.includes('asked') && x.n);
    for (const f of [...new Set(named.length ? [...(f0?.choice ? [f0] : []), ...named] : f0 ? [f0] : [])]) out.push(`    ${f.choice ? '直し方' : t.step === 'keep' || named.length ? '試した案' : '案'}：${f.label}${f.n ? `　効き目 ${pt(f.mean)} ±${(196 * f.sd).toFixed(1)}（${f.n} 組・勝敗が変わった ${f.flips}）→ 残り ${pt(f.after.mean)}` : `　見込み ${pt(f.pred)}（まだ測っていない）`}${t.verdict && f.patch === t.verdict.patch ? `　確かめ直し ${pt(t.verdict.v)} ±${(196 * t.verdict.se).toFixed(1)}（${t.verdict.n} 組）` : ''}${f.label === f.patch ? '' : `　[${f.patch}]`}`);
    if (t.step === 'adopt' && t.place) out.push(`    直す所：${t.place.file}:${t.place.line}`);
    if (t.step === 'human' && t.human[0]) out.push(`    人が決める：${t.human[0]}`);
  });
  const rules = J.rules.filter(r => r.shape);
  if (rules.length) out.push('', '試したルール（同じ種・同じ山で、前 → 後）');
  for (const r of rules) out.push(`  ${r.text}：先攻の勝ち ${pc(r.shape.first.before)} → ${pc(r.shape.first.after)}（差 ${pt(r.shape.first.diff)} ±${(196 * r.shape.first.se).toFixed(1)}）・片側の手番 ${r.shape.turns.before.toFixed(1)} → ${r.shape.turns.after.toFixed(1)}・${r.shape.n} 組${r.text === r.patch ? '' : `　[${r.patch}]`}`);
  for (const n of J.notes) out.push('', `※ ${n}`);
  out.push('', '次にすること');
  J.next.slice(0, 5).forEach((n, i) => out.push(` ${i + 1}. ${n.what}　— ${n.why}${(n.do || []).map(x => `\n    ・${x}`).join('')}${n.cmd ? `\n    ${n.cmd}` : ''}`));
  if (files) out.push('', `報告：${files.html}`, `JSON：${files.json}`);
  return out.join('\n');
}

export async function main(argv, say = s => console.error(s)) {
  const o = parse(argv), cmd = o._[0], wrong = Object.keys(o).filter(k => !KNOWN.includes(k));
  if (!cmd || o.help) { console.log(HELP); return 0; }
  if (!COMMANDS.includes(cmd) || o._.length > 1) { console.error(`知らない命令「${o._.join(' ')}」。あるのは ${COMMANDS.join('・')}（くわしくは --help）`); return 2; }
  if (wrong.length) { console.error(`知らない引数 --${wrong[0]}（くわしくは --help。ルールの上書きは --rule.名前=値）`); return 2; }
  if (!o.pattern) { if (o.runner === 'fake') o.pattern = 'fake-2'; else { console.error('--pattern=<箱の id> が要ります（例 --pattern=night_k）'); return 2; } }
  const desk = await openDesk({ pattern: o.pattern, build: o.build, rules: o.rules, brain: list(o.brain), runner: o.runner, targets: o.targets, out: o.out, fresh: o.fresh, prior: o.prior, seconds: num(o, 'seconds', 0), jobs: num(o, 'jobs', 1), pcs: o.pcs === true ? 'all' : o.pcs, say });
  try {
    if (cmd === 'plan') { console.log(await plan(desk)); return 0; }
    const games = num(o, 'games', cmd === 'look' ? (o.records ? 0 : 40) : 0), pairs = num(o, 'pairs', cmd === 'confirm' ? 400 : 200);
    if (cmd === 'look') await desk.look({ games, records: list(o.records) });
    if (cmd === 'flow') {
      const want = num(o, 'games', gamesFor(0.02, { cards: sizeOf(desk) })), have = desk.measured().S.games;
      if (o.records) await desk.look({ records: list(o.records) });
      if (have < want) await desk.look({ games: want - have });
    }
    if (cmd === 'try' || cmd === 'flow') await desk.tryOut({ pairs, rounds: num(o, 'rounds', 3), cards: list(o.cards), patches: list(o.patch, ';') });
    if (cmd === 'confirm' || (cmd === 'flow' && desk.chosen().length && !desk.late())) await desk.confirm({ pairs: cmd === 'flow' ? pairs * 2 : pairs, named: cmd === 'confirm' ? list(o.patch, ';') : [] });
    const J = await desk.summary(), files = { json: path.join(desk.dir, 'report.json'), html: path.join(desk.dir, 'report.html') };
    fs.writeFileSync(files.json, JSON.stringify(J, null, 1));
    fs.writeFileSync(files.html, toHtml(J, print(J)));
    console.log(o.json ? JSON.stringify(J) : print(J, files));
    return 0;
  } finally { desk.close(); }
}
const sizeOf = d => (d.build === 'preset' ? new Set(Object.values(d.box.presets || {}).flatMap(p => p.cards)).size || 40 : d.box.cards.filter(c => c.box !== false && !c.token).length);

async function plan(d) {
  const S = d.measured().S, cards = sizeOf(d), g = se => gamesFor(se, { S: S.games ? S : null, cards }), pace = d.pace(d.main), time = n => (pace ? `・1本で約 ${n * pace < 90 ? `${Math.ceil(n * pace)} 秒` : `${Math.ceil(n * pace / 60)} 分`}` : ''), J = await d.summary();
  return [`■ ${d.box.name}（${d.pattern}・${d.build}）　測る札 ${cards} 種・${d.main} どうし　いま ${S.games} 戦`, `  必要な試合数（推定${S.games >= 50 ? '。いまの記録のぶれから' : ''}）：札1枚を ±4 点まで ${g(0.02).toLocaleString()} 戦${time(g(0.02))}／±2.5 点まで ${g(0.0125).toLocaleString()} 戦${time(g(0.0125))}`,
    `  差し替え：案1つ 200 組で ±6 点・400 組で ±4.5 点・800 組で ±3 点（推定。勝敗が変わる試合が2割のとき）`, '', '次にすること', ...J.next.map((n, i) => ` ${i + 1}. ${n.what}　— ${n.why}${n.cmd ? `\n    ${n.cmd}` : ''}`)].join('\n');
}

if (process.argv[1] && fs.realpathSync(process.argv[1]) === fs.realpathSync(fileURLToPath(import.meta.url))) main(process.argv.slice(2)).then(c => { process.exitCode = c; }, e => { console.error(`止まりました：${e.message}`); if (process.env.DEBUG) console.error(e.stack); process.exitCode = 1; });

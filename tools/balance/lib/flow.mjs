// 通しの流れ：測る（look。候補を絞る）→ 1枠の入れ替えと直す案を同じ種で測る（try）→ 使っていない種で確かめ直す（confirm）。
// 記録と帳面は1つの箱につき1つのフォルダ。途中で止めても、同じ命令で続きから。箱の札が変わったら、前の記録は old-N/ へよけて最初から。
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
import { ROOT, makeRunner, pickRunner } from './runners.mjs';
import { loadTargets } from './targets.mjs';
import { keyOf, readJsonl, ruleKey } from './records.mjs';
import { applyTo, cardsOf, isRule, parsePatch } from './patch.mjs';
import { askRates, explain, fixesFor, gamesFor, health, isRandom, kappaOf, matesFor, measure, ruleIdeas, suspects } from './findings.mjs';
import { FINE, tierOf } from './strength.mjs';
import { collect, learnKappa, mixture, pick, shift, survivors, swapOf, together, verdict, weigh } from './trial.mjs';
import { lineOf, sourceOf } from './place.mjs';
import { Phi } from './math.mjs';

const SEEDS = { look: 1, try: 100001, confirm: 200001 };      // 見つける・試す・確かめる、の種は重ねない
const MAX_CARDS = 4, DEEP = 14;                               // 1回に狙って入れる札の数／上から何枚までに無ければ飛ばす
const md5 = v => crypto.createHash('md5').update(typeof v === 'string' ? v : JSON.stringify(v)).digest('hex').slice(0, 12);
const now = () => { const d = new Date(Date.now() + 9 * 3600e3); return d.toISOString().slice(0, 16).replace('T', ' '); };      // 日本時間
const slim = r => ({ v: r.v, pattern: r.pattern, build: r.build, seed: r.seed, game: r.game, brains: r.brains, w: r.w, f: r.f, t: r.t, fat: r.fat, life: r.life, pairs: r.pairs });

const plain = s => ({ patch: s.patch, label: s.label, rate: s.rate, pen: s.pen, kinds: s.kinds, text: s.text ?? null, notes: s.notes || [] });
const BUILT = b => !isRandom(b) && b !== 'preset';            // ボットが札を選んで組む作り方（点が動くと、山に入る札も変わる）

export async function openDesk(o) {
  const runnerName = o.runner === 'fake' ? 'fake' : pickRunner(o.runner || 'auto'), T = loadTargets(o.pattern, o.targets), rules = o.rules || {};
  const make = (build, dir) => makeRunner(runnerName, { pattern: o.pattern, build, rules, world: o.world }, { jobs: o.jobs || 1, pcs: o.pcs || '', dir });
  const box = await make(o.build || '', '').cards(), build = box.build;
  const has = b => runnerName === 'fake' || b === 'old' || fs.existsSync(path.join(ROOT, `src/tag/bot_${b}.gd`)), brains = o.brain?.length ? o.brain : [runnerName === 'fake' ? 'fake' : T.brains.find(has) || 'old'];
  const missing = brains.filter(b => !has(b));
  if (missing.length) throw new Error(`ボットがありません：${missing.join('・')}（src/tag/bot_<名前>.gd）`);
  const extra = Object.entries(rules).map(([k, v]) => `${k}=${v}`).join(','), dir = path.resolve(o.out || path.join(ROOT, 'qa/balance', [o.pattern, build, brains[0], extra].filter(Boolean).join('@')));
  fs.mkdirSync(dir, { recursive: true });
  const desk = new Desk({ dir, box, T, rules, brains, pattern: o.pattern, build, runner: make(build, dir), say: o.say || (() => {}), until: o.seconds ? performance.now() + o.seconds * 1000 : Infinity, opt: o, hint: o.prior ? readHint(o.prior, box) : null });
  desk.lock();
  desk.load(!!o.fresh);
  return desk;
}

// 札を読んで付けた点（1行に { cid, score }）を、平均0・ばらつき1にそろえる
function readHint(file, box) {
  if (!fs.existsSync(file)) throw new Error(`見立てのファイルがありません：${file}`);
  const own = new Set(box.cards.map(c => c.id)), rows = readJsonl(file).filter(r => own.has(r.cid ?? r.id) && Number.isFinite(r.score));
  if (rows.length < 10) throw new Error(`見立てが読めたのは ${rows.length} 枚だけです（10 枚から。{ "cid": …, "score": … }）：${file}`);
  const m = rows.reduce((a, r) => a + r.score, 0) / rows.length, sd = Math.sqrt(rows.reduce((a, r) => a + (r.score - m) ** 2, 0) / rows.length) || 1;
  return { file, n: rows.length, z: Object.fromEntries(rows.map(r => [r.cid ?? r.id, Math.max(-2.5, Math.min(2.5, (r.score - m) / sd))])) };
}

class Desk {
  constructor(x) { Object.assign(this, x); this.main = this.brains[0]; this.cache = {}; }

  // ---------------------------------------------------------------- 置き場と帳面
  file(n) { return path.join(this.dir, n); }
  lock() {
    const f = this.file('lock');
    if (fs.existsSync(f)) { const pid = +fs.readFileSync(f, 'utf8'); let on = pid !== process.pid; try { if (on) process.kill(pid, 0); } catch { on = false; } if (on) throw new Error(`同じ置き場を別の命令が使っています（番号 ${pid}）：${this.dir}`); }
    fs.writeFileSync(f, String(process.pid));
  }
  close() { fs.rmSync(this.file('lock'), { force: true }); }
  load(fresh) {
    const f = this.file('book.json'), old = fs.existsSync(f) ? JSON.parse(fs.readFileSync(f, 'utf8')) : null;
    if (old && !fresh && (old.pattern !== this.pattern || old.build !== this.build || old.brain !== this.main)) throw new Error(`この置き場は ${old.pattern}・${old.build}・${old.brain} の物です。--out を変えるか、--fresh で最初から：${this.dir}`);
    const preset = this.build === 'preset', mark = md5({ cards: this.box.cards.filter(c => c.token || c.box !== false).map(({ rate, calc, name, ink, text, rarity, color, taba, ...c }) => (preset ? c : { ...c, rarity, color, taba })), rules: this.box.rules, presets: preset ? this.box.presets : null }), code = this.codeMark();
    this.book = old;
    if (old && (fresh || old.box !== mark)) {
      let n = 1;
      while (fs.existsSync(this.file(`old-${n}`))) n++;
      fs.mkdirSync(this.file(`old-${n}`));
      for (const x of fs.readdirSync(this.dir)) if (/\.(jsonl|json|html)$/.test(x)) fs.renameSync(this.file(x), path.join(this.file(`old-${n}`), x));
      this.say(`${old.box !== mark ? '箱の札かルールが変わったので' : '--fresh なので'}、前の記録は old-${n}/ によけて、最初から測ります。`);
      this.book = null;
    }
    this.book ??= { v: 1, pattern: this.pattern, build: this.build, brain: this.main, rules: this.rules, box: mark, code, commit: this.commit(), started: now(), next: { look: {}, try: SEEDS.try, confirm: SEEDS.confirm }, plans: {}, rulePlans: [], confirms: [], rates: {}, log: [], history: old ? [...(old.history || []), old.last].filter(Boolean) : [] };
    if (this.book.code !== code) { this.book.mixed = true; this.book.code = code; }
    this.save();
  }
  save() { const f = this.file('book.json'); fs.writeFileSync(f + '.tmp', JSON.stringify(this.book, null, 1)); fs.renameSync(f + '.tmp', f); }
  commit() { try { return execFileSync('git', ['rev-parse', '--short', 'HEAD'], { cwd: ROOT, encoding: 'utf8', stdio: ['ignore', 'pipe', 'ignore'] }).trim(); } catch { return ''; } }
  // ルールとボットの .gd と、ボットの目安（RATE）の指紋。札の数字は箱の指紋のほうで見る
  codeMark() {
    if (this.runner.name === 'fake') return 'fake';
    const list = ['game', 'cards', 'bot', 'swap', 'build', 'series', 'ext', ...this.brains.filter(b => b !== 'old').map(b => `bot_${b}`)].concat(this.brains.includes('learned') ? ['bot_max', 'bot_lethal', 'bot_value'] : []).map(n => `src/tag/${n}.gd`).concat(this.brains.includes('learned') ? ['src/tag/bot_weights.json'] : []), e = path.join(ROOT, 'src/tag/ext');
    if (fs.existsSync(e)) for (const f of fs.readdirSync(e).sort()) if (f.endsWith('.gd')) list.push(`src/tag/ext/${f}`);
    return md5(list.map(f => (fs.existsSync(path.join(ROOT, f)) ? md5(fs.readFileSync(path.join(ROOT, f), 'utf8')) : '-')).join() + this.box.cards.map(c => c.rate).join());
  }
  read(name) { return (this.cache[name] ??= fs.existsSync(this.file(name)) ? readJsonl(this.file(name)) : []); }
  append(name, recs) { if (!recs.length) return; const a = this.read(name); a.push(...recs); fs.appendFileSync(this.file(name), recs.map(r => JSON.stringify(r) + '\n').join('')); }
  look_(b) { return this.read(`look.${b}.jsonl`); }
  left() { return this.until === Infinity ? 0 : Math.max(1, Math.floor((this.until - performance.now()) / 1000)); }      // 0＝時間の上限なし
  late() { return performance.now() > this.until - 1500; }

  /** 試合を回して file に足す。戻り値：終わった種 */
  async play(what, file, job, keep) {
    let games = 0, replays = 0, seat = 0;
    const r = await this.runner.play({ seconds: this.left(), ...job, take: recs => { games += recs.length; for (const x of recs) for (const p of x.pairs || []) { replays++; if (p.side === 'seat') seat++; } this.append(file, keep ? recs.map(keep) : recs); } }), arms = (job.tries || []).filter(t => !/^[!%^]/.test(t)).length;
    for (const w of r.warn || []) this.say(`注意：${w}`);
    if (r.failed.length) this.say(`失敗した種が ${r.failed.length} 個：${r.failed[0].error}`);
    if (!r.done.length && r.failed.length) throw new Error(`1つも回りませんでした：${r.failed[0].error}`);
    this.book.log.push({ at: now(), what, runner: this.runner.name, brain: job.brain, seeds: r.done.length, games, replays, ...(arms && r.done.length >= 10 ? { gain: +(seat / arms / r.done.length).toFixed(3) } : {}), sec: +r.sec.toFixed(1) });
    return r.done;
  }
  pace(brain) { const l = this.book.log.filter(x => x.brain === `${brain},${brain}` && x.runner === this.runner.name && x.games + x.replays >= 5), n = l.reduce((a, x) => a + x.games + x.replays, 0); return n && !this.runner.parallel ? l.reduce((a, x) => a + x.sec, 0) / n : 0; }      // 1試合の秒

  // ---------------------------------------------------------------- 1 測る
  async look({ games = 0, records = [] } = {}) {
    for (const f of records) this.take(f);
    if (!games) return;
    for (const b of this.brains) {
      const per = this.build === 'swap' ? 2 : 1, from = this.book.next.look[b] || SEEDS.look, count = Math.ceil(games / per);
      if (from + count > SEEDS.try) throw new Error('見つける種を使い切りました（--fresh で最初から）');
      if (this.late()) break;
      this.say(`測る：${b} どうし ${count * per} 戦（種 ${from}〜）`);
      const done = await this.play('look', `look.${b}.jsonl`, { from, count, brain: `${b},${b}` });
      this.book.next.look[b] = Math.max(from, ...done.map(s => s + 1));
      this.save();
      if (done.length < count) this.say(`時間の上限で ${done.length * per} 戦まで。続きは同じ命令で足せます。`);
    }
  }
  // よそで貯めた記録を取りこむ（同じ箱・同じ作り方・同じボットの物だけ。同じ試合は1回）
  take(f) {
    let n = 0, off = 0, bare = 0;
    const want = ruleKey(this.box.rules), all = Object.keys(this.box.rules || {});
    for (const b of this.brains) {
      const had = new Set(this.look_(b).map(keyOf)), ok = [];
      for (const r of readJsonl(f)) {
        if (r.pattern !== this.pattern || r.build !== this.build || r.patch || (r.brains || []).some(x => x !== b)) { off++; continue; }
        if (!all.every(k => k in (r.rules || {}))) { bare++; continue; }      // ルールが全部は書いていない記録は、コインの枚数などが違っても気づけない
        if (ruleKey(r.rules) !== want) { off++; continue; }
        if (!had.has(keyOf(r))) { had.add(keyOf(r)); ok.push(r); }
      }
      this.append(`look.${b}.jsonl`, ok);
      const top = ok.reduce((a, r) => (r.seed < SEEDS.try ? Math.max(a, r.seed + 1) : a), this.book.next.look[b] || 1);
      this.book.next.look[b] = top;
      n += ok.length;
    }
    this.save();
    this.say(`取りこみ：${path.basename(f)} から ${n} 戦${off ? `（箱・作り方・ボット・ルールの違う ${off} 行は使わない）` : ''}${bare ? `　ルールが全部は書いていない ${bare} 行も使わない（同じ条件か確かめられない。記録の rules に、確定したルールを全部書く）` : ''}`);
  }

  // ---------------------------------------------------------------- 集計
  measured() {
    const recs = this.look_(this.main), key = recs.length;
    if (!key) return { S: { games: 0, cards: [] }, others: [] };
    if (this.m?.key !== key) this.m = { key, ...measure(recs, this.box, this.T, { hint: this.hint?.z }), others: this.brains.slice(1).concat(fs.readdirSync(this.dir).map(f => f.match(/^look\.(\w+)\.jsonl$/)?.[1]).filter(b => b && !this.brains.includes(b))).filter(b => this.look_(b).length >= 30).map(b => ({ brain: b, ...measure(this.look_(b), this.box, this.T, { deep: false }) })) };
    return this.m;
  }
  rows(name) { const recs = this.read(name); if (this.cache[name + '#']?.n !== recs.length) this.cache[name + '#'] = { n: recs.length, rows: collect(recs) }; return this.cache[name + '#'].rows; }
  card(id) { return this.measured().S.cards.find(c => c.id === id) || null; }
  mates() { return Object.fromEntries(this.measured().S.cards.filter(c => c.se !== null).map(c => [c.id, { mean: c.mean, sd: c.sd, goal: c.goal }])); }
  info(id) { return this.box.cards.find(c => c.id === id); }
  async rates(patches) {
    const need = [...new Set(patches)].filter(p => !(p in this.book.rates));
    if (need.length) { const got = await this.runner.rates(need); for (const p of need) this.book.rates[p] = got[p] ?? null; this.save(); }
    return Object.fromEntries(patches.map(p => [p, this.book.rates[p] ?? NaN]));
  }
  kappa() {
    const m = this.measured(), k0 = kappaOf(this.box, m.S, this.T), all = Object.values(this.book.plans).flatMap(p => p.all.filter(x => !x.free)), rows = this.rows('try.jsonl');
    if (!rows.length || !all.length) return { mean: k0[0], sd: k0[1], n: 0 };
    const k = learnKappa(rows, Object.fromEntries(all.map(x => [x.patch, x.rate])), k0);
    return { mean: Math.max(0.004, k.mean), sd: Math.max(0.004, k.sd), n: k.n };
  }
  // 差し替えの組：試した分と、答えの出た確かめ直しの分（答えを出したあとは、次の案を考える材料にしてよい）
  seen() { const done = this.book.confirms.filter(c => c.done); return [...this.rows('try.jsonl'), ...this.rows('confirm.jsonl').filter(r => done.some(c => r.seed >= c.from && r.seed < c.from + c.seeds))]; }
  weighed(plan, all = plan.all, rows = this.seen()) { const c = this.card(plan.id), k = this.kappa(); return c ? weigh(rows, all, c, { kappa: [k.mean, k.sd], mates: this.mates() }) : null; }
  // その札の、いまの外れ：見た記録 ＋ 1枠の入れ替え（あれば）
  state(id) {
    const c = this.card(id), plan = this.book.plans[id], d = plan && this.weighed(plan)?.delta;
    return c && d?.n ? this.retier(c, d) : c;
  }
  retier(c, { mean, sd, raw }) {
    const out = 1 - Phi((c.band - mean) / sd) + Phi((-c.band - mean) / sd), se = 1 / Math.sqrt(1 / c.se ** 2 + 1 / raw.se ** 2);
    return { ...c, mean, sd, lo: mean - 1.96 * sd, hi: mean + 1.96 * sd, out, both: se, tier: tierOf(out, this.T.sure, se <= FINE * c.band) };
  }

  // ---------------------------------------------------------------- 2 差し替えて測る
  /** pairs＝案1つあたりの組の目安。悪い案をやめたぶんは、残った案に回る */
  async tryOut({ pairs = 200, rounds = 3, cards = [], patches = [] } = {}) {
    const m = this.measured();
    if (!m.S.games) { this.say('まだ測っていません。先に look で試合を貯めてください。'); return; }
    await this.choose(cards, patches);
    let live = Object.values(this.book.plans).filter(p => !p.done), rules = this.book.rulePlans.filter(r => !r.done);
    if (!live.length && !rules.length) { this.say(Object.values(this.book.plans).length ? '新しく試す札はありません（外れ・疑いの札は、もう案が決まっています）。' : '試す札がありません（いまの記録では、外れ・疑いの札が無い）。--cards=<札の id> か --patch=\'<札>.cost=2\' で名指しできます。'); }
    if (live.length) this.say(`差し替え：${live.map(p => `${this.info(p.id).name}（${p.alive.length} 案）`).join('・')}`);
    const budget = pairs * live.reduce((a, p) => a + p.alive.length + 1, 0);
    for (let r = 1; r <= rounds && !this.late(); r++) {
      live = live.filter(p => !p.done);
      const arms = live.flatMap(p => [p.swap, ...p.alive]);
      if (!arms.length && !(r === 1 && rules.length)) break;
      const each = arms.length ? Math.ceil(budget / rounds / arms.length) : pairs, count = Math.max(4, Math.ceil(each / this.gain())), from = this.book.next.try;
      if (from + count > SEEDS.confirm) throw new Error('試す種を使い切りました（--fresh で最初から）');
      const done = await this.play('try', 'try.jsonl', { from, count, brain: `${this.main},${this.main}`, tries: [...arms, ...rules.map(x => '!' + x.patch)], ...this.aim(live.map(p => p.id), rules.length > 0) }, slim);
      this.book.next.try = Math.max(from, ...done.map(s => s + 1));
      for (const p of live) this.judge(p, r === rounds);
      this.save();
      this.say(`  ${r} 回目：${done.length} の種。残った案 ${live.map(p => `${this.info(p.id).name} ${p.done ? '決まり' : p.alive.length}`).join('・')}`);
      if (done.length < count) { this.say('時間の上限です。続きは同じ命令で。'); return; }
    }
    for (const r of rules) if (this.rows('try.jsonl').some(x => x.p === r.patch)) r.done = true;
    this.save();
    if (Object.values(this.book.plans).every(p => p.done)) await this.mix(pairs);
  }
  // どの札の、どの案を試すか
  async choose(cards, patches) {
    const m = this.measured(), P = this.book.plans, put = (id, all) => { P[id] = { id, made: now(), swap: P[id]?.swap || swapOf(id, matesFor(id, this.box, m.S)), all, alive: all.map(x => x.patch), done: false, choice: null, verdict: null, no: P[id]?.no || [], turn: P[id]?.turn || 0 }; return P[id]; };
    for (const text of patches) {
      for (const k of Object.keys(parsePatch(text).rules)) if (!(k in (this.box.rules || {}))) throw new Error(`ルールの名前がありません：${k}`);
      if (isRule(text)) { if (!this.book.rulePlans.some(r => r.patch === text)) this.book.rulePlans.push({ patch: text, text, done: false }); continue; }
      const ids = cardsOf(text);
      if (ids.length !== 1) throw new Error(`1つの案は1枚の札だけにしてください：${text}（まとめて入れたときの影響は、自動で見ます）`);
      if (!this.info(ids[0])) throw new Error(`札がありません：${ids[0]}`);
      if (!this.card(ids[0])) throw new Error(`《${this.info(ids[0]).name}》は、いまの記録に1度も出ていません（山に入っていない）`);
      applyTo(this.info(ids[0]), parsePatch(text).cards[ids[0]]);      // 場所が無ければ、ここで止まる
      const rate = (await this.rates([text]))[text], free = !Number.isFinite(rate) || Math.abs(rate) < 0.05 || /\.kw=/.test(text), one = { patch: text, label: text, rate: Number.isFinite(rate) ? rate : 0, pen: 0, kinds: ['asked'], text: null, free };
      const id = ids[0], p = P[id] && !P[id].done ? P[id] : Object.assign(put(id, P[id]?.all || []), { alive: [] }), had = p.all.find(x => x.patch === text);      // 前に測った案は残し、名指しの案だけを回す
      if (had) had.kinds = [...new Set([...had.kinds, 'asked'])]; else p.all.push(one);
      if (!p.alive.includes(text)) p.alive.push(text);
    }
    if (!patches.length) for (const r of ruleIdeas(health(m, this.T), this.box.rules || {})) if (!this.book.rulePlans.some(x => x.patch === r.patch)) this.book.rulePlans.push({ patch: r.patch, text: r.text, want: r.want, done: false });
    const open = Object.values(P).filter(p => !p.done).length, list = cards.length ? cards.map(id => { const c = this.card(id); if (!c) throw new Error(`札がありません（または記録に出ていません）：${id}`); return c; }) : patches.length ? [] : suspects(m.S, this.T).filter(c => !P[c.id] || this.again(P[c.id])).slice(0, Math.max(0, MAX_CARDS - open));
    if (!list.length) return;
    const rates = await this.rates(askRates(list, this.box, this.T)), k = this.kappa();
    for (const { id } of list) {
      const c = this.state(id);
      const was = P[c.id], no = new Set([...(was?.no || []), ...(was?.verdict && was.verdict !== 'adopt' ? [was.choice] : [])]);      // 確かめ直しで通らなかった案は、もう出さない
      put(c.id, fixesFor(c, this.box, this.T, rates, [k.mean, k.sd], [], { keep: this.T.fix.keep + no.size }).list.filter(s => !no.has(s.patch)).slice(0, this.T.fix.keep).map(plain));
      Object.assign(P[c.id], { no: [...no], turn: (was?.turn || 0) + 1 });
      if (!P[c.id].all.length) P[c.id].done = true;
    }
    this.save();
  }
  // もう1度調べる札か：確かめ直しで通らなかった／変えないと決めたあとに試合が3割より多く足されて、まだ外れに見える
  again(p) { return p.done && (p.turn || 1) < 3 && (['short', 'drop'].includes(p.verdict) || ((!p.choice || p.verdict === 'keep') && this.measured().S.games >= 1.3 * (p.games || 0) && ['out', 'maybe'].includes(this.state(p.id).tier))); }
  // 1つの種から、案1つにつき何組取れるか（その札を引いたチームの数）。前の回の実績から
  gain() { return Math.max(0.1, this.book.log.filter(l => l.gain).at(-1)?.gain ?? (this.build === 'preset' ? 1 : 0.5)); }
  // 用意された山でなければ、調べる札を必ず誰かの山に入れる
  aim(ids, whole = false) { return this.build === 'preset' ? { deep: whole ? 0 : DEEP } : { focus: ids.slice(0, MAX_CARDS), deep: whole ? 0 : DEEP }; }
  judge(plan, last) {
    const c = this.state(plan.id), k = this.kappa();
    if (!c) return;
    // 覚えた効き目で案を作り直し、いまの案より良くなりそうな物があれば足す（はじめの見込みが外れて、どれも行きすぎ・足りないときのため）
    if (!last && (plan.grown || 0) < 2) {
      const rates = Object.fromEntries(askRates([c], this.box, this.T).map(p => [p, this.book.rates[p] ?? NaN])), had = new Set([...plan.all.map(x => x.patch), ...(plan.no || [])]);
      const more = fixesFor(c, this.box, this.T, rates, [k.mean, k.sd], [], { keep: 5 }).list.filter(x => !had.has(x.patch)).map(plain), w = this.weighed(plan, [...plan.all, ...more]), good = w.cands.filter(x => more.some(y => y.patch === x.patch) && x.best >= 0.25).slice(0, 2);
      for (const x of good) { plan.all.push(more.find(y => y.patch === x.patch)); plan.alive.push(x.patch); }
      if (good.length) plan.grown = (plan.grown || 0) + 1;
    }
    const w = this.weighed(plan), s = survivors(w), named = plan.all.filter(x => x.kinds.includes('asked')).map(x => x.patch), asked = named.length > 0, at = this.state(plan.id), fine = !asked && w.delta.n > 0 ? 1 - at.out : 0;      // fine＝測り直したら、許す幅の中だった見込み
    plan.alive = plan.alive.filter(p => s.keep.includes(p) || named.includes(p));
    if (!last && (asked || (!s.done && plan.alive.length && at.tier !== 'in'))) return;      // 名指しの案は、頼まれた組の数まで測る
    const best = pick({ cands: w.cands.filter(x => x.n > 0) });      // 測った案の中から選ぶ
    plan.done = true;
    plan.choice = best && fine <= 0.5 && best.best >= 0.05 && best.left < w.none.left ? best.patch : null;
    plan.enough = best ? best.inside : 0;
    plan.games = this.measured().S.games;
  }
  chosen() { return Object.values(this.book.plans).filter(p => p.done && p.choice && !['drop', 'short', 'keep'].includes(p.verdict)); }
  // 選んだ案どうしの影響
  async mix(pairs) {
    const list = this.chosen().map(p => p.choice).slice(0, MAX_CARDS);
    if (list.length < 2) return;
    const have = this.rows('try.jsonl').filter(r => r.side === 'team' && r.p.split('/').every(q => list.some(p => p.split('/').includes(q)))).length;
    if (have >= pairs || this.late()) return;
    const from = this.book.next.try, count = Math.ceil((pairs - have) / (this.build === 'preset' ? 0.8 : 0.5));
    this.say(`案どうしの影響：${list.length} 案を、くじで入れたり入れなかったりして ${count} の種`);
    const done = await this.play('mix', 'try.jsonl', { from, count, brain: `${this.main},${this.main}`, mix: list, ...this.aim(list.flatMap(cardsOf)) }, slim);
    this.book.next.try = Math.max(from, ...done.map(s => s + 1));
    this.save();
  }

  // ---------------------------------------------------------------- 3 確かめ直す（使っていない種・基準は先に書く）
  /** named＝名指しの案（1枚につき1つ）。無ければ、try で選んだ案 */
  async confirm({ pairs = 400, named = [] } = {}) {
    let c = this.book.confirms.at(-1);
    if (!c || c.done) {
      if (named.length && !this.measured().S.games) { this.say('まだ測っていません。先に look で試合を貯めてください。'); return; }
      if (named.length) {
        if (named.some(isRule)) throw new Error('ルールの案は try で測ってください（確かめ直しは札だけ）');
        await this.choose([], named);
        for (const p of Object.values(this.book.plans)) { const own = named.filter(t => cardsOf(t)[0] === p.id); if (own.length > 1) throw new Error(`確かめ直す案は、札1枚につき1つにしてください：${own.join(' ')}`); if (own.length) Object.assign(p, { choice: own[0], done: true, verdict: null }); else if (p.choice && p.verdict !== 'adopt') p.wait = true; }
      }
      const list = this.chosen().filter(p => p.verdict !== 'adopt' && !(named.length && p.wait));
      for (const p of Object.values(this.book.plans)) delete p.wait;
      if (!list.length) { this.say('確かめ直す案がありません。先に try で案を選んでください。'); return; }
      const cards = {}, all = this.mates(), mates = {};
      for (const p of list) {
        for (const id of parsePatch(p.swap).cards[p.id][0].value.concat(p.id)) if (all[id]) mates[id] = all[id];
        const x = this.state(p.id), before = this.book.confirms.filter(k => k.done && Object.values(k.cards).some(v => v.id === p.id)).length, up = this.T.adopt.again * before;
        cards[p.choice] = { id: p.id, swap: p.swap, mean: x.mean, sd: x.sd, band: x.band, want: -Math.sign(x.mean), attempt: before + 1, rule: { sign: Math.min(0.99, this.T.adopt.sign + up), inside: Math.min(0.95, this.T.adopt.inside + up) } };
      }
      const patches = list.map(p => p.choice), count = Math.ceil(pairs / this.gain()), from = this.book.next.confirm;
      c = { n: this.book.confirms.length + 1, at: now(), patches, cards, mates, from, seeds: count, todo: [[from, count]], done: false, commit: this.commit() };
      this.book.confirms.push(c);
      this.book.next.confirm = from + count;
      this.save();      // 回す前に、案・種・決める基準を書く
      this.say(`確かめ直し ${c.n}：${patches.length} 案・種 ${from}〜${from + count - 1}（案1つに約 ${pairs} 組）。決める基準は、回す前に帳面（book.json）へ書きました。`);
    } else this.say(`確かめ直し ${c.n} の続き：残り ${c.todo.reduce((a, t) => a + t[1], 0)} の種`);
    const all = c.patches.join('/'), tries = [...c.patches, ...c.patches.map(p => c.cards[p].swap), ...(c.patches.length > 1 ? ['%' + all] : []), '!' + all, ...(BUILT(this.build) ? ['^' + all] : [])], ids = c.patches.flatMap(cardsOf);
    while (c.todo.length && !this.late()) {
      const [from, count] = c.todo.shift(), done = new Set(await this.play('confirm', 'confirm.jsonl', { from, count, brain: `${this.main},${this.main}`, tries, ...this.aim(ids, true) }, slim));
      const rest = [];
      for (let s = from; s < from + count; s++) if (!done.has(s)) { const q = rest.at(-1); if (q && q[0] + q[1] === s) q[1]++; else rest.push([s, 1]); }
      if (rest.length === 1 && rest[0][1] === count) { c.todo.unshift(rest[0]); break; }
      c.todo.unshift(...rest);
      this.save();
      if (this.until === Infinity) break;
    }
    if (this.until === Infinity) c.todo = [];      // 時間の上限なしで返ってきた分で決める（失敗した種は数えない）
    if (c.todo.length) { this.save(); this.say(`時間の上限です。残り ${c.todo.reduce((a, t) => a + t[1], 0)} の種を回し終えるまで、答えは出しません（同じ命令で続き）。`); return; }
    c.done = true;
    this.settle(c);
    for (const v of c.result.singles) this.book.plans[c.cards[v.patch].id].verdict = v.say;
    this.save();
  }
  settle(c) {
    const rows = this.rows('confirm.jsonl').filter(r => r.seed >= c.from && r.seed < c.from + c.seeds), singles = c.patches.map(p => ({ ...verdict(rows, p, c.cards[p], c.cards[p].want, c.cards[p].rule, c.mates), id: c.cards[p].id, attempt: c.cards[p].attempt })), all = c.patches.join('/');
    c.result = { singles, together: c.patches.length > 1 ? together(rows, c.patches, Object.fromEntries(singles.map(s => [s.patch, s]))) : null, shape: shift(rows, all), redo: shift(rows, all, 'redo') };
  }

  // ---------------------------------------------------------------- まとめ（報告の中身。JSON にそのまま書ける形）
  async summary() {
    const T = this.T, B = this.book, m = this.measured(), S = m.S, box = this.box, src = this.runner.name === 'fake' ? null : sourceOf(ROOT, box.pool), names = id => this.info(id)?.name || id;
    const base = { v: 1, tool: 'balance', made: now(), box: { pattern: this.pattern, name: box.name, pool: box.pool, build: this.build, rules: this.rules, cards: box.cards.filter(c => c.box !== false && !c.token).length }, brain: this.main, runner: this.runner.name, commit: B.commit, targets: { file: T.from ? path.relative(ROOT, T.from) : null, first: T.first, turns: T.turns, fatigue: T.fatigue, band: T.card.band, group: T.group, stuck: T.stuck }, dir: this.dir, history: B.history };
    if (!S.games) return { ...base, data: { games: 0 }, top: [], health: [], cards: [], next: this.next({ S, top: [], rows: [] }), notes: ['まだ1戦も測っていません。'] };
    const H = health(m, T), sus = suspects(S, T), show = [...new Set([...sus.slice(0, 10).map(c => c.id), ...Object.keys(B.plans)])].map(id => this.card(id)).filter(Boolean), k = this.kappa();
    const rates = await this.rates(askRates(show.filter(c => !B.plans[c.id]), box, T));
    const top = show.map(look => {
      const plan = B.plans[look.id], w = plan ? this.weighed(plan, plan.all, this.rows('try.jsonl')) : null, c = this.info(look.id) || { name: look.id }, per = m.per[look.id] || {};
      const v = B.confirms.filter(x => x.done).flatMap(x => x.result.singles.map(s => ({ ...s, round: x.n }))).filter(s => s.id === look.id).at(-1) || null;
      const card = this.state(look.id), why = explain(card, box, m, T, m.others, this.main), fix = fixesFor(card, box, T, rates, [k.mean, k.sd], why);
      const fixes = plan ? w.cands.map(x => ({ patch: x.patch, label: x.label, kinds: x.kinds, text: x.text, notes: x.notes || [], pred: x.rate * k.mean, n: x.n, flips: x.flips, raw: x.raw?.v ?? null, se: x.raw?.se ?? null, mean: x.mean, sd: x.sd, after: x.after, best: x.best, inside: x.inside, alive: plan.alive.includes(x.patch), choice: plan.choice === x.patch })) : fix.list.map(x => ({ patch: x.patch, label: x.label, kinds: x.kinds, text: x.text ?? null, notes: x.notes, pred: x.pred, n: 0 }));
      const step = !plan ? (fixes.length ? 'found' : 'human') : !plan.all.length ? 'human' : plan.verdict || (!plan.done ? 'trying' : plan.choice ? 'chosen' : card.out < 0.5 || w.none.best >= 0.4 ? 'keep' : 'human');
      return {
        id: look.id, name: c.name, cost: c.cost, kind: c.kind, stats: c.kind === 'm' ? `${c.atk}/${c.hp}` : '', kw: (c.kw || []).map(x => box.kws?.[x] || x), text: c.text || '', color: c.color || '', rarity: c.rarity || '', n: look.n, tier: card.tier, out: card.out, band: card.band, delta: card.mean, lo: card.lo, hi: card.hi,
        // 測り方ごとの答え：見た記録（引きのくじ）・1枠だけの入れ替え・確かめ直しの種での入れ替え
        by: { look: { v: look.mean, lo: look.lo, hi: look.hi, n: look.n, tier: look.tier, plain: look.plain ? { v: look.plain.mean, tier: look.plain.tier } : null }, swap: w?.delta.n ? { v: w.delta.raw.v, se: w.delta.raw.se, n: w.delta.n, flips: w.delta.flips, mates: w.delta.mates.map(x => names(x.id)) } : null, again: v?.now?.n ? { v: v.now.v, se: v.now.se, n: v.now.n } : null },
        // 4つの値：採用（山に1枚入れたとき）・最初の手札・出したとき（参考）・出しやすさ
        four: { adopt: { v: card.mean * per.drawn, lo: card.lo * per.drawn, hi: card.hi * per.drawn, drawn: per.drawn }, open: look.open, late: look.late, cast: per.cast ? { n: per.cast.n, raw: per.cast.raw, after: per.cast.after.v, se: per.cast.after.se } : null, easy: { stuck: per.stuck?.v ?? null, chance: per.chance ?? 0, wait: per.wait ?? null } },
        need: plan ? null : this.need(look), why: why.slice(0, 5).map(x => ({ k: x.k, text: x.text })), fixes, enough: plan?.enough ?? null, step, human: fix.human, place: src && this.info(look.id) ? lineOf(src, c) : null, verdict: v,
      };
    });
    // 並べる順：これから手を動かす物が先（直す所が決まった札 → 外れ → 疑い）
    const rank = { adopt: 0, chosen: 1, hold: 1, trying: 2, short: 3, drop: 3, found: 3, human: 3, keep: 5 };
    top.sort((a, b) => rank[a.step] - rank[b.step] || (b.tier === 'out') - (a.tier === 'out') || Math.abs(b.delta) - Math.abs(a.delta));
    const mixed = this.chosen().map(p => p.choice), mix = mixed.length > 1 ? mixture(this.rows('try.jsonl'), mixed, Object.fromEntries(top.flatMap(t => t.fixes.filter(f => f.choice && f.n).map(f => [f.patch, [f.mean, Math.max(f.sd, 0.01)]])))) : null;
    const seen = new Set(S.cards.filter(c => c.n > 0).map(c => c.id)), unseen = box.cards.filter(c => c.box !== false && !c.token && !seen.has(c.id)), per = m.per;
    const out = {
      ...base,
      data: { games: S.games, seeds: S.seeds, draws: S.draws, se: gamesSe(S), others: m.others.map(o => ({ brain: o.brain, games: o.S.games })), tries: this.rows('try.jsonl').length, confirms: this.rows('confirm.jsonl').length, hint: this.hint ? { file: this.hint.file, n: this.hint.n, slope: S.slope, changed: S.cards.filter(c => c.plain && c.plain.tier !== c.tier).map(c => ({ id: c.id, name: names(c.id), from: c.plain.tier, to: c.tier, before: c.plain.mean, after: c.mean })) } : null, spread: S.tau, phi: S.phi, fair: S.fair.ratio, kappa: k, pace: this.pace(this.main) },
      health: H.map(h => ({ ...h, others: m.others.map(o => ({ brain: o.brain, v: health(o, T).find(x => x.k === h.k).v })) })), shape: { draws: m.shape.draws, p10: m.shape.turns.p10, p90: m.shape.turns.p90, life: m.shape.life },
      rules: B.rulePlans.map(r => ({ patch: r.patch, text: r.text, shape: shift(this.rows('try.jsonl'), r.patch) })), ruleIdeas: ruleIdeas(H, box.rules || {}),
      top, bands: S.bands,
      cards: S.cards.map(c => { const i = this.info(c.id) || {}, p = per[c.id] || {}; return { id: c.id, name: i.name || c.id, cost: i.cost, kind: i.kind, stats: i.kind === 'm' ? `${i.atk}/${i.hp}` : '', color: i.color || '', rarity: i.rarity || '', n: c.n, tier: c.tier, mean: c.mean, lo: c.lo, hi: c.hi, raw: c.d, se: c.se, out: c.out, band: c.band, open: c.open, late: c.late, drawn: p.drawn ?? null, adopt: Number.isFinite(p.drawn) ? c.mean * p.drawn : null, stuck: p.chance ? { v: p.stuck.v, n: p.chance } : null, wait: p.wait ?? null, cast: p.cast ? { n: p.cast.n, raw: p.cast.raw, before: p.cast.before, after: p.cast.after.v, se: p.cast.after.se } : null, naive: p.naive?.v ?? null }; }).sort((a, b) => b.mean - a.mean),
      stuck: Object.values(per).filter(p => p.chance >= 20 && p.stuck.lo > T.stuck).sort((a, b) => b.stuck.v - a.stuck.v).map(p => ({ id: p.id, name: names(p.id), v: p.stuck.v, lo: p.stuck.lo, hi: p.stuck.hi, n: p.chance })),
      groups: m.groups.map(({ has, key, ...g }) => g), colorDecks: m.colorDecks,
      pairs: { tried: m.pairs.tried, se: m.pairs.se ?? null, list: m.pairs.list.filter(p => p.tier !== 'no').map(p => ({ ...p, an: names(p.a), bn: names(p.b) })) },
      mix: mix && mix.games ? { games: mix.games, terms: mix.terms.filter(t => t.patches.length > 1 && t.n >= 10).map(t => ({ ...t, names: t.patches.map(p => names(cardsOf(p)[0])) })) } : null,
      confirm: B.confirms.length ? { n: B.confirms.length, open: !B.confirms.at(-1).done, left: B.confirms.at(-1).todo.reduce((a, t) => a + t[1], 0), last: B.confirms.filter(c => c.done).at(-1) || null } : null,
      unseen: unseen.map(c => ({ id: c.id, name: c.name })), notes: [...m.notes],
    };
    if (this.runner.name !== 'fake') out.notes.push('測るボットは、1つの頭が味方2席の手札を両方見て動かします。相方と完全に息が合う前提なので、連携の札は人どうしより強く出うる数字です。');
    if (B.mixed) out.notes.push('途中でルールかボットの .gd が変わっています。古い記録と混ざっているので、気になるなら --fresh で最初から測り直してください。');
    if (this.build === 'preset') out.notes.push('用意された山どうしなので、札の強さは「同じ山のほかの札とくらべて」です。山 a の札と山 b の札は、じかにはくらべられません。');
    out.next = this.next({ S, top, H, unseen });
    B.last = { at: now(), games: S.games, first: m.shape.first.v, turns: m.shape.turns.v, out: S.cards.filter(c => c.tier === 'out').length, maybe: S.cards.filter(c => c.tier === 'maybe').length };
    this.save();
    return out;
  }
  // あと何戦で、外れか内かが言えるか（幅の境目にある札は、いくら測っても決まらない）
  need(c) {
    if (!Number.isFinite(c.se ?? NaN) || (c.tier !== 'maybe' && c.tier !== 'unsure')) return null;
    const gap = Math.abs(Math.abs(c.mean) - c.band) / 1.28, G = this.measured().S.games;
    if (gap < 0.004) return { border: true };
    const more = Math.ceil(G * (Math.max((c.sd / gap) ** 2, (c.se / FINE / c.band) ** 2) - 1) / 50) * 50;
    return more <= 0 ? { more: 50 } : more > G * 30 ? { border: true } : { more };
  }
  /** 次にすること（上から順に） */
  next({ S, top, H = [], unseen = [] }) {
    const base = [`--pattern=${this.pattern}`, `--build=${this.build}`, `--brain=${this.main}`, ...Object.entries(this.rules).map(([k, v]) => `--rule.${k}=${v}`), ...(this.opt.runner && this.opt.runner !== 'auto' ? [`--runner=${this.opt.runner}`] : []), ...(this.opt.out ? [`--out=${this.opt.out}`] : [])].join(' '), cmd = (c, more = '') => `node tools/balance/cli.mjs ${c} ${base}${more ? ' ' + more : ''}`, out = [];
    const pool = this.build === 'preset' ? new Set(Object.values(this.box.presets || {}).flatMap(p => p.cards)).size || 40 : this.box.cards.filter(c => c.box !== false && !c.token).length, want = gamesFor(0.02, { S: S.games ? S : null, cards: pool }), more = Math.max(0, want - S.games);
    if (S.fair?.bad) out.push({ what: '記録か数え方を直す', why: '引いた札がくじになっていない。ここが直るまで、札の強さは読めない', cmd: '' });
    const bad = H.filter(h => h.state === 'out'), idea = ruleIdeas(H, this.box.rules || {}).length, tested = this.book.rulePlans.some(r => r.done), open = this.book.confirms.at(-1);
    if (bad.length) out.push({ what: '箱のルールを人が決める', why: `${bad.map(h => h.name).join('・')}が目標の外。札の強さは試合の長さで変わるので、札より先に決める${tested ? '。測ったルールの案は「箱の形」にある' : idea ? '。ルールの案は、次の try でいっしょに測る' : ''}`, cmd: '' });
    if (open && !open.done) out.push({ what: '確かめ直しの続き', why: `残り ${open.todo.reduce((a, t) => a + t[1], 0)} の種。全部回るまで答えは出さない`, cmd: cmd('confirm') });
    const adopt = top.filter(t => t.step === 'adopt');
    if (adopt.length) out.push({ what: `${adopt.length} 枚を箱に入れる`, why: '使っていない種でも効いた。直したら、箱を書き出し直して、もう1度 look', cmd: '', cards: adopt.map(t => t.id), do: adopt.map(t => `《${t.name}》 ${t.fixes.find(f => f.choice)?.label || ''}${t.place ? `（${t.place.file}:${t.place.line}）` : ''}`) });
    if (!open || open.done) { const c = top.filter(t => t.step === 'chosen' || t.step === 'hold'); if (c.length) out.push({ what: `選んだ案を確かめ直す（${c.map(t => t.name).slice(0, 4).join('・')}）`, why: 'まだ使っていない種で、同じ結果になるかを見る', cmd: cmd('confirm', '--pairs=400') }); }
    if (!S.games || more > S.games * 0.15) out.push({ what: `試合を足す（あと約 ${more.toLocaleString()} 戦）`, why: S.games ? `いまは札1枚のぶれが ±${(196 * gamesSe(S)).toFixed(0)} 点。±4 点まで縮めたい（必要な数は推定）` : '最初の測り。±4 点まで見るのに要る数の推定', cmd: cmd('look', `--games=${more}`) });
    const todo = top.filter(t => ['found', 'trying', 'short', 'drop'].includes(t.step));
    if (todo.length) out.push({ what: `直す案を差し替えて測る（${todo.slice(0, MAX_CARDS).map(t => t.name).join('・')}）`, why: '同じ種・同じ山で、数字だけ変えた試合とくらべる', cmd: cmd('try', '--pairs=200') });
    if (unseen.length > 3) out.push({ what: `測っていない札 ${unseen.length} 枚を測る`, why: 'いまの山には入っていない札。くじ引きの山なら、どの札も同じくらい出る', cmd: cmd('look').replace(`--build=${this.build}`, '--build=lot').replace(/--out=\S+/, '$&-lot') + ` --games=${gamesFor(0.02, { cards: this.box.cards.filter(c => c.box !== false && !c.token).length })}` });
    if (S.games && !this.measured().others.length && top.length && this.runner.name !== 'fake') { const b = this.T.brains.concat('old').find(x => x !== this.main && (x === 'old' || fs.existsSync(path.join(ROOT, `src/tag/bot_${x}.gd`)))); if (b) out.push({ what: `ほかのボット（${b}）でも測る`, why: 'ボットの癖なのか、札が外れているのかを分ける', cmd: cmd('look').replace(`--brain=${this.main}`, `--brain=${this.main},${b}`) + ` --games=${Math.max(400, Math.round(S.games / 2))}` }); }
    if (!out.length) out.push({ what: '今は直す所がない', why: '箱の形も札も、許す幅の中。人が遊んだ感想を待つ', cmd: '' });
    return out;
  }
}
const gamesSe = S => { const a = S.cards.filter(c => Number.isFinite(c.se ?? NaN)).map(c => c.se).sort((x, y) => x - y); return a.length ? a[a.length >> 1] : 0; };

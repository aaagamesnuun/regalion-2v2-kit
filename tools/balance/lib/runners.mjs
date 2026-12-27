// 試合を回す口。試合の中身は知らない：命令を起こし、出てきた行を記録として受け取るだけ。
//   node  … play.mjs（Godot を起動しない。tools/gd2js が要る）
//   godot … play.gd
//   fake  … 作り物の箱（fake.mjs）。道具の使い方と確かめのため
// --pcs を付けると、node・godot の口を gk sim に渡して、ほかの PC でも回す。
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { spawn, spawnSync } from 'node:child_process';
import { HERE } from './targets.mjs';
import { converter } from '../play.mjs';
import { fakeRecord, makeWorld } from './fake.mjs';
import { applyTo, cardsOf, parsePatch } from './patch.mjs';

export const ROOT = path.resolve(HERE, '../..');
const TEMPLATES = JSON.parse(fs.readFileSync(path.join(HERE, 'runners.json'), 'utf8'));
function findGodot() {
  const list = [process.env.GODOT, path.join(os.homedir(), '.local/bin/godot'), '/Applications/Godot.app/Contents/MacOS/Godot'];
  return list.find(f => f && fs.existsSync(f)) || 'godot';
}
const fill = (name, v) => TEMPLATES[name].map(s => s.replace(/\{(\w+)\}/g, (m, k) => (k === 'godot' ? findGodot() : k === 'node' ? process.execPath : v[k] ?? m)));

// 行の約束：GKSIM {"seed","raw":{"recs":[…]}} か、記録そのもの（{"v":1,…}）
export function readLine(line) {
  if (line.startsWith('GKSIM ')) { const r = JSON.parse(line.slice(6)); return r.ok === false ? { seed: r.seed, error: r.error || '失敗' } : { seed: r.seed, recs: r.raw?.recs || [] }; }
  if (line.startsWith('{"')) { const r = JSON.parse(line); return r.decks ? { seed: r.seed, recs: [r] } : null; }
  return null;
}
// 1つの命令を起こし、1行ずつ渡す。優先度は下げる（人の作業を邪魔しない）
function lines(cmd, onLine, limit) {
  return new Promise((ok, ng) => {
    const p = spawn(cmd[0], cmd.slice(1), { cwd: ROOT, stdio: ['ignore', 'pipe', 'pipe'], windowsHide: true });
    try { os.setPriority(p.pid, 10); } catch { /* すぐ終わった */ }
    let buf = '', err = '', late = false;
    const timer = setTimeout(() => { late = true; p.kill('SIGKILL'); }, limit * 1000);
    p.stdout.setEncoding('utf8').on('data', d => { buf += d; const a = buf.split('\n'); buf = a.pop(); for (const l of a) onLine(l); });
    p.stderr.setEncoding('utf8').on('data', d => { err = (err + d).slice(-4000); });
    p.on('error', e => { clearTimeout(timer); ng(e); });
    p.on('close', code => {
      clearTimeout(timer);
      if (buf) onLine(buf);
      const why = err.split('\n').filter(l => /^BALANCE|SCRIPT ERROR|Parse Error|Error:|エラー/.test(l)).slice(0, 3).join(' ／ ');
      if (code && !late) ng(new Error(why || `命令が ${code} で終わりました：${cmd.slice(0, 3).join(' ')}`)); else ok({ late, warn: why });
    });
  });
}

export function pickRunner(name = 'auto') {
  if (name !== 'auto') { if (name !== 'fake' && !TEMPLATES[name]) throw new Error(`知らない口「${name}」（${Object.keys(TEMPLATES).filter(k => k !== '_').join('・')}・fake）`); return name; }
  return fs.existsSync(converter()) ? 'node' : 'godot';
}

/** box＝{ pattern, build, rules }。戻り値の play(job) は、記録が届くたびに job.take(recs) を呼び、終わった種と失敗を返す */
export function makeRunner(name, box, { jobs = 1, pcs = '', dir = '' } = {}) {
  if (name === 'fake') return fakeRunner(box);
  const base = { pattern: box.pattern, build: box.build, ...box.rules }, one = params => fill(name, { from: 1, count: 1, seconds: 0, params: JSON.stringify({ ...base, ...params }) });
  const ask = async (mark, params) => { const out = []; await lines(one(params), l => { if (l.startsWith(mark + ' ')) out.push(JSON.parse(l.slice(mark.length + 1))); }, 120); return out; };
  return {
    name, parallel: jobs > 1 || !!pcs,
    async cards() { const [c] = await ask('CARDS', { mode: 'cards' }); if (!c) throw new Error('箱の一覧が取れませんでした'); return c; },
    async rates(patches) { return patches.length ? Object.fromEntries((await ask('RATE', { mode: 'rate', tries: patches })).filter(r => r.ok).map(r => [r.patch, r.after - r.before])) : {}; },
    async play(job) {
      const params = { ...base, brains: job.brain, tries: job.tries || [], mix: job.mix || [], focus: job.focus || [], deep: job.deep || 0, patch: job.patch || '' }, done = [], failed = [], t0 = performance.now();
      const take = l => { const r = readLine(l); if (!r) return; if (r.error) failed.push(r); else { done.push(r.seed); job.take(r.recs); } };
      if (pcs) { await viaGk(name, params, job, { jobs, pcs, dir }, take); return { done, failed, sec: (performance.now() - t0) / 1000 }; }
      const n = Math.min(jobs, job.count), size = Math.ceil(job.count / n), warn = [];
      await Promise.all(Array.from({ length: n }, async (_, i) => {
        const from = job.from + i * size, count = Math.min(size, job.from + job.count - from);
        if (count > 0) { const r = await lines(fill(name, { from, count, seconds: job.seconds || 0, params: JSON.stringify(params) }), take, (job.seconds || 3600) + 60); if (r.warn) warn.push(r.warn); }
      }));
      return { done, failed, warn, sec: (performance.now() - t0) / 1000 };
    },
  };
}
// gk sim で回す（ほかの PC の空きも使う）。条件は1つだけにして、種を配ってもらう
async function viaGk(name, params, job, { jobs, pcs, dir }, take) {
  const cfg = JSON.parse(fs.readFileSync(path.join(HERE, 'sim.json'), 'utf8')), at = path.join(dir, `gk-${job.from}`);
  cfg.cmd = TEMPLATES[name].filter(s => !s.includes('{seconds}')).map(s => s.replace('{from}', '{seed_from}').replace('{count}', '{seed_count}'));
  cfg.params = params;
  fs.mkdirSync(at, { recursive: true });
  fs.writeFileSync(path.join(at, 'sim.json'), JSON.stringify(cfg));
  const args = ['sim', 'run', '--project', ROOT, '--config', path.join(at, 'sim.json'), '--seeds', String(job.count), '--seed-start', String(job.from), '--out', path.join(at, 'run'), '--allow-fail', '--quiet', ...(jobs > 1 ? ['--jobs', String(jobs)] : []), ...(pcs === 'here' ? [] : ['--pcs', pcs])];
  const r = spawnSync('gk', args, { cwd: ROOT, stdio: ['ignore', 'inherit', 'inherit'] });
  if (r.error) throw r.error;
  const f = path.join(at, 'run', 'trials.jsonl');
  if (!fs.existsSync(f)) throw new Error('gk sim の記録がありません');
  for (const l of fs.readFileSync(f, 'utf8').split('\n')) if (l) take('GKSIM ' + l);
}

// 作り物の箱。札の「点」はわざと粗い（本物の Cards._rate_calc と同じく、目安でしかない）
export const gauge = c => (c.kind === 'm' ? c.atk * 1.05 + c.hp * 0.95 : 0) + (c.on?.[0] ? c.on[0][2] * 1.5 : 0) - c.cost * 2.05;
function fakeRunner(box) {
  const [kind, seed] = [box.build || 'preset', +(box.pattern.split('-')[1] || 2)], w = makeWorld({ seed, kind, n: kind === 'preset' ? 60 : 100, ...(box.world || {}) }), of = id => w.cards[w.index[id]];
  return {
    name: 'fake', world: w,
    async cards() {
      const cards = Object.values(w.index).map(i => { const { hidden, ...c } = w.cards[i]; return { ...c, taba: '', box: true, rate: 0, calc: gauge(c) }; });
      return { pattern: box.pattern, pool: 'fake', name: `作り物の箱 ${seed}`, build: kind, builds: ['preset', 'lot', 'pick'], rules: {}, colors_max: 0, rarity: true, kws: {}, trigs: {}, colors: { r: '赤', u: '青', g: '緑', p: '紫', y: '黄' }, curve: [5, 12, 3], cards,
        presets: kind === 'preset' ? { a: { name: '早い山', cards: w.decks[0].map(i => w.cards[i].id) }, b: { name: '遅い山', cards: w.decks[1].map(i => w.cards[i].id) } } : {} };
    },
    async rates(patches) { return Object.fromEntries(patches.map(p => [p, cardsOf(p).reduce((a, id) => a + gauge(applyTo(of(id), parsePatch(p).cards[id])) - gauge(of(id)), 0)])); },
    async play(job) {
      const done = [], t0 = performance.now(), box5 = [];
      for (let i = 0; i < job.count; i++) {
        if (job.seconds && i && performance.now() - t0 > job.seconds * 1000) break;
        box5.push(fakeRecord(w, job.from + i, { tries: (job.tries || []).filter(t => !t.includes('rule.')), mix: job.mix || [], focus: job.focus || [], patch: job.patch || '', brain: job.brain.split(',')[0] }));
        done.push(job.from + i);
      }
      job.take(box5);
      return { done, failed: [], sec: (performance.now() - t0) / 1000 };
    },
  };
}

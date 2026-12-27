// 盤を見る「目」：盤を行の番号の並びに変えて（scan）、小さな網で「そのチームが勝つ見込み」を出す（value。対数オッズ）。
// 遊ぶ版は src/tag/bot_eye.gd（同じ計算を GDScript で書いた物）。食い違いは eye_check.mjs が見つける。
//
// 網の形：行はどれも長さ H の並び。
//   A = b + 値打ち×ve + Σ(全体と手札の行) + 平均(自分たちの山に残る札の行) + Σ_駒 relu(Σ その駒の行)
//   勝つ見込み = c[p] + s[p]×値打ち + o[p]・relu(b2 + W2・relu(A))        p＝0 自分の手番の途中／1 自分の手番を終える直前
// 札の行は、札の属性（コスト・攻撃・言葉・効果の命令）から作る（eye_train.py）。だから、新しい札・数字を変えた札でも、初めから見当がつく。
// 覗かない：相手の手札と山は枚数だけ。伏せた駒の表と、敵の罠の中身は見ない。
import fs from "node:fs";

export const H = 64;
export const H2 = 32;
export const ROLES = ["h", "hp", "hl", "d", "tr", "um", "uf"]; // 手札／手札でいま払える／相方が先に出したあとの連携の札／山に残る／伏せた罠／味方の駒／敵の駒
const R = ROLES.length;
// 数の行：[名前, 大きさ]。0 番の行は「何もない」
const NUM = [
  ["pad", 1], ["p", 2], ["ml", 31], ["fl", 31], ["mm", 11], ["fm", 11], ["ma", 15], ["mp", 5], ["mh", 11], ["fh", 11], ["md", 21], ["fd", 21],
  ["mf", 7], ["ff", 7], ["t", 15], ["go1", 1], ["mb", 9], ["fb", 9], ["pl", 3], ["kn", 21], ["km", 21], ["kf", 21], ["hs", 10], ["hq", 4],
  ["mC", 1], ["fC", 1], ["ft", 4],
  ["mua", 16], ["mue", 16], ["muw", 7], ["muz", 3], ["muT", 1], ["fua", 16], ["fue", 16], ["fuw", 7], ["fuz", 3], ["fuT", 1], ["c", 4], ["ca", 16],
];
const T_BASE = new Set(["life", "mana", "mana_max", "board", "turns", "turn", "grave"]);
const S_BASE = new Set(["deck_id", "deck", "hand", "played", "fatigue", "done", "gift", "pmana", "turn", "concede", "concede_cd", "conceded"]);
const DYN = 13; // 箱ごとの仕組みの数（宝の数・借りたマナ・倒れた数…）は 0〜12

const clamp = (x, a, b) => (x < a ? a : x > b ? b : x);

/** 札の属性：[[言葉, 数], …]。効果の命令は、いつ・何を・だれに の組で言葉にする */
export function attrs(R0, id) {
  const c = R0.Cards.get_card(id);
  const out = new Map();
  const add = (k, v = 1) => out.set(k, (out.get(k) ?? 0) + v);
  add("one");
  add(`kind:${c.kind}`);
  add(`cost:${clamp(c.cost, 0, 10)}`); add("cost#", c.cost / 5);
  if (c.kind === "m") { add(`atk:${clamp(c.atk, 0, 10)}`); add("atk#", c.atk / 5); add(`hp:${clamp(c.hp, 0, 10)}`); add("hp#", c.hp / 5); add("size#", (c.atk + c.hp - 2 * c.cost) / 4); }
  if (c.token) add("token");
  for (const k of c.kw) add(`kw:${k}`);
  for (const k in c) {
    if (["id", "name", "ink", "text", "base", "kind", "cost", "atk", "hp", "plus", "token", "kw", "trigs", "inline_conds", "play_context"].includes(k)) continue;
    const v = c[k];
    if (v === true) add(`is:${k}`);
    else if (typeof v === "string" && v) add(`${k}:${v}`);
    else if (typeof v === "number" && v) { add(`has:${k}`); add(`${k}#`, v / 5); }
    else if (Array.isArray(v) && v.length) {
      add(`t:${k}`);
      for (const op of R0.Cards.flat_ops(v)) {
        const name = op[0]; const strs = op.slice(1).filter((x) => typeof x === "string"); const nums = op.slice(1).filter((x) => typeof x === "number");
        const ref = strs.map((x) => (x && x !== "_down" ? R0.Cards.get_card(x) : null)).find((x) => x && x.id);
        const who = strs.find((x) => !(ref && x === ref.id)) ?? (ref ? "ref" : "");
        add(`o:${name}`); add(`to:${k}|${name}`); add(`ow:${name}|${who}`); add(`tow:${k}|${name}|${who}`);
        for (const x of strs.slice(1)) if (!(ref && x === ref.id)) add(`ox:${name}|${x}`);
        nums.forEach((x, i) => { add(`${name}|${who}#${i}`, x / 3); add(`${k}|${name}#${i}`, x / 3); });
        if (ref) { const n = nums[0] ?? 1; add(`${name}|ref#atk`, (ref.atk * n) / 5); add(`${name}|ref#hp`, (ref.hp * n) / 5); for (const w of ref.kw) add(`refkw:${w}`, n / 2); }
      }
    }
  }
  return [...out].map(([k, v]) => [k, +v.toFixed(4)]);
}

/** 目の設計（行の並び）。「箱@番号」は札の数字を振った「もしもの箱」（selfplay.mjs の twist）で、札の行を別に持つ。patterns の箱の札と、実際の対戦に出てきた言葉から作る。old があれば、その行は番号ごと残して足す */
export function makeSpec(R0, patterns, usePattern, match, old = null) {
  const s = old ?? { H, H2, roles: ROLES, num: {}, n: 0, kws: {}, flags: {}, dyn: {}, cards: [], attrs: [], pools: [] };
  if (!old) for (const [k, n] of NUM) { s.num[k] = s.n; s.n += n; }
  const row = (map, k, n) => { if (!(k in map)) { map[k] = s.n; s.n += n; } };
  const have = new Map(s.cards.map((c, i) => [c, i]));
  for (const pat of patterns) {
    const real = pat.split("@")[0]; const pool = R0.Patterns.get_def(real).pool + pat.slice(real.length);
    usePattern(R0, pat, "preset");
    for (const id of [...R0.Cards.all_ids().filter((x) => !x.includes("+")), "coin", "_down"]) {
      const key = id === "coin" || id === "_down" ? `*/${id}` : `${pool}/${id}`;
      const a = attrs(R0, id);
      if (have.has(key)) s.attrs[have.get(key)] = a;
      else { have.set(key, s.cards.length); s.cards.push(key); s.attrs.push(a); }
      for (const k of R0.Cards.get_card(id).kw) { row(s.kws, `m:${k}`, 1); row(s.kws, `f:${k}`, 1); }
    }
    if (!s.pools.includes(pool)) s.pools.push(pool);
    for (const build of real === pat ? ["preset", "any"] : []) {
      const u = usePattern(R0, pat, build);
      for (let i = 0; i < 25; i++) {
        const p = match(R0, u, 555 + i); const g = R0.Game.$new(); g.log_on = false; g.setup(p.seed, p.decks, u.over);
        const look = () => {
          for (const t of g.s.teams) {
            for (const k in t) if (!T_BASE.has(k) && typeof t[k] === "number") { row(s.dyn, `mT:${k}`, DYN); row(s.dyn, `fT:${k}`, DYN); }
            for (const k in t.turn ?? {}) if (!k.startsWith("hit_") && typeof t.turn[k] === "number") row(s.dyn, `mU:${k}`, DYN);
            for (const x of t.board) { for (const k of x.kw) { row(s.kws, `m:${k}`, 1); row(s.kws, `f:${k}`, 1); } for (const k in x.flags) if (k !== "real") { row(s.flags, `m:${k}`, 1); row(s.flags, `f:${k}`, 1); } }
          }
          for (const st of g.s.seats) for (const k in st) if (!S_BASE.has(k) && ["number", "string", "boolean"].includes(typeof st[k])) { row(s.dyn, `mS:${k}`, DYN); row(s.dyn, `fS:${k}`, DYN); }
        };
        for (let n = 0; !g.s.over && n < 200; n++) {
          const t = g.s.turn_team;
          for (let k = 0; k < 60; k++) { const a = R0.Bot.best(g, [t * 2, t * 2 + 1]); if (R0.rt.$dempty(a) || !R0.Bot.apply(g, a)) break; R0.Bot.settle(g); look(); }
          if (!g.s.over) g.end_turn();
          look();
        }
      }
    }
  }
  s.rows = s.n + s.cards.length * R; // 札の行は、いちばん後ろに roles の数ずつ
  return s;
}

/** 重みの入れ物：先頭に JSON の長さ（4 バイト）と {rows, order}、続けて数（f32） */
export function readWeights(file) {
  const b = fs.readFileSync(file); const n = b.readUInt32LE(0); const head = JSON.parse(b.toString("utf8", 4, 4 + n));
  const at = 4 + n + ((4 - ((4 + n) % 4)) % 4); const all = new Float32Array(b.buffer.slice(b.byteOffset + at, b.byteOffset + b.length));
  const w = {}; let i = 0;
  for (const [k, len] of head.order) { w[k] = all.subarray(i, i + len); i += len; }
  if (i !== all.length) throw new Error(`${file} の長さが合わない`);
  return { ...w, note: head.note ?? {} };
}

/** eye.bin に入っている箱 */
export function packPools(file) { const b = fs.readFileSync(file); return Object.keys(JSON.parse(b.toString("utf8", 4, 4 + b.readUInt32LE(0))).pools); }

/** 遊ぶ版の1つのファイル（eye_pack.mjs が詰めた eye.bin）から、その箱の目を取り出す：{spec, w}。無い箱は null */
export function readPack(file, pool) {
  const b = fs.readFileSync(file); const n = b.readUInt32LE(0); const q = JSON.parse(b.toString("utf8", 4, 4 + n)); const p = q.pools[pool]; if (!p) return null;
  const get = (s) => { const out = new Float32Array(s.n); for (let i = 0; i < s.n; i++) out[i] = b.readInt16LE(4 + n + s.at + i * 2) * s.k; return out; };
  const free = get(p.free); const rows = get(p.rows); const T = new Float32Array(free.length + rows.length); T.set(free); T.set(rows, free.length);
  const w = { T }; for (const k in p.net) w[k] = get(p.net[k]);
  return { spec: { num: p.num, n: p.n, kws: p.kws, flags: p.flags, dyn: p.dyn, cards: p.ids.map((c) => `${c === "coin" || c === "_down" ? "*" : pool}/${c}`), rows: p.n + p.ids.length * R }, w };
}

export class Eye {
  constructor(R0, spec, w = null) {
    this.R0 = R0; this.spec = spec; this.Ext = R0.lib["src/tag/ext.gd"];
    const N = spec.num; this.N = N; this.F = spec.n;
    this.kw = [new Map(), new Map()]; this.fl = [new Map(), new Map()];
    for (const [map, src] of [[this.kw, spec.kws], [this.fl, spec.flags]]) for (const k in src) map[k[0] === "m" ? 0 : 1].set(k.slice(2), src[k]);
    this.dyn = { mT: new Map(), fT: new Map(), mU: new Map(), mS: new Map(), fS: new Map() };
    for (const k in spec.dyn) this.dyn[k.slice(0, 2)].set(k.slice(3), spec.dyn[k]);
    this.at = new Map(spec.cards.map((c, i) => [c, i])); this.info = new Map(); this.pool = "";
    this.a = new Uint16Array(160); this.d = new Uint16Array(80); this.u = new Uint16Array(400); this.ue = new Uint16Array(40);
    this.na = 0; this.nd = 0; this.nu = 0; this.xe = 0;
    this.A = new Float64Array(H); this.Z = new Float64Array(H); this.h = new Float64Array(H2);
    this.decks = new Map(); // 山の中身 → 平均の行（同じ手番の間は、ほとんど同じ山）
    if (w) this.load(w);
  }
  load(w) { this.w = w; if (w.T.length !== this.spec.rows * H) throw new Error(`目の行の数が合わない（${w.T.length / H} と ${this.spec.rows}）`); this.decks.clear(); }
  /** 箱を替えたら呼ぶ（札の番号の控えを捨てる） */
  use(pool) { if (pool !== this.pool) { this.pool = pool; this.info.clear(); this.decks.clear(); } }
  card(cid) {
    let x = this.info.get(cid);
    if (x === undefined) {
      const base = this.R0.Cards.base_of(cid); const c = this.R0.Cards.get_card(cid);
      const i = this.at.get(base === "coin" || base === "_down" ? `*/${base}` : `${this.pool}/${base}`);
      x = { row: i === undefined ? -1 : this.F + i * R, cost: c.cost | 0, plus: clamp(cid.length - base.length, 0, 3), link: (c.link?.length ?? 0) > 0, slide: c.kw.includes("nadare") };
      this.info.set(cid, x);
    }
    return x;
  }
  /** 盤 → 行の番号。end＝自分の手番を終える直前。deck＝山の行も入れる */
  scan(g, t, end, deck) {
    const N = this.N; const s = g.s; const me = s.teams[t]; const fo = s.teams[1 - t]; const a = this.a; const u = this.u; const ue = this.ue; const Ext = this.Ext;
    let n = 0; let r = 0; let nu = 0;
    a[n++] = N.p + (end ? 1 : 0);
    a[n++] = N.ml + clamp(me.life, 0, 30); a[n++] = N.fl + clamp(fo.life, 0, 30);
    a[n++] = N.mm + clamp(me.mana_max, 0, 10); a[n++] = N.fm + clamp(fo.mana_max, 0, 10);
    a[n++] = N.t + clamp(me.turns, 0, 14);
    if (t === s.first) a[n++] = N.go1;
    a[n++] = N.mb + clamp(me.board.length, 0, 8); a[n++] = N.fb + clamp(fo.board.length, 0, 8);
    // 駒
    let now = 0; const next = [0, 0]; const gate = [0, 0]; const taunt = Ext._kw_taunt;
    for (let side = 0; side < 2; side++) {
      const kwm = this.kw[side]; const flm = this.fl[side]; const role = side === 0 ? 5 : 6;
      const Ba = side === 0 ? N.mua : N.fua; const Be = side === 0 ? N.mue : N.fue; const Bw = side === 0 ? N.muw : N.fuw; const Bz = side === 0 ? N.muz : N.fuz; const BT = side === 0 ? N.muT : N.fuT;
      for (const x of (side === 0 ? me : fo).board) {
        const c = this.card(x.cid); if (c.row >= 0) u[r++] = c.row + role;
        if (side === 0 && x.flags.real !== undefined) { const q = this.card(x.flags.real); if (q.row >= 0) u[r++] = q.row + 4; }
        const atk = clamp(x.atk, 0, 15);
        u[r++] = Ba + atk; u[r++] = Be + clamp(x.hp, 0, 15);
        const hurt = clamp(x.max_hp - x.hp, 0, 6); if (hurt > 0) u[r++] = Bw + hurt;
        if (x.sleep > 0) u[r++] = Bz + clamp(x.sleep, 0, 2); else next[side] += atk;
        if (x.tough === true) u[r++] = BT;
        let wall = false;
        for (const k of x.kw) { const q = kwm.get(k); if (q !== undefined) u[r++] = q; if (taunt.includes(k)) wall = true; }
        if (wall) gate[side] += x.hp;
        for (const k in x.flags) { const q = flm.get(k); if (q !== undefined) u[r++] = q; }
        if (!end && side === 0 && !x.sick && x.atk > 0) {
          const left = Ext.max_attacks(g, x, 1) + x.extra - x.attacks;
          if (left > 0 && (Ext._can_attack.length === 0 || Ext.can_attack(g, x))) { u[r++] = N.c + clamp(left, 1, 3); u[r++] = N.ca + atk; now += atk * left; }
        }
        ue[nu++] = r;
      }
    }
    // 倒し切るまでの残りのめやす
    if (!end) a[n++] = N.kn + clamp(fo.life - Math.max(0, now - gate[1]), 0, 20);
    a[n++] = N.km + clamp(fo.life - Math.max(0, next[0] - gate[1]), 0, 20);
    a[n++] = N.kf + clamp(me.life - Math.max(0, next[1] - gate[0]), 0, 20);
    // 手札・山・マナ
    const s0 = t * 2; const mana = end ? me.mana_max + 1 : me.mana; let own = 0; let played = 0; const cut = end ? 0 : me.turn?.played ?? 0;
    for (let i = s0; i < s0 + 2; i++) {
      const st = s.seats[i]; const mine = (st.gift ?? 0) + (st.pmana ?? 0); own += mine; const hand = st.hand; const can = mana + (end ? 0 : mine); const linked = !end && s.seats[i ^ 1].played === true;
      if (st.played === true) played++;
      a[n++] = N.mh + clamp(hand.length, 0, 10); a[n++] = N.md + clamp(st.deck.length, 0, 20);
      if (st.fatigue > 0) a[n++] = N.mf + clamp(st.fatigue, 1, 6);
      for (const cid of hand) {
        const c = this.card(cid); const lack = Math.max(0, c.cost - (c.slide || st.turn?.tilt ? cut : 0)) - can;
        if (c.row >= 0) { a[n++] = c.row; if (!end && lack <= 0) { a[n++] = c.row + 1; if (linked && c.link) a[n++] = c.row + 2; } }
        a[n++] = N.hs + clamp(lack, 0, 9); if (c.plus > 0) a[n++] = N.hq + c.plus;
      }
    }
    if (!end) { a[n++] = N.ma + clamp(me.mana, 0, 14); a[n++] = N.mp + clamp(own, 0, 4); a[n++] = N.pl + played; }
    for (let i = 2 - s0; i < 4 - s0; i++) { const st = s.seats[i]; a[n++] = N.fh + clamp(st.hand.length, 0, 10); a[n++] = N.fd + clamp(st.deck.length, 0, 20); if (st.fatigue > 0) a[n++] = N.ff + clamp(st.fatigue, 1, 6); }
    // 箱ごとの仕組み
    const dy = this.dyn;
    if (dy.mT.size > 0) {
      for (const k in me) { const q = dy.mT.get(k); if (q !== undefined) a[n++] = q + clamp(me[k] | 0, 0, DYN - 1); }
      for (const k in fo) { const q = dy.fT.get(k); if (q !== undefined) a[n++] = q + clamp(fo[k] | 0, 0, DYN - 1); }
    }
    if (!end && me.turn !== undefined) for (const k in me.turn) { const q = dy.mU.get(k); if (q !== undefined) a[n++] = q + clamp(me.turn[k] | 0, 0, DYN - 1); }
    if (dy.mS.size > 0) for (let i = 0; i < 4; i++) { const st = s.seats[i]; const m = i >> 1 === t ? dy.mS : dy.fS; for (const k in st) { const q = m.get(k); if (q !== undefined) a[n++] = q + (typeof st[k] === "number" ? clamp(st[k] | 0, 0, DYN - 1) : 1); } }
    if (s.crown !== undefined && s.crown >= 0) a[n++] = s.crown >> 1 === t ? N.mC : N.fC;
    if (s.traps !== undefined) { for (const tr of s.traps[t]) { const c = this.card(tr.cid); if (c.row >= 0) a[n++] = c.row + 4; } if (s.traps[1 - t].length > 0) a[n++] = N.ft + clamp(s.traps[1 - t].length, 1, 3); }
    this.na = n; this.nu = nu; this.nd = 0;
    if (deck) { const d = this.d; let k = 0; for (let i = s0; i < s0 + 2; i++) for (const cid of s.seats[i].deck) { const c = this.card(cid); if (c.row >= 0 && k < 80) d[k++] = c.row + 3; } this.nd = k; }
    this.xe = clamp(this.R0.Bot.evaluate(g, t), -80, 80) * 0.05;
  }
  /** 自分たちの山に残る札の、行の平均（無ければ null）。順は関係ない */
  deck(g, t) {
    let key = 0; let k = 0; const d0 = g.s.seats[t * 2].deck; const d1 = g.s.seats[t * 2 + 1].deck;
    for (let z = 0; z < 2; z++) for (const cid of z ? d1 : d0) { const c = this.card(cid); if (c.row >= 0) { key += c.row * c.row * c.row + 17 * c.row; k++; } }
    if (k === 0) return null;
    key = key * 64 + k; let D = this.decks.get(key);
    if (D === undefined) {
      D = new Float64Array(H); const T = this.w.T;
      for (let z = 0; z < 2; z++) for (const cid of z ? d1 : d0) { const c = this.card(cid); if (c.row >= 0) { const o = (c.row + 3) * H; for (let i = 0; i < H; i++) D[i] += T[o + i]; } }
      for (let i = 0; i < H; i++) D[i] /= k;
      if (this.decks.size > 4000) this.decks.clear();
      this.decks.set(key, D);
    }
    return D;
  }
  /** 勝つ見込み（対数オッズ）。決着した盤には使わない */
  value(g, t, end) { this.scan(g, t, end, false); return this.run(end ? 1 : 0, this.deck(g, t)); }
  /** 先読みの中の1手：いちばん見込みの高い手。終えるほうが良ければ {} */
  move(g, t) {
    const Bot = this.R0.Bot; let top = this.value(g, t, true); let best = null;
    for (let seat = t * 2; seat < t * 2 + 2; seat++) for (const a of Bot.actions(g, seat)) {
      const c = g.clone();
      if (!Bot.apply(c, a)) continue;
      if (c.s.pend !== undefined) Bot.settle(c, false);
      const v = c.s.over ? (c.s.winner === t ? 30 : c.s.winner < 0 ? 0 : -30) : this.value(c, t, false);
      if (v > top) { top = v; best = a; }
    }
    return best ?? {};
  }
  run(p, deck) {
    const { T, b, ve, W2, b2, o, s, c } = this.w; const A = this.A; const x = this.xe; const a = this.a; const u = this.u; const Z = this.Z; const h = this.h;
    for (let i = 0; i < H; i++) A[i] = b[i] + x * ve[i];
    for (let k = 0; k < this.na; k++) { const q = a[k] * H; for (let i = 0; i < H; i++) A[i] += T[q + i]; }
    if (deck !== null) for (let i = 0; i < H; i++) A[i] += deck[i];
    for (let k = 0, r = 0; k < this.nu; k++) {
      let q = u[r++] * H; const e = this.ue[k];
      for (let i = 0; i < H; i++) Z[i] = T[q + i];
      for (; r < e; r++) { q = u[r] * H; for (let i = 0; i < H; i++) Z[i] += T[q + i]; }
      for (let i = 0; i < H; i++) if (Z[i] > 0) A[i] += Z[i];
    }
    for (let j = 0; j < H2; j++) h[j] = b2[j];
    for (let i = 0; i < H; i++) { const v = A[i]; if (v > 0) { const q = i * H2; for (let j = 0; j < H2; j++) h[j] += v * W2[q + j]; } }
    let y = c[p] + s[p] * x; const q = p * H2;
    for (let j = 0; j < H2; j++) if (h[j] > 0) y += h[j] * o[q + j];
    return y;
  }
}

/** 盤の写し：自分たちの山の順とさいころは、本番とは別の物にする（次に引く札を先に知って選ばないように） */
export function hide(g, t, rnd) {
  const r = g.clone(); r.s.rng = Math.floor(rnd() * 0x7ffffffe) + 1;
  for (let i = t * 2; i < t * 2 + 2; i++) { const d = r.s.seats[i].deck; for (let k = d.length - (r.s.seats[i].open === undefined ? 1 : 2); k > 0; k--) { const j = Math.floor(rnd() * (k + 1)); const x = d[k]; d[k] = d[j]; d[j] = x; } }
  return r;
}

/** 山札の上が、新しくめくられたか */
const flipped = (g, c, t) => { for (let i = t * 2; i < t * 2 + 2; i++) if (c.s.seats[i].open !== undefined && g.s.seats[i].open === undefined) return true; return false; };

/** 早指し：打てる手を1つずつ進めた盤を目で見て、いちばん良い手（終わるほうが良ければ null）。heat＞0 なら、見込みの近い手からくじで選ぶ */
export class Quick {
  constructor(R0, eye, rnd, heat = 0) { this.R0 = R0; this.eye = eye; this.rnd = rnd; this.heat = heat; this.v = []; this.acts = []; this.back = 0; }
  best(g, seats) {
    const { R0, eye } = this; const t = seats[0] >> 1; const Bot = R0.Bot;
    const r = hide(g, t, this.rnd);
    const v = this.v; const acts = this.acts; v.length = 0; acts.length = 0;
    v.push(eye.value(r, t, true)); acts.push(null);
    for (const seat of seats) for (const a of Bot.actions(r, seat)) {
      const c = r.clone();
      if (!Bot.apply(c, a)) continue;
      if (c.s.pend !== undefined) Bot.settle(c, false);
      let x = c.s.over ? (c.s.winner === t ? 30 : c.s.winner < 0 ? 0 : -30) : eye.value(c, t, false);
      if (flipped(r, c, t)) { // めくる札：出た数しだいなので、山の順を替えて3回ぶんの平均で見る
        let n = 1;
        for (let k = 0; k < 3; k++) { const q = hide(g, t, this.rnd); if (!Bot.apply(q, a)) continue; if (q.s.pend !== undefined) Bot.settle(q, false); x += q.s.over ? (q.s.winner === t ? 6 : -6) : eye.value(q, t, false); n++; }
        x /= n;
      }
      v.push(x); acts.push(a);
    }
    let top = 0; for (let i = 1; i < v.length; i++) if (v[i] > v[top]) top = i;
    if (!(this.heat > 0)) { this.back = 1 / (1 + Math.exp(-v[top])); return acts[top]; }
    let sum = 0; let back = 0; const w = v.map((x) => { const e = Math.exp((x - v[top]) / this.heat); sum += e; back += e / (1 + Math.exp(-x)); return e; });
    this.back = back / sum;
    let z = this.rnd() * sum; for (let i = 0; i < w.length; i++) { z -= w[i]; if (z <= 0) return acts[i]; }
    return acts[top];
  }
}

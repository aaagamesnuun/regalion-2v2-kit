// 箱を測るための試合：渡した山どおりに早指しで打ち、勝敗と「面白さの目安」の数を1試合1行で返す（selfplay.mjs の pools・games が使う）。
// 数の意味は GAME の並びのとおり。見込み＝目が見た、その時点で勝つ確率。
export const GAME = [
  "win",      // 0 組が勝ったら 1、負け 0、引き分け 0.5
  "first",    // 0 組が先攻なら 1
  "turns",    // 試合の手番の数（両方の合計）
  "fatigue",  // 山が切れたら 1
  "open",     // 手番の頭のうち、どちらの見込みも 2 割より上だった割合（勝負が分からない時間）
  "decided",  // 勝ったほうの見込みが 9 割を下回らなくなった時の、試合の中での位置（0〜1。大きいほど最後まで分からない）
  "low",      // 勝ったほうの、いちばん低かった見込み（低いほど大逆転）
  "swing",    // 1手番でいちばん大きく動いた見込み
  "leads",    // 優勢が入れかわった回数（4割・6割をまたいだ数）
  "decide",   // 手番のうち、「選び方で勝率が 5 点より大きく変わるのに、いちばん良い手と次の手の差が 1 点以下」の迷う所があった割合
  "plain",    // 手番のうち、選べる手が無い・どれでも同じ（2 点以下）だった割合
  "weave",    // 手番のうち、二人の手が 2 回以上入れかわった（A→B→A）割合
  "acts",     // 1手番の手の数
  "close",    // 決着の時の、勝った王の残りのライフ
];
const P = (x) => 1 / (1 + Math.exp(-x));

/** 手の名札：同じ手番のうちに、あとから打ったかを見る */
const tag = (a) => (a.k === "play" ? `p${a.seat}${a.cid}${a.target}` : a.k === "atk" ? `a${a.uid}>${a.target}` : `${a.k}${a.uid}`);

/** 1試合。quick＝[組0, 組1]。row に GAME の順で書き、seen（4席×20枚）に 1 引いた・2 使った を書く */
export function watch(R, g, quick, decks, row, seen, raw = null) { // raw＝手番の始めの読み（その手番の側から見た、勝率にする前の値）
  const line = []; const count = { turns: 0, decide: 0, plain: 0, weave: 0, acts: 0 }; const cast = [new Map(), new Map(), new Map(), new Map()];
  for (let n = 0; !g.s.over && n < 200; n++) {
    const t = g.s.turn_team; const q = quick[t]; const seats = [t * 2, t * 2 + 1];
    const v0 = q.eye.value(g, t, false); if (raw && n < raw.length) raw[n] = v0; const p = P(v0); line.push(t === 0 ? p : 1 - p);
    let rivals = []; const done = new Set(); let last = -1; let turns = 0; let choice = false;
    for (let i = 0; i < 60 && !g.s.over; i++) {
      const a = q.best(g, seats); const v = q.v;
      if (v.length > 1) {
        let hi = -99; for (const x of v) if (x > hi) hi = x;
        const top = P(hi); let sum = 0; for (const x of v) sum += P(x);
        const stake = top - sum / v.length;
        if (stake > 0.02) choice = true;
        if (stake > 0.05) for (let k = 1; k < v.length; k++) if (q.acts[k] !== a && top - P(v[k]) <= 0.01) rivals.push(q.acts[k]);
      }
      if (a === null) break;
      if (a.k === "play") { const c = R.Cards.base_of(g.s.seats[a.seat].hand[a.hi]); cast[a.seat].set(c, (cast[a.seat].get(c) ?? 0) + 1); }
      const seat = a.seat; done.add(tag(a));
      if (!R.Bot.apply(g, a)) break;
      R.Bot.settle(g); count.acts++; if (last >= 0 && seat !== last) turns++; last = seat;
    }
    // 迷った相手のうち、けっきょく打たなかった手が残っていれば「迷う所」（順番だけの違いは数えない）
    count.turns++; if (rivals.some((a) => !done.has(tag(a)))) count.decide++; if (!choice) count.plain++; if (turns >= 2) count.weave++;
    if (!g.s.over) g.end_turn();
  }
  const s = g.s; const w = s.over ? s.winner : -1; const n = Math.max(1, line.length); const me = w === 1 ? line.map((x) => 1 - x) : line;
  let from = 0; for (let i = 0; i < n; i++) if (me[i] < 0.9) from = i + 1;
  let swing = 0; let leads = 0; let side = 0;
  for (let i = 0; i < n; i++) { if (i) swing = Math.max(swing, Math.abs(line[i] - line[i - 1])); const z = line[i] > 0.6 ? 1 : line[i] < 0.4 ? -1 : 0; if (z !== 0) { if (side !== 0 && z !== side) leads++; side = z; } }
  const c = Math.max(1, count.turns);
  row.set([w < 0 ? 0.5 : w === 0 ? 1 : 0, s.first === 0 ? 1 : 0, s.turn_no, s.seats.some((x) => x.fatigue > 0) ? 1 : 0, line.filter((x) => x > 0.2 && x < 0.8).length / n, from / n, w < 0 ? 0.5 : Math.min(...me), swing, leads,
    count.decide / c, count.plain / c, count.weave / c, count.acts / c, w >= 0 ? s.teams[w].life : 0]);
  if (seen) for (let i = 0; i < 4; i++) {
    const rest = new Map(); for (const x of s.seats[i].deck) rest.set(x, (rest.get(x) ?? 0) + 1);
    decks[i].forEach((id, k) => { const r = rest.get(id) ?? 0; if (r > 0) { rest.set(id, r - 1); return; } const b = R.Cards.base_of(id); const u = cast[i].get(b) ?? 0; if (u > 0) { cast[i].set(b, u - 1); seen[i * 20 + k] = 2; } else seen[i * 20 + k] = 1; });
  }
}

/** 二番勝負の開封：4人ぶんの配られた札（組む前。交換はしない） */
export function open_packs(R, seed, over) {
  const b = R.Swap.$new(); b.log_on = false; b.setup(seed, "swap", { colors: R.Build.colors_of("swap", over) });
  return b.s.seats.map((x) => x.packs.flatMap((p) => p.cards));
}

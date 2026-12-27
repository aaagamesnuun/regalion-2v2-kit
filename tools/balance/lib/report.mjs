// 報告：flow.mjs の summary()（JSON）を、スマホでも読める1枚の HTML にする。外の部品は読みこまない（どこへ置いても開ける）。
// 色は「強すぎる＝赤・弱すぎる＝青」だけに使い、それ以外は灰色。数は図のほかに表でも読める。
const esc = s => String(s ?? '').replace(/[&<>"']/g, c => `&#${c.charCodeAt(0)};`);
const pt = (x, d = 1) => (Number.isFinite(x) ? `${100 * x >= 0.05 ? '+' : 100 * x <= -0.05 ? '−' : '±'}${Math.abs(100 * x).toFixed(d)}` : '—');
const pc = (x, d = 1) => (Number.isFinite(x) ? `${(100 * x).toFixed(d)}%` : '—');
const num = n => Number(n || 0).toLocaleString('ja-JP');
const range = (lo, hi) => `${pt(lo)} 〜 ${pt(hi)}`;
const wide = se => (196 * se).toFixed(1);
const BUILD = { preset: '用意された山', swap: '二番勝負の山', sealed: 'シールドの山', lot: 'くじ引きの山', taba: '束でそろえた山', draft: 'ドラフトの山', round: 'ひとりずつのドラフトの山', pick: '選んで組んだ山' };
const TIER = { out: '外れ', maybe: '疑い', unsure: 'まだ分からない', in: '許す幅の中', unseen: '測れていない' };
export const STEP = { adopt: '入れてよい', chosen: '案は決まり・確かめ直し待ち', hold: 'もう少し測る', trying: '測っている途中', short: '効いたが足りない', drop: '別の案をさがす', found: '案はまだ測っていない', human: '人が決める', keep: 'いまは変えない' };
export const lean = (v, tier) => (tier === 'out' || tier === 'maybe' ? (v > 0 ? '強すぎる' : '弱すぎる') : v > 0 ? '強め' : '弱め');
const HEALTH = { in: ['○', '目標の中'], unsure: ['○', '目標の中（幅はまだ広い）'], edge: ['△', '目標の境目'], out: ['×', '目標の外'] };
const OPEN = 5;      // 直す候補を、たたまずに出す枚数

const LIGHT = '--page:#f9f9f9;--card:#fff;--ink:#191919;--sub:#666;--mute:#767676;--grid:#e7e7e7;--base:#c2c2c2;--band:#ececec;--strong:#ec4647;--weak:#257de0;--calm:#8f8f8f';
const DARK = '--page:#0b0b0b;--card:#191919;--ink:#efefef;--sub:#a6a6a6;--mute:#8c8c8c;--grid:#303030;--base:#474747;--band:#2a2a2a;--strong:#eb6263;--weak:#338ced;--calm:#8a8a8a';
const CSS = `
:root{color-scheme:light;${LIGHT}}
@media (prefers-color-scheme:dark){:root:not([data-theme=light]){color-scheme:dark;${DARK}}}
:root[data-theme=dark]{color-scheme:dark;${DARK}}
*{box-sizing:border-box}
body{margin:0;background:var(--page);color:var(--ink);font:15px/1.7 system-ui,-apple-system,"Hiragino Sans","Noto Sans JP",sans-serif;-webkit-text-size-adjust:100%;overflow-wrap:anywhere}
main{max-width:760px;margin:0 auto;padding:20px 16px 64px}
h1{font-size:21px;line-height:1.5;margin:4px 0 8px;font-weight:700;text-wrap:pretty}
h2{font-size:17px;margin:40px 0 6px;font-weight:700}
h3{font-size:16px;margin:0;font-weight:700;line-height:1.5}
p{margin:4px 0}a{color:inherit}.sub{color:var(--sub);font-size:13px}.lead{color:var(--sub);font-size:13px;margin:0 0 12px}
ol.plain,ul.plain{padding:0;margin:0;list-style:none}
.card,ul.card.plain{background:var(--card);border-radius:10px;padding:14px 16px;margin:0 0 12px;box-shadow:0 0 0 1px var(--grid)}
.head{display:flex;gap:2px 8px;align-items:baseline;flex-wrap:wrap}.head .no{color:var(--mute);font-weight:700}
.tags{display:flex;gap:6px;flex-wrap:wrap;margin:6px 0 8px}
.tag{font-size:12px;line-height:1.5;padding:1px 8px;border-radius:999px;box-shadow:inset 0 0 0 1px var(--base);color:var(--sub);white-space:nowrap}
.tag b{display:inline-block;width:8px;height:8px;border-radius:50%;background:var(--c);margin-right:5px}
.tag.go{background:var(--ink);color:var(--card);box-shadow:none}
dl{margin:10px 0 0;display:grid;grid-template-columns:5.2em minmax(0,1fr);gap:8px 10px;font-size:14px}
dt{color:var(--sub);font-size:13px;padding-top:1px}dd{margin:0}dd ul{margin:0;padding-left:1.1em}.card ul:not(.plain){list-style:disc}dd li+li{margin-top:2px}
code{font:12.5px/1.6 ui-monospace,Menlo,monospace}
.plot{position:relative;height:28px}
.plot i{position:absolute;display:block}
.plot .band{top:0;bottom:0;background:var(--band)}.plot .zero{top:0;bottom:0;width:1px;background:var(--base)}
.plot .bar{top:13px;height:2px;border-radius:1px;background:var(--c)}
.plot .dot{top:8px;width:12px;height:12px;margin-left:-6px;border-radius:50%;background:var(--c);box-shadow:0 0 0 2px var(--card)}
.s{--c:var(--strong)}.w{--c:var(--weak)}.n{--c:var(--calm)}
.row{display:grid;grid-template-columns:var(--l,5.2rem) minmax(0,1fr) 2.9rem;gap:10px;align-items:center;min-height:28px;font-size:13px;border-radius:4px;outline-offset:1px}
.row>.v{text-align:right;font-variant-numeric:tabular-nums}.row>.k{white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.row.two{align-items:start;padding:4px 0}.row.two>.k,.row.two>.v{line-height:28px}.row.two .sub{line-height:1.4}
.row[data-tip]:hover,.row[data-tip]:focus-visible{background:color-mix(in srgb,var(--ink) 5%,transparent)}
.axis{color:var(--mute);font-size:11px;min-height:18px}.axis .plot{height:18px}.axis .plot span{position:absolute;transform:translateX(-50%);white-space:nowrap;font-variant-numeric:tabular-nums}
.legend{display:flex;flex-wrap:wrap;gap:2px 16px;font-size:12px;color:var(--sub);margin:0 0 10px}
.legend b{display:inline-block;width:10px;height:10px;border-radius:50%;background:var(--c);margin-right:6px;vertical-align:-1px}.legend b.sq{border-radius:2px;background:var(--band);box-shadow:0 0 0 1px var(--base)}.legend b.ln{height:2px;width:16px;border-radius:1px;vertical-align:4px;background:var(--calm)}
.tools{display:flex;flex-wrap:wrap;gap:8px;margin:0 0 10px}.tools select,.tools input,button{font:inherit;font-size:14px;color:var(--ink);background:var(--card);border:1px solid var(--base);border-radius:8px;padding:6px 10px;min-height:36px}.tools input{flex:1;min-width:8em}
button{cursor:pointer}button:hover{border-color:var(--sub)}
pre{margin:6px 0 0;padding:10px 12px;background:var(--page);border-radius:8px;overflow-x:auto;font:12.5px/1.6 ui-monospace,Menlo,monospace;white-space:pre-wrap}
.cmd{display:flex;gap:8px;align-items:flex-start}.cmd pre{flex:1;min-width:0}.cmd button{margin-top:6px;flex:none}
details{margin-top:8px}summary{cursor:pointer;color:var(--sub);font-size:13px;padding:6px 0}
.wide{overflow-x:auto}table{border-collapse:collapse;font-size:13px;width:100%}th,td{text-align:left;padding:5px 12px 5px 0;border-bottom:1px solid var(--grid);vertical-align:top}th{color:var(--sub);font-weight:500;white-space:nowrap}td.r,th.r{text-align:right;font-variant-numeric:tabular-nums;white-space:nowrap}
.big td{white-space:nowrap}
#tip{position:fixed;z-index:9;max-width:280px;background:var(--card);color:var(--ink);border-radius:8px;box-shadow:0 0 0 1px var(--base),0 6px 20px rgb(0 0 0/.18);padding:8px 12px;font-size:12.5px;line-height:1.55;pointer-events:none;display:none}
#tip b{display:block;font-size:13px}#tip div{display:flex;justify-content:space-between;gap:14px}#tip div span:last-child{color:var(--sub)}
[hidden]{display:none!important}
@media (min-width:640px){.row{--l:9rem}body{font-size:16px}h1{font-size:25px}}
@media print{.tools,button{display:none}}
`;
// 吹き出し・コピー・並べ替えだけ。無くても、数は図の右と表で読める
const JS = `
const tip=document.getElementById('tip');
const show=(e,x,y)=>{const d=JSON.parse(e.dataset.tip);tip.textContent='';const h=document.createElement('b');h.textContent=d[0];tip.append(h);for(const [k,v] of d.slice(1)){const r=document.createElement('div'),a=document.createElement('span'),b=document.createElement('span');a.textContent=v;b.textContent=k;r.append(a,b);tip.append(r)}tip.style.display='block';const w=tip.offsetWidth,t=tip.offsetHeight;tip.style.left=Math.max(8,Math.min(innerWidth-w-8,x+12))+'px';tip.style.top=(y+t+20>innerHeight?Math.max(8,y-t-12):y+16)+'px'};
const hide=()=>{tip.style.display='none'};
document.addEventListener('pointermove',e=>{const r=e.target.closest?.('[data-tip]');r?show(r,e.clientX,e.clientY):hide()});
document.addEventListener('focusin',e=>{if(!e.target.matches?.('[data-tip]')||!e.target.matches(':focus-visible'))return;const b=e.target.getBoundingClientRect();show(e.target,b.left+80,b.bottom-14)});
document.addEventListener('focusout',hide);addEventListener('scroll',hide,{passive:true});
document.addEventListener('click',async e=>{const b=e.target.closest('button[data-copy]');if(!b)return;const s=document.getElementById(b.dataset.copy).textContent;let ok=true;try{await navigator.clipboard.writeText(s)}catch{const t=document.createElement('textarea');t.value=s;document.body.append(t);t.select();ok=document.execCommand('copy');t.remove()}const w=b.textContent;b.textContent=ok?'コピーした':'コピーできない';setTimeout(()=>{b.textContent=w},1400)});
const list=document.getElementById('all');
if(list){const rows=[...list.children],g=n=>document.getElementById(n),q=g('q'),by=g('by'),what=g('what'),more=g('more');let full=false;
const draw=()=>{const s=q.value.trim(),k=by.value,f=what.value,V=r=>+r.dataset.v;rows.sort((a,b)=>k==='name'?a.dataset.name.localeCompare(b.dataset.name,'ja'):k==='cost'?a.dataset.cost-b.dataset.cost||V(b)-V(a):k==='weak'?V(a)-V(b):k==='far'?Math.abs(V(b))-Math.abs(V(a)):V(b)-V(a));let n=0,all=0;for(const r of rows){const ok=(!s||r.dataset.name.includes(s))&&(f==='all'||(f==='out'?r.dataset.tier==='out'||r.dataset.tier==='maybe':r.dataset.tier===f));all+=ok;r.hidden=!ok||(!full&&n>=24);n+=ok;list.append(r)}more.hidden=full||all<=24;more.textContent='残り '+(all-24)+' 枚も出す';g('none').hidden=all>0};
for(const x of [q,by,what])x.addEventListener('input',draw);more.addEventListener('click',()=>{full=true;draw()});draw()}
`;

// 1行の図：灰色の帯＝許す幅、線＝95% の幅、点＝見積もり。X＝図の端
const side = (v, tier) => (tier === 'out' || tier === 'maybe' ? (v > 0 ? 's' : 'w') : 'n');
function plot(v, lo, hi, band, X, cls, at = 0) {
  const x = u => Math.max(0, Math.min(100, 50 + 50 * (u - at) / X)), f = u => x(u).toFixed(2);
  return `<div class="plot ${cls}"><i class="band" style="left:${f(at - band)}%;width:${(x(at + band) - x(at - band)).toFixed(2)}%"></i>${at ? '' : '<i class="zero" style="left:50%"></i>'}${Number.isFinite(lo) ? `<i class="bar" style="left:${f(lo)}%;width:${(x(hi) - x(lo)).toFixed(2)}%"></i>` : ''}<i class="dot" style="left:${f(v)}%"></i></div>`;
}
function axis(X) {
  const s = X > 0.2 ? 0.1 : X > 0.08 ? 0.05 : 0.02, t = [], end = Math.floor(X * 0.93 / s + 1e-9);
  for (let i = -end; i <= end; i++) t.push(i * s);
  return `<div class="row axis" aria-hidden="true"><span></span><div class="plot">${t.map(v => `<span style="left:${(50 + 50 * v / X).toFixed(1)}%">${v ? pt(v, 0) : '0'}</span>`).join('')}</div><span></span></div>`;
}
const tipOf = t => ` tabindex="0" data-tip="${esc(JSON.stringify(t))}"`;
const row = (k, v, lo, hi, band, X, cls, tip) => `<div class="row"${tipOf(tip)}><span class="k">${esc(k)}</span>${plot(v, lo, hi, band, X, cls)}<span class="v">${pt(v)}</span></div>`;
const scale = list => Math.min(0.4, Math.max(0.12, Math.ceil(Math.max(0, ...list.filter(Number.isFinite).map(Math.abs)) * 50 + 0.5) * 0.02));
const table = (head, rows, right = [], cls = '') => `<div class="wide"><table${cls ? ` class="${cls}"` : ''}><thead><tr>${head.map((h, i) => `<th${right.includes(i) ? ' class="r"' : ''}>${esc(h)}</th>`).join('')}</tr></thead><tbody>${rows.map(r => `<tr>${r.map((c, i) => `<td${right.includes(i) ? ' class="r"' : ''}>${esc(c)}</td>`).join('')}</tr>`).join('')}</tbody></table></div>`;
const points = list => (list.length === 1 ? esc(list[0]) : `<ul>${list.map(x => `<li>${esc(x)}</li>`).join('')}</ul>`);
const fold = (name, body) => `<details><summary>${esc(name)}</summary>${body}</details>`;
const legend = `<div class="legend"><span class="s"><b></b>強すぎる</span><span class="w"><b></b>弱すぎる</span><span class="n"><b></b>幅の中・まだ分からない</span><span><b class="sq"></b>許す幅</span><span><b class="ln"></b>95% の幅</span></div>`;
const TODO = ['found', 'trying', 'short', 'drop', 'human'];

/** 先頭の1文 */
export function headline(J) {
  if (!J.data.games) return 'まだ測っていません。';
  const n = s => J.top.filter(t => s.includes(t.step)).length, bad = J.health.filter(h => h.state === 'out'), out = [];
  if (n(['adopt'])) out.push(`入れてよい直しが ${n(['adopt'])} 枚`);
  if (n(['chosen', 'hold'])) out.push(`確かめ直しを待つ案が ${n(['chosen', 'hold'])} 枚`);
  if (n(TODO)) out.push(`外れか疑いのある札が${out.length ? 'ほかに' : ''} ${n(TODO)} 枚`);
  return `${bad.length ? `${bad.map(h => h.name).join('と')}が目標の外。` : ''}${out.length ? out.join('、') + '。' : J.data.se > 0.03 ? 'まだ試合が足りず、外れた札は決められない。' : '外れた札は見つかっていない。'}`;
}

function candidate(t, i, X) {
  const measured = t.fixes.filter(f => f.n).sort((a, b) => (b.best ?? 0) - (a.best ?? 0)), best = t.fixes.find(f => f.choice) || measured[0] || t.fixes[0], rest = t.fixes.filter(f => f !== best), v = t.verdict && !['found', 'trying'].includes(t.step) ? t.verdict : null;
  const after = v && best?.patch === v.patch ? { mean: v.left, sd: v.leftSd } : best?.after, tips = [t.name, ['合わせて', `${pt(t.delta)}（${range(t.lo, t.hi)}）`], ['見た記録から', `${pt(t.by.look.v)}（${range(t.by.look.lo, t.by.look.hi)}）`]], dl = [], four = t.four;
  if (t.by.swap) tips.push(['1枠の入れ替え', `${pt(t.by.swap.v)} ±${wide(t.by.swap.se)}（${num(t.by.swap.n)} 組）`]);
  if (t.by.again) tips.push(['確かめ直しの種', `${pt(t.by.again.v)} ±${wide(t.by.again.se)}（${num(t.by.again.n)} 組）`]);
  tips.push(['許す幅の外の見込み', pc(t.out, 0)]);
  const fixLine = f => `<b>${esc(f.label)}</b><br><span class="sub">${f.n ? `効き目 ${pt(f.mean)} ±${wide(f.sd)}、直したあと ${pt(f.after.mean)}（${range(f.after.mean - 1.96 * f.after.sd, f.after.mean + 1.96 * f.after.sd)}）。${num(f.n)} 組のうち勝敗が変わったのは ${num(f.flips)}` : `見込み ${pt(f.pred)}（まだ測っていない）`}</span>${f.text ? `<br><span class="sub">文：${esc(f.text)}</span>` : f.kinds?.includes('text') ? '<br><span class="sub">カードの文は人が直す（数の場所を自動で決められない）</span>' : ''}${(f.notes || []).map(n => `<br><span class="sub">注意：${esc(n)}</span>`).join('')}`;
  if (t.why.length) dl.push(['なぜ', points(t.why.slice(0, 3).map(w => w.text))]);
  if (best) dl.push([best.choice ? '直し方' : '案', `${fixLine(best)}${rest.length ? fold(`ほかの案 ${rest.length}`, `<ul>${rest.map(f => `<li>${fixLine(f)}</li>`).join('')}</ul>`) : ''}`]);
  if (v) dl.push(['確かめ直し', `使っていない種で ${pt(v.v)} ±${wide(v.se)}（${num(v.n)} 組）。直したあと ${pt(v.left)}（${range(v.left - 1.96 * v.leftSd, v.left + 1.96 * v.leftSd)}）${v.attempt > 1 ? `。${v.attempt} 回目なので、基準を1段きびしくした` : ''}`]);
  if (t.place && ['adopt', 'chosen', 'hold'].includes(t.step)) dl.push(['直す所', `<code>${esc(t.place.file)}</code> の ${t.place.line} 行目${t.place.via?.length ? `<br><span class="sub">${esc(t.place.via[0].file)} は、ここから ${esc(t.place.via[0].by)} が書き出す</span>` : ''}`]);
  if (t.human.length && !['adopt', 'chosen'].includes(t.step)) dl.push(['人が決める', points(t.human.slice(0, 3))]);
  dl.push(['4つの値', `<span class="sub">山に1枚入れると ${pt(four.adopt.v)}（1試合で引くのは ${pc(four.adopt.drawn, 0)}）。最初の手札にあると ${four.open ? pt(four.open.v) : '—'}。${four.easy.chance ? `出せずに残るのは ${pc(four.easy.stuck, 0)}。` : ''}${four.cast ? `出したあとの勝率の差 ${pt(four.cast.after)}（参考）。` : ''}</span>`]);
  const S = side(t.delta, t.tier), inBand = after && Math.abs(after.mean) <= t.band;
  if (!inBand && after && ['chosen', 'short', 'human'].includes(t.step)) dl.splice(-1, 0, ['足りない分', `この案だけでは、許す幅まで ${pt(Math.abs(after.mean) - t.band).slice(1)} 点とどかない見込み。数字より文を直すほうがよいかもしれない`]);
  return `<li class="card"><div class="head"><span class="no">${i + 1}</span><h3>《${esc(t.name)}》</h3><span class="sub">コスト${t.cost}${t.stats ? ` ${esc(t.stats)}` : ''}${t.kw.length ? ` ${esc(t.kw.join('・'))}` : ''}${t.rarity ? `　${esc(t.rarity)}` : ''}</span></div>
<div class="tags"><span class="tag ${S}"><b></b>${lean(t.delta, t.tier)}</span><span class="tag">${TIER[t.tier]}</span><span class="tag${t.step === 'adopt' ? ' go' : ''}">${STEP[t.step]}</span></div>
${axis(X)}${row('いま', t.delta, t.lo, t.hi, t.band, X, side(t.delta, t.tier), tips)}${after ? row('直したあと', after.mean, after.mean - 1.96 * after.sd, after.mean + 1.96 * after.sd, t.band, X, inBand ? 'n' : after.mean > 0 ? 's' : 'w', [`${t.name}　${best.label}`, ['直したあと', pt(after.mean)], ['95% の幅', range(after.mean - 1.96 * after.sd, after.mean + 1.96 * after.sd)]]) : ''}
${t.text ? `<p class="sub">${esc(t.text)}</p>` : ''}<dl>${dl.map(([k, d]) => `<dt>${k}</dt><dd>${d}</dd>`).join('')}</dl></li>`;
}

function healthRow(h) {
  const [a, b] = h.goal, mid = (a + b) / 2, half = (b - a) / 2, X = Math.max(half * 1.8, Math.abs(h.lo - mid) * 1.1, Math.abs(h.hi - mid) * 1.1), f = v => (h.show === 'pc' ? pc(v) : v.toFixed(1)), goal = h.show === 'pc' ? `${(100 * a).toFixed(0)}〜${(100 * b).toFixed(0)}%` : `${a}〜${b}`, [mark, word] = HEALTH[h.state];
  return `<li class="row two" style="--l:7.6rem"${tipOf([h.name, ['測った値', f(h.v)], ['95% の幅', `${f(h.lo)} 〜 ${f(h.hi)}`], ['目標', goal], ...(h.others || []).map(o => [`${o.brain} どうし`, f(o.v)])])}><div class="k">${esc(h.name)}<div class="sub">${mark} ${word}</div></div><div>${plot(h.v, h.lo, h.hi, half, X, h.state === 'out' ? (h.v > mid ? 's' : 'w') : 'n', mid)}<div class="sub" style="text-align:center;font-size:11px;line-height:1.4">目標 ${goal}</div></div><span class="v">${f(h.v)}</span></li>`;
}

/** text＝端末に出すまとめ（AI に渡す文として、ボタンでコピーできる） */
export function toHtml(J, text = '') {
  const B = J.box, body = [], sec = (name, lead, html, id = '') => body.push(`<section${id ? ` id="${id}"` : ''}><h2>${esc(name)}</h2>${lead ? `<p class="lead">${esc(lead)}</p>` : ''}${html}</section>`), main = J.top.filter(t => t.step !== 'keep').slice(0, 10), keep = J.top.filter(t => t.step === 'keep');
  if (J.data.games) {
    const X = scale(main.flatMap(t => [t.lo, t.hi])), items = main.map((t, i) => candidate(t, i, X)), more = items.slice(OPEN);
    sec('直す候補', main.length ? `点は「引いた試合の勝率が、同じ山のふつうの札を引いたときより何ポイント高いか」。灰色の帯（±${(100 * J.targets.band).toFixed(0)}）の中なら直さない。` : '', main.length ? `${legend}<ol class="plain">${items.slice(0, OPEN).join('')}</ol>${more.length ? fold(`ほかの候補 ${more.length} 枚`, `<ol class="plain">${more.join('')}</ol>`) : ''}` : `<div class="card">${J.data.se > 0.03 ? 'まだ決められません。試合を足すと、ここに並びます。' : '許す幅の外にある札は、見つかっていません。'}</div>`);
    if (keep.length) body.push(fold(`差し替えて測ったら、変えないことにした札 ${keep.length} 枚`, `<div class="card">${table(['札', 'いま', '95% の幅', '判定', '試した案'], keep.map(t => [t.name, pt(t.delta), range(t.lo, t.hi), TIER[t.tier], t.fixes.filter(f => f.n).map(f => `${f.label}（${pt(f.mean)}）`).join('、')]), [1])}</div>`));
  }
  sec('次にすること', '', `<ol class="plain">${J.next.map((n, i) => `<li class="card"><h3>${i + 1}. ${esc(n.what)}</h3><p class="sub">${esc(n.why)}</p>${n.do?.length ? points(n.do).replace('<ul>', '<ul style="margin:6px 0 0;padding-left:1.1em;font-size:14px">') : ''}${n.cmd ? `<div class="cmd"><pre id="c${i}">${esc(n.cmd)}</pre><button type="button" data-copy="c${i}">コピー</button></div>` : ''}</li>`).join('')}</ol>`, 'next');
  if (J.data.games) {
    const tried = J.rules.filter(r => r.shape), X = scale(J.cards.flatMap(c => [c.lo, c.hi]).map(v => v * 0.9));
    sec('箱の形', '灰色の帯が目標。', `<ul class="card plain">${J.health.map(healthRow).join('')}</ul>${J.shape.draws ? `<p class="sub">同時に倒れた試合 ${num(J.shape.draws)}。</p>` : ''}${J.ruleIdeas.length ? `<p class="sub">ルールの数を1つ動かす案（決めるのは人）：${J.ruleIdeas.map(r => `${esc(r.text)} <code>${esc(r.patch)}</code>`).join('、')}。try の --patch='…' で測れます。</p>` : ''}${tried.length ? table(['試したルール', '先攻の勝ち', '手番の数', '組'], tried.map(r => [r.text, `${pc(r.shape.first.before)} → ${pc(r.shape.first.after)}（差 ${pt(r.shape.first.diff)} ±${wide(r.shape.first.se)}）`, `${r.shape.turns.before.toFixed(1)} → ${r.shape.turns.after.toFixed(1)}`, num(r.shape.n)]), [3]) : ''}`);
    const tips = c => [c.name, ['いまの外れ', `${pt(c.mean)}（${range(c.lo, c.hi)}）`], ['判定', TIER[c.tier]], ['見た試合', num(c.n)], ['1試合で引く割合', pc(c.drawn, 0)], ['最初の手札にあると', c.open ? pt(c.open.v) : '—'], ['出せずに残る', c.stuck ? pc(c.stuck.v, 0) : '—'], ['単純な勝率の差', pt(c.naive)]];
    const line = c => `<li data-name="${esc(c.name)}" data-cost="${c.cost ?? 0}" data-v="${(c.mean || 0).toFixed(5)}" data-tier="${c.tier}">${row(c.name, c.mean, c.lo, c.hi, c.band, X, side(c.mean, c.tier), tips(c))}</li>`;
    sec(`札ぜんぶ ${J.cards.length} 枚`, '貯めた試合だけから見た外れ。1枠の入れ替えで測り直した札は、上の「直す候補」の数字のほうが新しい。', `<div class="tools"><select id="by" aria-label="並べ方"><option value="strong">強い順</option><option value="weak">弱い順</option><option value="far">外れの大きい順</option><option value="cost">コスト順</option><option value="name">名前順</option></select><select id="what" aria-label="しぼりこみ"><option value="all">ぜんぶ</option><option value="out">外れと疑い</option><option value="unsure">まだ分からない</option><option value="in">許す幅の中</option></select><input id="q" type="search" placeholder="札の名前でさがす" aria-label="札の名前でさがす"></div>${legend}<div class="card">${axis(X)}<ul id="all" class="plain">${J.cards.map(line).join('')}</ul><p id="none" class="sub" hidden>当てはまる札がありません。</p><button type="button" id="more" hidden></button></div>${fold('表で見る', table(['札', 'コスト', '外れ', '95% の幅', '判定', '見た試合', '引く割合', '山に1枚入れると', '最初の手札', '出せずに残る', '出したあと（参考）', '単純な勝率の差'], J.cards.map(c => [c.name, `${c.cost ?? ''}${c.stats ? `（${c.stats}）` : ''}`, pt(c.mean), range(c.lo, c.hi), TIER[c.tier], num(c.n), pc(c.drawn, 0), pt(c.adopt), c.open ? pt(c.open.v) : '—', c.stuck ? pc(c.stuck.v, 0) : '—', c.cast ? pt(c.cast.after) : '—', pt(c.naive)]), [2, 5, 6, 7, 8, 9, 10, 11], 'big'))}`);
    deeper(J, sec);
  }
  const notes = [...J.notes, ...(J.data.games ? ['「出したあと」は参考です。勝っているから出せる、が入るので、直す・直さないの判断には使っていません。', '試合の長さや出した回数で数字を割り引くことはしていません。札を入れた結果として変わる物なので、割り引くと札の働きまで消えるためです。'] : [])];
  if (notes.length) sec('読み方と弱い所', '', `<div class="card"><ul style="margin:0;padding-left:1.1em">${notes.map(x => `<li>${esc(x)}</li>`).join('')}</ul></div>`);
  if (J.history?.length) sec('前の版', '札かルールが変わる前の測り。', `<div class="card">${table(['いつ', '試合', '先攻の勝ち', '手番の数', '外れ', '疑い'], J.history.map(h => [h.at, num(h.games), pc(h.first), h.turns?.toFixed?.(1) ?? '—', h.out, h.maybe]), [1, 2, 3, 4, 5])}</div>`);
  const meta = [J.data.games ? `${J.brain} どうし ${num(J.data.games)} 戦` : '', J.data.tries ? `差し替え ${num(J.data.tries)} 組` : '', J.data.confirms ? `確かめ直し ${num(J.data.confirms)} 組` : '', J.commit ? `版 ${J.commit}` : '', J.made].filter(Boolean).join('　'), rules = Object.entries(B.rules || {}).map(([k, v]) => `${k}=${v}`).join(' ');
  return `<!doctype html><html lang="ja"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(B.name)}　バランスの報告</title><style>${CSS}</style></head><body><main><p class="sub">${esc(B.name)}（${esc(B.pattern)}）・${esc(BUILD[B.build] || B.build)}${rules ? `・${esc(rules)}` : ''}</p><h1>${esc(headline(J))}</h1><p class="sub">${esc(meta)}</p>${J.next.length ? `<p style="margin-top:10px">次にすること：<a href="#next">${esc(J.next[0].what)}</a></p>` : ''}${text ? `<p style="margin-top:10px"><button type="button" data-copy="agent">AI に渡す文をコピー</button></p><pre id="agent" hidden>${esc(text)}</pre>` : ''}${body.join('')}</main><div id="tip" role="status"></div><script>${JS}</script></body></html>`;
}

// 箱の深いところ：組の差・2枚組・案どうし・確かめ直し・残る札・測っていない札・見立て
function deeper(J, sec) {
  const G = J.groups, bad = G.filter(g => g.state === 'out' || g.state === 'edge'), X = scale(G.flatMap(g => [g.lo, g.hi])), goal = J.targets.group ?? 0.03, line = g => row(g.label, g.v, g.lo, g.hi, goal, X, g.state === 'out' ? (g.v > 0 ? 's' : 'w') : 'n', [g.label, ['差', pt(g.v)], ['95% の幅', range(g.lo, g.hi)], ['札の種類', num(g.cards)]]);
  if (G.length) sec('色・種類・言葉ごとの差', `その組の札を引いたときと、同じ山のほかの札を引いたときの、勝率の差。${bad.length ? '' : '目立った偏りは見つかっていません。'}`, `<div class="card">${bad.length ? axis(X) + bad.map(line).join('') : ''}${fold(`ぜんぶ見る（${G.length}）`, axis(X) + G.map(line).join(''))}</div>`);
  if (J.colorDecks.length) sec('山の色ごとの勝率', '', `<div class="card">${table(['色', '勝率', '95% の幅', '試合'], J.colorDecks.map(c => [c.name, pc(c.v), `${pc(c.lo)} 〜 ${pc(c.hi)}`, num(c.n)]), [1, 3])}</div>`);
  if (J.pairs.tried) sec('2枚組の相性', `${num(J.pairs.tried)} 通りを見て、${J.pairs.list.length ? '目立った組だけを並べた。' : 'はっきりした組は見つかっていません。'}${J.pairs.se ? `1組のぶれは ±${(196 * J.pairs.se).toFixed(0)} 点なので、それより小さな相性は見えません。` : ''}`, J.pairs.list.length ? `<div class="card">${table(['組', '一緒のときの上乗せ', '95% の幅', '判定'], J.pairs.list.map(p => [`${p.an} と ${p.bn}`, pt(p.mean), range(p.lo, p.hi), TIER[p.tier] || p.tier]), [1])}</div>` : '');
  const c = J.confirm?.last, r = c?.result, name = id => J.top.find(x => x.id === id)?.name || J.cards.find(x => x.id === id)?.name || id;
  if (r) {
    const t = r.together, s = r.shape, d = r.redo;
    sec(`確かめ直し（${c.n} 回目）`, `使っていない種 ${num(c.from)}〜${num(c.from + c.seeds - 1)}。案と基準は、回す前に帳面へ書いた。`, `<div class="card">${table(['札', '案', '効き目', '直したあと', '答え'], r.singles.map(v => [name(v.id), J.top.find(x => x.id === v.id)?.fixes.find(f => f.patch === v.patch)?.label || v.patch, `${pt(v.v)} ±${wide(v.se)}`, `${pt(v.left)}（${range(v.left - 1.96 * v.leftSd, v.left + 1.96 * v.leftSd)}）`, STEP[v.say] || v.say]), [], 'big')}${t ? `<p class="sub">全部いっしょに入れたとき：片方のチームに入れて ${pt(t.real)}、1つずつの足し算では ${pt(t.sum)}。ずれ ${pt(t.gap)} ±${wide(t.se)}${Math.abs(t.gap) > 1.96 * t.se ? '（案どうしが効き合っている）' : '（足し算と合っている）'}。</p>` : ''}${s ? `<p class="sub">両方のチームに入れたとき：先攻の勝ち ${pc(s.first.before)} → ${pc(s.first.after)}（差 ${pt(s.first.diff)} ±${wide(s.first.se)}）、片側の手番の数 ${s.turns.before.toFixed(1)} → ${s.turns.after.toFixed(1)}。</p>` : ''}${d ? `<p class="sub">山も組み直したとき：先攻の勝ち ${pc(d.first.before)} → ${pc(d.first.after)}（差 ${pt(d.first.diff)} ±${wide(d.first.se)}）。直した札が1つの卓（山4つ）に入る枚数：${(d.picks || []).map(p => `${esc(name(p.id))} ${p.before.toFixed(2)} → ${p.after.toFixed(2)}`).join('、')}。</p>` : ''}</div>`);
  }
  if (J.mix?.terms.length) {
    const clear = J.mix.terms.filter(t => Math.abs(t.v) > 1.96 * t.se), T = l => table(['組', '足し算からのずれ', '95% の幅'], l.map(t => [t.names.join(' と '), pt(t.v), range(t.v - 1.96 * t.se, t.v + 1.96 * t.se)]), [1]);
    sec('案どうしの影響', `くじで入れたり入れなかったりした ${num(J.mix.games)} 組から、${J.mix.terms.length} 通りを見た。${clear.length ? '足し算からはっきりずれる組：' : 'はっきりしたずれは無い（1つずつの効き目を足してよい）。'}`, `<div class="card">${clear.length ? T(clear) : ''}${fold('ぜんぶ見る', T(J.mix.terms))}</div>`);
  }
  if (J.stuck.length) sec('出せずに残る札', '手に来てから味方の手番が3回以上あっても、出せなかった割合。ボットが使えていないだけのこともある。', `<div class="card">${table(['札', '残る割合', '95% の幅', '回'], J.stuck.map(s => [s.name, pc(s.v, 0), `${pc(s.lo, 0)} 〜 ${pc(s.hi, 0)}`, num(s.n)]), [1, 3])}</div>`);
  if (J.unseen.length) sec(`測っていない札 ${J.unseen.length} 枚`, 'この作り方の山には、1度も入らなかった札。', `<div class="card">${esc(J.unseen.slice(0, 200).map(c => c.name).join('、'))}</div>`);
  const h = J.data.hint;
  if (h) sec('読んだ見立てを混ぜた影響', `${h.n} 枚の点を、弱い見立てとして混ぜた（ばらつき1つぶんで ${pt(h.slope)} 点ずらす）。`, `<div class="card">${h.changed.length ? table(['札', '混ぜない', '混ぜた'], h.changed.map(c => [c.name, `${TIER[c.from]}（${pt(c.before)}）`, `${TIER[c.to]}（${pt(c.after)}）`])) : '混ぜても混ぜなくても、判定が変わった札はありません。'}</div>`);
}

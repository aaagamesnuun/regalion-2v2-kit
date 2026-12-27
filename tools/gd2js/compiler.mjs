// GDScript（画面に依存しない分）→ JavaScript。
// 入口から preload / load をたどって全部を読み、1つの束（ES モジュール）にする。
// 対応していない書き方は GdError（ファイル名と行）で止める。黙って通さない。
import fs from "node:fs";
import path from "node:path";
import { GdError } from "./lexer.mjs";
import { parse } from "./parser.mjs";
import {
  T, ARR, PACK, SCR, INST, NAT, typeName, same, TYPE_NAMES, TYPE_CONSTS, FUNCS, SPECIAL, REFUSED, ARRAY, PACKED, DICTM, STRING, DYN, CLASSES, NATIVE,
} from "./builtins.mjs";

// JS の演算子の強さ
const P = { SEQ: 1, ASSIGN: 2, COND: 3, OR: 4, AND: 5, BOR: 6, BXOR: 7, BAND: 8, EQ: 9, REL: 10, SHIFT: 11, ADD: 12, MUL: 13, POW: 14, UN: 15, CALL: 18, ATOM: 20 };

const RESERVED = new Set(("abstract arguments await boolean break byte case catch char class const continue debugger default delete do double else enum eval export extends "
  + "false final finally float for function goto if implements import in instanceof int interface let long native new null package private protected public return short static super "
  + "switch synchronized this throw throws transient true try typeof undefined var void volatile while with yield NaN Infinity Math Object Array Number String Map Set BigInt JSON "
  + "console Uint32Array Float64Array Int32Array Script GObject GFloat Color Native RegExp Error performance createHash PackedInt32Array PackedInt64Array PackedByteArray "
  + "PackedFloat32Array PackedFloat64Array PackedStringArray TimeClass JSONClass RegExClass RandomNumberGenerator ConfigFileClass process globalThis").split(" "));
const PROTO = new Set(Object.getOwnPropertyNames(Object.prototype));
const IDENT = /^[\p{ID_Start}_][\p{ID_Continue}_]*$/u;

const mk = (c, p, t, x) => ({ c, p, t, fx: false, mem: false, cheap: false, lit: undefined, ...x });
/** 優先順位が足りなければ括弧で包む */
const w = (e, min) => (e.p >= min ? e.c : `(${e.c})`);
const arg = (e) => w(e, P.ASSIGN);
const str = (s) => JSON.stringify(s).replace(/[\u2028\u2029]/g, (c) => `\\u${c.charCodeAt(0).toString(16)}`);
/** 辞書の鍵の持ち方（runtime の $ks と同じ） */
const mangle = (k) => (/^[0-9#$]/.test(k) || k === "__proto__" ? "$" + k : k);
const prop = (base, name) => { const m = mangle(name); return IDENT.test(m) ? `${base}.${m}` : `${base}[${str(m)}]`; };
/** 数の直書き。負の数は「- 」の式と同じ強さ（--5 のような並びを作らないため） */
const num = (v, t) => mk(Object.is(v, -0) && t === T.FLOAT ? "-0" : typeof v === "bigint" ? v.toString() : String(v), v < 0 || Object.is(v, -0) ? P.UN : P.ATOM, t, { lit: t === T.INT ? Number(v) + 0 : v, cheap: true });
const isNum = (t) => t.k === "int" || t.k === "float";
const isDyn = (t) => t.k === "var" || t.k === "obj" || t.k === "anyscript";

class Script {
  constructor(res, rel, js, ast) {
    this.res = res; this.rel = rel; this.js = js; this.ast = ast;
    this.base = null; this.members = new Map(); this.derived = [];
    this.hard = new Set(); this.soft = new Set();
    this.tScr = null; this.tInst = null;
  }
  find(name) { for (let s = this; s; s = s.base) { const m = s.members.get(name); if (m) return m; } return null; }
}

/** 式の中で、その名前を使っているか */
const uses = (n, names) => n !== null && typeof n === "object" && (Array.isArray(n) ? n.some((x) => uses(x, names)) : (n.k === "id" && names.includes(n.name)) || Object.keys(n).some((k) => k !== "type" && uses(n[k], names)));

/** 関数1つ（内包の func は outer つき）を作っている間の状態 */
class Ctx {
  constructor(s, o = {}) {
    this.s = s; this.isStatic = o.isStatic ?? false; this.outer = o.outer ?? null; this.fn = o.fn ?? null; this.ret = o.ret ?? T.VAR;
    this.konst = o.konst ?? false; this.scopes = [new Map()]; this.temps = []; this.root = this.outer ? this.outer.root : this;
    if (!this.outer) { this.seq = 0; this.used = new Set(); }
    this.copies = new Map(); // 作った時点の値を写しておく外の変数（内包の func）
  }
  push() { this.scopes.push(new Map()); }
  pop() { this.scopes.pop(); }
  id(prefix) { return `$${prefix}${++this.root.seq}`; }
  tmp() { const n = this.id("t"); this.temps.push(n); return n; }
  declare(name, t, d, extra = {}) {
    if (this.scopes.some((x) => x.has(name))) throw new GdError(this.s.rel, d.line, `同じ関数の中に、変数「${name}」が2つある`);
    let js = RESERVED.has(name) ? name + "$" : name;
    while (this.scopes[this.scopes.length - 1].has(name) === false && [...this.scopes[this.scopes.length - 1].values()].some((v) => v.js === js)) js += "$";
    const v = { name, js, t, d, ctx: this, ...extra };
    this.scopes[this.scopes.length - 1].set(name, v);
    return v;
  }
  local(name) {
    for (let i = this.scopes.length - 1; i >= 0; i--) { const v = this.scopes[i].get(name); if (v) return v; }
    if (this.outer) {
      const v = this.outer.local(name);
      if (v && v.d && v.d.assigned > 0 && !v.alias) this.copies.set(v.js, v);
      return v;
    }
    return null;
  }
}

export class Compiler {
  /**
   * @param {{root:string, entries:string[], optional?:string[], checked?:boolean, breaks?:string[]}} o
   * root はプロジェクトの根、entries は root からの道。
   * 「tools/bench.gd#decks_of,any_decks」のように書くと、そのファイルの中の関数だけを使う（画面のクラスを継承していてもよい）
   */
  constructor(o) {
    this.root = o.root;
    this.entries = o.entries.map((e) => e.split("#")[0]);
    this.picks = new Map(o.entries.filter((e) => e.includes("#")).map((e) => ["res://" + e.split("#")[0], new Set(e.split("#")[1].split(","))]));
    this.checked = o.checked ?? false;
    this.breaks = new Set(o.breaks ?? []);
    this.scripts = new Map(); // res:// の道 → Script
    this.failed = new Map(); // load() の文字列だけで指されていて、変換できなかったもの
    this.notes = [];
    this.funcs = new Map(); // 名前 → [{s, d}]
    this.floatVars = new Set(); // float 型のメンバー変数の名前
    this.varTypes = new Map(); // メンバー変数の名前 → 型の一覧
    this.needV = new Set(); // Variant で受け渡しする口（名前$v）が要る関数の名前
    this.allV = false;
    this.consts = []; // [名前, 値の JS]（使う順）
    this.cbs = new Map(); // 関数を値として渡すときの包み
    this.classNames = null;
    this.names = new Set();
    this.reorders = 0;
  }

  err(s, line, msg) { throw new GdError(s.rel, line, msg); }
  note(s, line, msg) { this.notes.push(`${s.rel}:${line}: ${msg}`); }

  // ================================================================ 読み込み

  resolve(from, p) {
    if (p.startsWith("res://")) return "res://" + path.posix.normalize(p.slice(6));
    return "res://" + path.posix.normalize(path.posix.join(path.posix.dirname(from.rel), p));
  }

  load(res, from, line) {
    const have = this.scripts.get(res);
    if (have) return have;
    const rel = res.slice(6);
    const file = path.join(this.root, rel);
    if (!rel.endsWith(".gd")) throw new GdError(from ? from.rel : rel, line ?? 0, `スクリプト以外の preload は対応していない（${res}）`);
    if (!fs.existsSync(file)) throw new GdError(from ? from.rel : rel, line ?? 0, `ファイルが無い（${res}）`);
    const ast = parse(fs.readFileSync(file, "utf8"), rel);
    const pick = this.picks.get(res);
    if (pick) {
      for (const f of pick) if (!ast.funcs.some((x) => x.name === f)) throw new GdError(rel, 0, `関数 ${f} が無い`);
      ast.funcs = ast.funcs.filter((f) => pick.has(f.name));
      ast.extends = null;
    }
    const s = new Script(res, rel, this.jsName(rel), ast);
    this.scripts.set(res, s);
    if (ast.extends) {
      const x = ast.extends;
      if (x.path) s.base = this.load(this.resolve(s, x.path), s, x.line);
      else if (!["RefCounted", "Object", "Resource"].includes(x.name)) {
        const c = this.classPath(x.name);
        if (!c) this.err(s, x.line, `${x.name} を継承したスクリプトは対応していない（画面の部品など）`);
        s.base = this.load(c, s, x.line);
      }
      if (s.base) { s.hard.add(s.base); s.base.derived.push(s); }
    }
    for (const c of ast.consts) this.member(s, c.name, { k: "const", d: c, s });
    for (const v of ast.vars) this.member(s, v.name, { k: "var", d: v, s });
    for (const v of ast.statics) this.member(s, v.name, { k: "static", d: v, s });
    for (const f of ast.funcs) this.member(s, f.name, { k: "func", d: f, s });
    for (const e of ast.enums) this.enumMember(s, e);
    for (const d of this.pathsIn(ast)) {
      if (d.k === "preload") s.hard.add(this.load(this.resolve(s, d.path), s, d.line));
    }
    // load("res://….gd") と書いてあるもの。変換できなくても、そこを実行するまでは止めない
    for (const d of this.pathsIn(ast)) {
      if (d.k !== "str") continue;
      const p = this.resolve(s, d.v);
      if (this.scripts.has(p)) { s.soft.add(this.scripts.get(p)); continue; }
      if (this.failed.has(p)) continue;
      const before = new Map(this.scripts);
      try { s.soft.add(this.load(p, s, d.line)); } catch (e) {
        if (!(e instanceof GdError)) throw e;
        this.scripts = before;
        this.failed.set(p, e.message);
        this.note(s, d.line, `load("${p}") の先は変換できない（実行したら止まる）：${e.message}`);
      }
    }
    return s;
  }

  member(s, name, m) {
    if (s.members.has(name)) this.err(s, m.d.line, `同じ名前「${name}」が2つある`);
    if (PROTO.has(name) || name === "prototype") this.err(s, m.d.line, `「${name}」という名前は JS とぶつかる`);
    s.members.set(name, m);
  }

  enumMember(s, e) {
    let next = 0n;
    const vals = {};
    for (const it of e.items) {
      if (it.value !== null) {
        const v = it.value.k === "int" ? it.value.v : it.value.k === "un" && it.value.op === "neg" && it.value.a.k === "int" ? -it.value.a.v : null;
        if (v === null) this.err(s, it.line, "enum の値は整数の直書きだけ対応している");
        next = v;
      }
      vals[it.name] = Number(next);
      if (e.name === null) this.member(s, it.name, { k: "enumv", v: Number(next), d: { line: it.line }, s });
      next += 1n;
    }
    if (e.name !== null) this.member(s, e.name, { k: "enum", vals, d: e, s });
  }

  /** 構文木の中の preload と、res://….gd の文字列 */
  pathsIn(ast) {
    if (ast.$paths) return ast.$paths;
    const out = [];
    const walk = (n) => {
      if (n === null || typeof n !== "object") return;
      if (Array.isArray(n)) { for (const x of n) walk(x); return; }
      if (n.k === "preload") out.push(n);
      else if (n.k === "str" && /^res:\/\/[^\s]*\.gd$/.test(n.v)) out.push(n);
      for (const k in n) if (k !== "line") walk(n[k]);
    };
    for (const key of ["consts", "vars", "statics", "funcs"]) walk(ast[key]);
    Object.defineProperty(ast, "$paths", { value: out, enumerable: false });
    return out;
  }

  jsName(rel) {
    const base = rel.replace(/^src\/tag\//, "").replace(/\.gd$/, "").split(/[\/_.-]+/).filter(Boolean).map((x) => x[0].toUpperCase() + x.slice(1)).join("");
    let n = base.replace(/[^A-Za-z0-9]/g, "X");
    if (/^[0-9]/.test(n)) n = "G" + n;
    while (this.names.has(n)) n += "_";
    this.names.add(n);
    return n;
  }

  /** class_name → 道（使われたときだけ src を読む） */
  classPath(name) {
    if (this.classNames === null) {
      this.classNames = new Map();
      const walk = (dir) => {
        if (!fs.existsSync(dir)) return;
        for (const f of fs.readdirSync(dir, { withFileTypes: true })) {
          const p = path.join(dir, f.name);
          if (f.isDirectory()) { if (!f.name.startsWith(".")) walk(p); } else if (f.name.endsWith(".gd")) {
            const m = /^class_name\s+([\p{ID_Start}_][\p{ID_Continue}_]*)/mu.exec(fs.readFileSync(p, "utf8"));
            if (m) this.classNames.set(m[1], "res://" + path.relative(this.root, p).split(path.sep).join("/"));
          }
        }
      };
      walk(path.join(this.root, "src"));
    }
    return this.classNames.get(name) ?? null;
  }

  // ================================================================ 全体

  compile() {
    for (const e of this.entries) this.load("res://" + e, null, 0);
    for (const s of this.scripts.values()) {
      for (const m of s.members.values()) {
        if (m.k === "func") {
          if (!this.funcs.has(m.d.name)) this.funcs.set(m.d.name, []);
          this.funcs.get(m.d.name).push(m);
        }
      }
    }
    for (const s of this.scripts.values()) for (const f of s.ast.funcs) this.locals(f, s);
    for (const s of this.scripts.values()) {
      for (const v of s.ast.vars) {
        const t = this.varType(s.members.get(v.name));
        if (t.k === "float") this.floatVars.add(v.name);
        if (!this.varTypes.has(v.name)) this.varTypes.set(v.name, []);
        this.varTypes.get(v.name).push(t);
      }
    }
    const order = this.order();
    const bodies = [];
    for (const s of order) bodies.push(this.genScript(s));
    // 名前$v は、本文を作り終えてから必要な分が決まる。口を作る間に定数が増えることがあるので、並べるのはその後
    const tables = order.map((s) => this.genTable(s));
    const out = [];
    out.push(...order.map((s) => `var ${s.js}$S = new Script(${str(s.res)});`));
    for (const b of bodies) out.push(b.code);
    out.push("// ---- 定数");
    for (const [n, c, cm, loose] of this.consts) out.push(`var ${n} = ${this.checked && !loose ? `$freeze(${c})` : c};${cm ? ` // ${cm}` : ""}`);
    out.push("// ---- 口");
    out.push(...tables);
    out.push("// ---- static var と _static_init");
    for (const b of bodies) out.push(...b.statics);
    out.push("// ---- 外へ出す口");
    out.push("export const lib = {");
    for (const s of order) out.push(this.genExport(s));
    out.push("};");
    return out.join("\n") + "\n";
  }

  /** 継承と preload の先が前に来る並び */
  order() {
    const seen = new Set();
    const out = [];
    const visit = (s) => {
      if (seen.has(s)) return;
      seen.add(s);
      if (s.base) visit(s.base);
      for (const d of s.hard) visit(d);
      out.push(s);
      for (const d of s.soft) visit(d);
    };
    for (const s of this.scripts.values()) visit(s);
    // 継承の元が必ず先
    const res = [];
    const put = (s) => { if (res.includes(s)) return; if (s.base) put(s.base); res.push(s); };
    for (const s of out) put(s);
    return res;
  }

  // ================================================================ 型

  type(t, s, line) {
    if (t === null) return T.VAR;
    if (t.name === "Array" && t.args.length === 1) {
      const e = this.type(t.args[0], s, line);
      if (e.k === "float") this.err(s, line, "Array[float] は対応していない（中身の型なしの Array か Array[int] を使う）");
      return ARR(e);
    }
    if (t.name === "Dictionary") { // Dictionary[K, V] の中身の検査はしない（合わない型を入れれば Godot でも止まる）。float だけは、整数を入れると 1.0 に変わるので受けない
      if (t.args.some((a) => this.type(a, s, line).k === "float")) this.err(s, line, "中身が float の Dictionary[…] は対応していない（型なしの Dictionary を使う）");
      return T.DICT;
    }
    if (t.args.length) this.err(s, line, `型 ${t.name}[…] は対応していない`);
    if (Object.hasOwn(TYPE_NAMES, t.name)) return TYPE_NAMES[t.name];
    const parts = t.name.split(".");
    let m = s.find(parts[0]);
    if (m && m.k === "enum") return T.INT;
    let cur = null;
    if (m && m.k === "const") { const ci = this.constInfo(m); if (ci.t.k === "script") cur = ci.t.s; } else if (!m) { const p = this.classPath(parts[0]); if (p) cur = this.load(p, s, line); }
    for (const q of parts.slice(1)) {
      if (!cur) break;
      m = cur.find(q);
      if (m && m.k === "enum") return T.INT;
      cur = m && m.k === "const" && this.constInfo(m).t.k === "script" ? this.constInfo(m).t.s : null;
    }
    if (!cur) this.err(s, line, `型 ${t.name} は対応していない`);
    return INST(cur);
  }

  varType(m) {
    if (m.t) return m.t;
    if (m.busy) this.err(m.s, m.d.line, `${m.d.name} の型が決まらない（たがいに参照している）`);
    if (m.d.type) return (m.t = this.type(m.d.type, m.s, m.d.line));
    if (!m.d.infer) return (m.t = T.VAR);
    m.busy = true;
    const e = this.E(m.d.init, new Ctx(m.s, { isStatic: m.k === "static" }));
    m.busy = false;
    m.t = this.inferred(e.t, m.s, m.d.line, m.d.name);
    return m.t;
  }

  sig(m) {
    if (m.sig) return m.sig;
    const { d, s } = m;
    const c = new Ctx(s, { isStatic: d.isStatic }); // 既定値の式は、前に書いた引数も使える
    const ps = d.params.map((p) => {
      let t = this.type(p.type, s, p.line);
      if (p.infer) t = this.inferred(this.E(p.def, c).t, s, p.line, p.name);
      c.declare(p.name, t, p);
      return { name: p.name, t, opt: p.def !== null };
    });
    m.sig = { ps, min: ps.filter((p) => !p.opt).length, ret: d.ret ? this.type(d.ret, s, d.line) : T.VAR };
    return m.sig;
  }

  /** 定数の型と値。使う順に this.consts へ並べる */
  constInfo(m) {
    if (m.ci) return m.ci;
    const { d, s } = m;
    if (m.busy) this.err(s, d.line, `定数 ${d.name} の定義が輪になっている`);
    m.busy = true;
    const want = d.type ? this.type(d.type, s, d.line) : null;
    let e = this.E(d.init, new Ctx(s, { isStatic: true, konst: true }), want);
    const cn = this.constNode(d.init, s, e, want);
    if (want) e = this.conv(e, want, s, d.line);
    m.busy = false;
    if (e.fx) this.err(s, d.line, `定数 ${d.name} の値が定数でない`);
    if (e.t.k === "script" || (e.lit !== undefined && e.p >= P.UN)) m.ci = { ...e, cheap: true };
    else {
      const n = `${s.js}$${d.name}`;
      this.consts.push([n, e.c, `${s.rel}:${d.line}`]);
      m.ci = mk(n, P.ATOM, e.t, { lit: e.lit, cheap: true, cn });
    }
    return m.ci;
  }

  /** 定数に入れた配列・辞書の直書き（型つきの配列は除く）。中身の型まで分かるように、構文木を持たせておく */
  constNode(init, s, e, want) {
    while (init.k === "group") init = init.e;
    if (want && want.k === "arr" && want.e.k !== "var") return undefined;
    return init.k === "arr" || init.k === "dict" ? { node: init, s } : e.cn;
  }

  /**
   * 定数の表を、書いた時点で決まる鍵で読む。r は実行時に読む式。
   * Godot はここで値まで決めるので、型も中身の型になる（const 表 := [1] なら、var x := 表[0] は int。あとで x *= 1.5 とすると切り捨てる）
   */
  inConst(cn, lit, r, s, line) {
    const c = new Ctx(cn.s, { isStatic: true, konst: true });
    let v = cn.node.k === "arr" ? cn.node.els[typeof lit === "number" ? (lit < 0 ? lit + cn.node.els.length : lit) : -1] : cn.node.ents.find((x) => this.E(x.key, c).lit === lit)?.val;
    if (v === undefined) this.err(s, line, `定数の表に ${JSON.stringify(lit)} が無い`);
    while (v.k === "group") v = v.e;
    if (v.k === "arr" || v.k === "dict") return { ...r, t: v.k === "arr" ? ARR() : T.DICT, cn: { node: v, s: cn.s } };
    const e = this.E(v, c);
    if (e.lit !== undefined && e.lit !== null) return { ...e, cheap: true };
    if (e.t.k === "null") return r;
    return e.t.k === "float" ? this.conv(r, e.t, s, line) : { ...r, t: e.t, cn: e.cn }; // 小数だけは、表の中の持ち方（ちょうど整数なら包んである）から戻す
  }

  /** 「:=」で決まる型。Godot はここで型が決まらないと止まるので、こちらで決まらなければ、読み違えている（黙って進めない） */
  inferred(t, s, line, name) {
    if (["var", "null", "void"].includes(t.k)) this.err(s, line, `${name} := の型が決まらない（型を書く）`);
    return t;
  }

  /** e を型 to の所へ入れる形にする */
  conv(e, to, s, line) {
    const f = e.t;
    if (to.k === "var") {
      if (f.k === "float") {
        if (e.lit !== undefined) {
          if (!Number.isInteger(e.lit)) return { ...e, t: T.VAR };
          return mk(this.floatConst(e.lit), P.ATOM, T.VAR, { cheap: true });
        }
        return mk(`$F(${arg(e)})`, P.CALL, T.VAR, { fx: e.fx });
      }
      if (f.k === "void") this.err(s, line, "値を返さない関数の答えを使っている");
      return e;
    }
    const bad = () => this.err(s, line, `${typeName(f)} を ${typeName(to)} の所へ入れられない`);
    const chk = (kind) => (this.checked ? mk(`$ckT(${arg(e)}, ${str(kind)}, ${str(`${s.rel}:${line}`)})`, P.CALL, to, { fx: e.fx }) : { ...e, t: to });
    switch (to.k) {
      case "int":
        if (f.k === "int") return e;
        if (f.k === "float") return e.lit !== undefined && Math.abs(e.lit) < 2 ** 53 ? num(Math.trunc(e.lit) + 0, T.INT) : mk(`$f2i(${arg(e)})`, P.CALL, T.INT, { fx: e.fx });
        if (f.k === "bool") return mk(`${w(e, P.OR)} ? 1 : 0`, P.COND, T.INT, { fx: e.fx });
        if (f.k === "var") return mk(`$toI(${arg(e)})`, P.CALL, T.INT, { fx: e.fx });
        return bad();
      case "float":
        if (f.k === "float") return e;
        if (f.k === "int") return { ...e, t: T.FLOAT };
        if (f.k === "bool") return mk(`${w(e, P.OR)} ? 1 : 0`, P.COND, T.FLOAT, { fx: e.fx });
        if (f.k === "var") return mk(`$toF(${arg(e)})`, P.CALL, T.FLOAT, { fx: e.fx });
        return bad();
      case "bool":
        if (f.k === "bool") return e;
        if (isNum(f)) return mk(`${w(e, P.REL)} !== 0`, P.EQ, T.BOOL, { fx: e.fx });
        if (f.k === "var") return mk(`$bool(${arg(e)})`, P.CALL, T.BOOL, { fx: e.fx });
        return bad();
      case "str":
        if (f.k === "str") return e;
        if (f.k === "var") return chk("String");
        return bad();
      case "dict":
        if (f.k === "dict") return e;
        if (f.k === "var") return chk("Dictionary");
        return bad();
      case "arr":
        if (f.k === "arr") {
          if (to.e.k !== "var" && f.e.k === "var" && !e.typedLit) return this.checked ? mk(`$ckArr(${arg(e)}, ${str(to.e.k)}, ${str(`${s.rel}:${line}`)})`, P.CALL, to, { fx: e.fx }) : { ...e, t: to };
          return { ...e, t: to };
        }
        if (f.k === "pack") return mk(`Array.from(${arg(e)})`, P.CALL, to, { fx: e.fx });
        if (f.k === "var") return chk("Array");
        return bad();
      case "pack":
        if (same(f, to)) return e;
        if (f.k === "arr") return mk(`$toPacked(${to.n}, ${arg(e)})`, P.CALL, to, { fx: e.fx });
        if (f.k === "var") return chk("Packed");
        return bad();
      case "call":
        if (f.k === "call") return e;
        if (f.k === "var") return chk("Callable");
        return bad();
      case "color": case "native":
        if (same(f, to) || f.k === "var" || (f.k === "null" && to.k === "native")) return { ...e, t: to };
        return bad();
      case "inst":
        if (f.k === "inst") {
          for (let x = f.s; x; x = x.base) if (x === to.s) return e;
          for (let x = to.s; x; x = x.base) if (x === f.s) return { ...e, t: to };
          return bad();
        }
        if (f.k === "null" || f.k === "var" || f.k === "obj") return f.k === "null" ? e : { ...e, t: to };
        return bad();
      case "obj":
        if (["inst", "script", "anyscript", "obj", "null", "native", "var"].includes(f.k)) return e;
        return bad();
      case "anyscript":
        if (["script", "anyscript", "null", "var", "obj"].includes(f.k)) return e.t.k === "var" ? { ...e, t: to } : e;
        return bad();
      case "void": return e;
    }
    return bad();
  }

  /** 型 from の値を、型 to の所へ入れられるか */
  fits(from, to, s, line) {
    try { this.conv(mk("x", P.ATOM, from), to, s, line); return true; } catch (e) { if (e instanceof GdError) return false; throw e; }
  }

  floatConst(v) {
    const c = num(v, T.FLOAT).c;
    const n = `$fc_${c.replace("-", "m").replace(/[^0-9a-zA-Z]/g, "_")}`;
    if (!this.fcs) this.fcs = new Set();
    if (!this.fcs.has(n)) { this.fcs.add(n); this.consts.unshift([n, `$F(${c})`, ""]); }
    return n;
  }

  /** 辞書が空か。static var の辞書（札の一覧など、大きくなる）は、前に見つけた鍵がまだあるかを先に見る */
  emptyDict(d) {
    if (d.stat === undefined || d.stat !== d.c) return mk(`$dempty(${arg(d)})`, P.CALL, T.BOOL, { fx: d.fx });
    const h = `${d.c}$h`;
    if (!this.hints) this.hints = new Set();
    if (!this.hints.has(h)) { this.hints.add(h); this.consts.push([h, '{ k: "\\0" }', "", true]); }
    return mk(`${d.c}[${h}.k] === undefined && $dempty1(${d.c}, ${h})`, P.AND, T.BOOL);
  }

  /** 条件としての真偽 */
  truth(e, s, line) {
    const x = { fx: e.fx };
    switch (e.t.k) {
      case "bool": return e;
      case "int": case "float": return mk(`${w(e, P.REL)} !== 0`, P.EQ, T.BOOL, x);
      case "str": return mk(`${w(e, P.REL)} !== ""`, P.EQ, T.BOOL, x);
      case "arr": case "pack": return mk(`${w(e, P.CALL)}.length !== 0`, P.EQ, T.BOOL, x);
      case "dict": return mk(`!${w(this.emptyDict(e), P.UN)}`, P.UN, T.BOOL, x);
      case "null": return mk("false", P.ATOM, T.BOOL, x);
      case "var": return mk(`$t(${arg(e)})`, P.CALL, T.BOOL, x);
      case "void": return this.err(s, line, "値を返さない関数の答えを条件に使っている");
      case "color": return this.err(s, line, "Color を条件に使っている");
      default: return mk(`${w(e, P.REL)} !== null`, P.EQ, T.BOOL, x);
    }
  }

  // ================================================================ 変数の下調べ

  /** 関数の中の変数が、あとで代入し直されるか・内包の func に捕まるか */
  locals(fn, s) {
    const run = (f, outer) => {
      const scopes = [new Map()];
      const find = (n) => {
        for (let i = scopes.length - 1; i >= 0; i--) if (scopes[i].has(n)) return { d: scopes[i].get(n), own: true };
        const o = outer ? outer(n) : null;
        return o ? { d: o.d, own: false } : null;
      };
      const def = (n, d) => { d.assigned = 0; d.captured = false; scopes[scopes.length - 1].set(n, d); };
      for (const p of f.params) def(p.name, p);
      const ex = (n) => {
        if (n === null || typeof n !== "object") return;
        if (Array.isArray(n)) { for (const x of n) ex(x); return; }
        if (n.k === "id") { const v = find(n.name); if (v && !v.own) v.d.captured = true; return; }
        if (n.k === "lambda") { run(n, find); return; }
        for (const k in n) if (k !== "line" && k !== "type") ex(n[k]);
      };
      const block = (b) => { scopes.push(new Map()); for (const x of b) st(x); scopes.pop(); };
      const st = (n) => {
        switch (n.k) {
          case "var": ex(n.init); def(n.name, n); break;
          case "asgn": {
            if (n.a.k === "id") {
              const v = find(n.a.name);
              if (v) { if (!v.own) this.err(s, n.line, `内包の func の中で、外の変数 ${n.a.name} に代入している（Godot では外に効かない）`); v.d.assigned++; }
            } else ex(n.a);
            ex(n.b);
            break;
          }
          case "expr": ex(n.e); break;
          case "return": ex(n.e); break;
          case "if": ex(n.c); block(n.then); if (n.els) block(n.els); break;
          case "while": ex(n.c); block(n.body); break;
          case "for": ex(n.it); scopes.push(new Map()); def(n.v, n); for (const x of n.body) st(x); scopes.pop(); break;
          case "match":
            ex(n.e);
            for (const a of n.arms) {
              scopes.push(new Map());
              const pat = (p) => {
                if (p === null) return;
                if (p.k === "bind") def(p.name, p); else if (p.k === "pexpr") ex(p.e); else if (p.k === "parr") p.items.forEach(pat); else if (p.k === "pdict") for (const x of p.items) { ex(x.key); pat(x.pat); }
              };
              a.pats.forEach(pat);
              ex(a.guard);
              for (const x of a.body) st(x);
              scopes.pop();
            }
            break;
          case "assert": ex(n.args); break;
        }
      };
      for (const p of f.params) ex(p.def);
      for (const x of f.body) st(x);
    };
    run(fn, null);
  }

  // ================================================================ 式

  /**
   * @param n 構文木 @param {Ctx} ctx @param want 入れる先の型（分かっていれば。変換を枝の中へ押しこむ）
   */
  E(n, ctx, want = null) {
    const s = ctx.s;
    switch (n.k) {
      case "int": {
        if (n.v > 9007199254740991n || n.v < -9007199254740991n) {
          this.note(s, n.line, `${n.v} は 2^53 を超える整数。大小を比べるだけなら正しい`);
        }
        return num(n.v, T.INT);
      }
      case "float": return num(n.v, T.FLOAT);
      case "str":
        if (n.sname) this.err(s, n.line, `StringName の直書き（&"${n.v}"）は対応していない。ふつうの文字列で書く（typeof と is String の答えが変わるため）`);
        return mk(str(n.v), P.ATOM, T.STR, { lit: n.v, cheap: true });
      case "bool": return mk(n.v ? "true" : "false", P.ATOM, T.BOOL, { lit: n.v, cheap: true });
      case "null": return mk("null", P.ATOM, T.NULL, { lit: null, cheap: true });
      case "mconst": {
        const v = { PI: Math.PI, TAU: Math.PI * 2, INF: Infinity, NAN: NaN }[n.name];
        return mk(String(v), P.ATOM, T.FLOAT, { lit: Number.isNaN(v) ? undefined : v, cheap: true });
      }
      case "group": return this.E(n.e, ctx, want);
      case "self":
        if (ctx.isStatic) this.err(s, n.line, "static の中で self を使っている");
        return mk("this", P.ATOM, INST(s), { cheap: true });
      case "id": return this.ident(n, ctx);
      case "un": return this.unary(n, ctx);
      case "bin": return this.binary(n, ctx);
      case "tern": return this.ternary(n, ctx, want);
      case "attr": return this.attr(n, ctx);
      case "idx": return this.index(n, ctx);
      case "call": return this.call(n, ctx);
      case "supercall": return this.superCall(n, ctx);
      case "arr": return this.array(n, ctx, want);
      case "dict": return this.dict(n, ctx);
      case "lambda": return this.lambda(n, ctx);
      case "preload": { const p = this.load(this.resolve(s, n.path), s, n.line); return mk(`${p.js}$S`, P.ATOM, SCR(p), { cheap: true }); }
      case "as": return this.cast(n, ctx);
      case "is": return this.isTest(n, ctx);
      case "done": return n.e; // もう計算して、一時変数に入れてある引数
    }
    return this.err(s, n.line, `式 ${n.k} は対応していない`);
  }

  /** 順番に評価する式の並び。Godot は「裸のメンバー変数」を使う瞬間に読むので、
   *  後ろの式が関数を呼ぶなら、メンバー以外を先に一時変数へ入れてから組み立てる。 */
  seq(es, ctx) {
    let hit = false;
    for (let i = 0; i < es.length && !hit; i++) if (es[i].mem) for (let j = i + 1; j < es.length; j++) if (es[j].fx) { hit = true; break; }
    if (!hit || this.breaks.has("order")) return { pre: "", es };
    this.reorders++;
    let pre = "";
    const out = es.map((e) => {
      if (e.mem || e.cheap) return e;
      const t = ctx.tmp();
      pre += `${t} = ${arg(e)}, `;
      return { ...e, c: t, p: P.ATOM };
    });
    return { pre, es: out };
  }
  wrap(pre, e) { return pre === "" ? e : { ...e, c: `(${pre}${arg(e)})`, p: P.ATOM }; }

  ident(n, ctx) {
    const s = ctx.s;
    const v = ctx.local(n.name);
    if (v) return v.alias ? { ...v.alias } : mk(v.js, P.ATOM, v.t, { cheap: true, cn: v.cn });
    const m = s.find(n.name);
    if (m) return this.memberRef(m, ctx, n, null);
    if (Object.hasOwn(TYPE_CONSTS, n.name)) return mk(String(TYPE_CONSTS[n.name]), P.ATOM, T.INT, { lit: TYPE_CONSTS[n.name], cheap: true });
    const p = this.classPath(n.name);
    if (p) { const c = this.load(p, s, n.line); return mk(`${c.js}$S`, P.ATOM, SCR(c), { cheap: true }); }
    return this.err(s, n.line, `知らない名前「${n.name}」`);
  }

  /** クラスの中身を指す式。recv は「実体.名前」の実体の JS（自分なら null） */
  memberRef(m, ctx, n, recv) {
    const s = ctx.s;
    switch (m.k) {
      case "const": return { ...this.constInfo(m) };
      case "enumv": return mk(String(m.v), P.ATOM, T.INT, { lit: m.v, cheap: true });
      case "enum": return mk(`{ ${Object.entries(m.vals).map(([k, v]) => `${str(mangle(k))}: ${v}`).join(", ")} }`, P.ATOM, T.DICT, { en: m });
      case "static": return mk(`${m.s.js}$${m.d.name}`, P.ATOM, this.varType(m), { stat: `${m.s.js}$${m.d.name}` });
      case "var":
        if (recv === null && ctx.isStatic) this.err(s, n.line, `static の中でメンバー変数 ${m.d.name} を使っている`);
        return mk(`${recv ?? "this"}.${m.d.name}`, P.CALL, this.varType(m), { mem: recv === null });
      case "func": return this.funcRef(m, ctx, n, recv);
    }
    return this.err(s, n.line, `「${n.name}」は値として使えない`);
  }

  /** Variant で受け渡しする形へ包む必要があるか */
  needWrap(sig) { return sig.ret.k === "float" || sig.ps.some((p) => ["int", "float", "bool"].includes(p.t.k)); }

  /** 関数を値（Callable）として使う */
  funcRef(m, ctx, n, recv) {
    const sig = this.sig(m);
    if (m.d.isStatic) {
      const f = `${m.s.js}$${m.d.name}`;
      if (!this.needWrap(sig)) return mk(f, P.ATOM, T.CALL, { cheap: true });
      const c = `${f}$c`;
      if (!this.cbs.has(c)) this.cbs.set(c, `var ${c} = ${this.adaptor(m, (a) => `${f}(${a})`)};`);
      return mk(c, P.ATOM, T.CALL, { cheap: true });
    }
    if (recv === null && ctx.isStatic) this.err(ctx.s, n.line, `static の中で関数 ${m.d.name} を値として使っている`);
    if (recv !== null && recv !== "this") this.err(ctx.s, n.line, "ほかの実体の関数を値として渡す書き方は対応していない（内包の func で包む）");
    return mk(this.adaptor(m, (a) => `this.${m.d.name}(${a})`), P.ASSIGN, T.CALL);
  }

  /** Variant の引数を受けて型を合わせ、答えを Variant で返す関数の JS */
  adaptor(m, call) {
    const sig = this.sig(m);
    const ps = sig.ps.map((p, i) => `a${i}`);
    const as = sig.ps.map((p, i) => {
      const x = this.conv(mk(`a${i}`, P.ATOM, T.VAR), p.t, m.s, m.d.line);
      return p.opt && x.c !== `a${i}` ? `a${i} === undefined ? undefined : ${x.c}` : x.c;
    });
    let body = call(as.join(", "));
    if (sig.ret.k === "float") body = `$F(${body})`;
    if (sig.ret.k === "void") body = `{ ${body}; return null; }`;
    return `(${ps.join(", ")}) => ${body}`;
  }

  unary(n, ctx) {
    const s = ctx.s;
    const a = this.E(n.a, ctx);
    const x = { fx: a.fx };
    switch (n.op) {
      case "not": { const b = this.truth(a, s, n.line); return mk(`!${w(b, P.UN)}`, P.UN, T.BOOL, x); }
      case "pos":
        if (!isNum(a.t) && a.t.k !== "var") this.err(s, n.line, `「+」が使えない型 ${typeName(a.t)}`);
        return a;
      case "neg":
        // 「--x」と続けて書くと JS では引き算になるので、もう一度の「-」は括弧で包む
        if (a.lit !== undefined && isNum(a.t) && !(a.t.k === "int" && !Number.isSafeInteger(a.lit))) return num(a.t.k === "int" ? 0 - a.lit : -a.lit, a.t);
        if (a.t.k === "int") return mk(`0 - ${w(a, P.MUL)}`, P.ADD, T.INT, x);
        if (a.t.k === "float") return mk(`-${w(a, P.CALL)}`, P.UN, T.FLOAT, x);
        if (a.t.k === "var") return mk(`$neg(${arg(a)})`, P.CALL, T.VAR, x);
        break;
      case "~":
        if (a.t.k === "int") return mk(`$not(${arg(a)})`, P.CALL, T.INT, x);
        if (a.t.k === "var") return mk(`$vnot(${arg(a)})`, P.CALL, T.INT, x);
        break;
    }
    return this.err(s, n.line, `「${n.op}」が使えない型 ${typeName(a.t)}`);
  }

  binary(n, ctx) {
    const s = ctx.s;
    const op = n.op;
    if (op === "and" || op === "or") {
      const a = this.truth(this.E(n.a, ctx), s, n.line);
      const b = this.truth(this.E(n.b, ctx), s, n.line);
      const p = op === "and" ? P.AND : P.OR;
      return mk(`${w(a, p)} ${op === "and" ? "&&" : "||"} ${w(b, p + 1)}`, p, T.BOOL, { fx: a.fx || b.fx });
    }
    if (op === "in") return this.inTest(n, ctx);
    if (op === "%" ) {
      const f = this.E(n.a, ctx);
      if (f.t.k === "str") return this.format(f, n, ctx);
    }
    if (op === "&") { const m = this.masked(n, ctx); if (m) return m; }
    const { pre, es: [a, b] } = this.seq([this.E(n.a, ctx), this.E(n.b, ctx)], ctx);
    return this.wrap(pre, this.op(op, a, b, s, n.line));
  }

  op(op, a, b, s, line) {
    const A = a.t.k; const B = b.t.k;
    const x = { fx: a.fx || b.fx };
    const bad = () => this.err(s, line, `「${op}」が使えない型の組（${typeName(a.t)} と ${typeName(b.t)}）`);
    const num2 = isNum(a.t) && isNum(b.t);
    switch (op) {
      case "==": case "!=": {
        const neg = op === "!=";
        const eq = (l, r) => mk(`${w(l, P.REL)} ${neg ? "!==" : "==="} ${w(r, P.REL)}`, P.EQ, T.BOOL, x);
        const call = (c) => mk(neg ? `!${c}` : c, neg ? P.UN : P.CALL, T.BOOL, x);
        if (A === "null" || B === "null") return eq(a, b);
        if (num2 || (A === B && ["bool", "str", "call", "inst", "obj", "script", "anyscript", "native"].includes(A))) return eq(a, b);
        if ((A === "var" && ["str", "bool", "call", "inst", "script"].includes(B)) || (B === "var" && ["str", "bool", "call", "inst", "script"].includes(A))) return eq(a, b);
        if (A === "var" && isNum(b.t)) return call(`$eqn(${arg(a)}, ${arg(b)})`);
        if (B === "var" && isNum(a.t)) return call(`$eqn(${arg(b)}, ${arg(a)})`);
        if (A === "var" || B === "var") return call(`$eq(${arg(a)}, ${arg(b)})`);
        if ((A === "arr" && B === "arr") || (A === "dict" && B === "dict") || (A === "pack" && same(a.t, b.t)) || (A === "color" && B === "color")) return call(`$same(${arg(a)}, ${arg(b)})`);
        if ((A === "obj" || A === "inst" || A === "anyscript" || A === "script") && (B === "obj" || B === "inst" || B === "anyscript" || B === "script")) return eq(a, b);
        return bad();
      }
      case "<": case ">": case "<=": case ">=": {
        if (num2) return mk(`${w(a, P.SHIFT)} ${op} ${w(b, P.SHIFT)}`, P.REL, T.BOOL, x);
        if (A === "var" && isNum(b.t)) return mk(`$N(${arg(a)}) ${op} ${w(b, P.SHIFT)}`, P.REL, T.BOOL, x);
        if (B === "var" && isNum(a.t)) return mk(`${w(a, P.SHIFT)} ${op} $N(${arg(b)})`, P.REL, T.BOOL, x);
        if (A === "var" || B === "var" || (A === "str" && B === "str") || (A === "arr" && B === "arr")) return mk(`${{ "<": "$lt", ">": "$gt", "<=": "$le", ">=": "$ge" }[op]}(${arg(this.conv(a, T.VAR, s, line))}, ${arg(this.conv(b, T.VAR, s, line))})`, P.CALL, T.BOOL, x);
        return bad();
      }
      case "+":
        if (A === "int" && B === "int") return this.safe(mk(`${w(a, P.ADD)} + ${w(b, P.MUL)}`, P.ADD, T.INT, x));
        if (A === "str" && B === "str") return mk(`${w(a, P.ADD)} + ${w(b, P.MUL)}`, P.ADD, T.STR, x);
        if ((A === "str" && B === "var") || (A === "var" && B === "str")) return mk(A === "str" ? `${w(a, P.ADD)} + $S(${arg(b)})` : `$S(${arg(a)}) + ${w(b, P.MUL)}`, P.ADD, T.STR, x);
        if (A === "arr" && (B === "arr" || B === "var")) return mk(`${w(a, P.CALL)}.concat(${B === "var" ? `$nA(${arg(b)}, "+")` : arg(b)})`, P.CALL, same(a.t, b.t) ? a.t : ARR(), x);
        if (A === "var" && B === "arr") return mk(`$nA(${arg(a)}, "+").concat(${arg(b)})`, P.CALL, ARR(), x);
        if (A === "pack" && same(a.t, b.t)) return mk(`${w(a, P.CALL)}.concat(${arg(b)})`, P.CALL, a.t, x);
        return this.arith(op, a, b, P.ADD, "$add", bad, x, s, line);
      case "-":
        if (A === "int" && B === "int") return this.safe(mk(`${w(a, P.ADD)} - ${w(b, P.MUL)}`, P.ADD, T.INT, x));
        return this.arith(op, a, b, P.ADD, "$sub", bad, x, s, line);
      case "*":
        if (A === "int" && B === "int") return mk(this.breaks.has("mul") ? `Math.imul(${arg(a)}, ${arg(b)})` : `$imul(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, x);
        return this.arith(op, a, b, P.MUL, "$mul", bad, x, s, line);
      case "/":
        if (A === "int" && B === "int") return this.breaks.has("div") ? mk(`${w(a, P.MUL)} / ${w(b, P.POW)}`, P.MUL, T.INT, x) : mk(`$idiv(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, x);
        return this.arith(op, a, b, P.MUL, "$div", bad, x, s, line);
      case "%":
        if (A === "int" && B === "int") return mk(`$imod(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, x);
        if (A === "var" || B === "var") return mk(`$mod(${arg(this.conv(a, T.VAR, s, line))}, ${arg(this.conv(b, T.VAR, s, line))})`, P.CALL, T.VAR, x);
        return bad();
      case "**":
        if (A === "int" && B === "int") return mk(`$ipow(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, x);
        if (num2) { this.note(s, line, "** は末尾の1桁が Godot とずれることがある"); return mk(`Math.pow(${arg(a)}, ${arg(b)})`, P.CALL, T.FLOAT, x); }
        if (A === "var" || B === "var") return mk(`$pow(${arg(this.conv(a, T.VAR, s, line))}, ${arg(this.conv(b, T.VAR, s, line))})`, P.CALL, T.VAR, x);
        return bad();
      case "&": case "|": case "^": case "<<": case ">>": {
        if (A === "int" && B === "int") return mk(`${{ "&": "$and", "|": "$or", "^": "$xor", "<<": "$shl", ">>": "$shr" }[op]}(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, x);
        if ((A === "int" || A === "var") && (B === "int" || B === "var")) return mk(`${{ "&": "$vand", "|": "$vor", "^": "$vxor", "<<": "$vshl", ">>": "$vshr" }[op]}(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, x);
        return bad();
      }
    }
    return this.err(s, line, `演算子「${op}」は対応していない`);
  }

  /** 検査つきの変換では、整数の和・差が 2^53 を超えていないかも見る */
  safe(e) { return this.checked ? mk(`$big(${e.c})`, P.CALL, e.t, { fx: e.fx }) : e; }

  arith(op, a, b, p, dyn, bad, x, s, line) {
    const A = a.t.k; const B = b.t.k;
    const right = op === "+" || op === "*" ? p : p + 1;
    if (isNum(a.t) && isNum(b.t)) return mk(`${w(a, p)} ${op} ${w(b, op === "*" || op === "+" ? p + 1 : right)}`, p, T.FLOAT, x);
    // float と Variant なら、答えは必ず float（数でなければ止まる）
    if (A === "float" && B === "var") return mk(`${w(a, p)} ${op} $N(${arg(b)})`, p, T.FLOAT, x);
    if (A === "var" && B === "float") return mk(`$N(${arg(a)}) ${op} ${w(b, p + 1)}`, p, T.FLOAT, x);
    if ((A === "var" || isNum(a.t)) && (B === "var" || isNum(b.t))) return mk(`${dyn}(${arg(this.conv(a, T.VAR, s, line))}, ${arg(this.conv(b, T.VAR, s, line))})`, P.CALL, T.VAR, x);
    return bad();
  }

  /** （積や和）& 定数：Godot は 64bit で計算して下位だけ残す。下位 32bit だけを 32bit の計算で作れば同じ */
  masked(n, ctx) {
    const lit = (x) => { while (x.k === "group") x = x.e; const e = x.k === "int" ? this.E(x, ctx) : x.k === "id" || x.k === "attr" ? this.E(x, ctx) : null; return e && e.t.k === "int" ? e.lit : undefined; };
    let k = lit(n.b);
    let other = n.a;
    if (k === undefined) { k = lit(n.a); other = n.b; }
    if (k === undefined || k < 0 || k > 0xffffffff) return null;
    let o = other;
    while (o.k === "group") o = o.e;
    if (!(o.k === "bin" && ["*", "+", "-", "^", "|", "&", "<<"].includes(o.op))) return null;
    if (this.E(o, ctx).t.k !== "int") return null;
    const c = this.low32(o, ctx);
    if (c === null) return null;
    return k <= 0x7fffffff ? mk(`${w(c, P.BAND)} & ${k}`, P.BAND, T.INT, { fx: c.fx }) : mk(`(${w(c, P.BAND)} & ${k | 0}) >>> 0`, P.SHIFT, T.INT, { fx: c.fx });
  }

  /** 値の下位 32bit（符号つき）を作る式。メンバーを読む順が関数の呼び出しで変わる式なら null（ふつうの計算にまかせる） */
  low32(n, ctx) {
    while (n.k === "group") n = n.e;
    if (n.k === "bin") {
      const two = ["*", "+", "-", "&", "|", "^"].includes(n.op);
      const a = two || n.op === "<<" ? this.low32(n.a, ctx) : undefined;
      const b = two ? this.low32(n.b, ctx) : undefined;
      if (a === null || b === null || (a?.mem && b?.fx && !this.breaks.has("order"))) return null;
      switch (n.op) {
        case "*": { if (this.breaks.has("rng")) return mk(`${w(a, P.MUL)} * ${w(b, P.POW)} | 0`, P.BOR, T.INT, { fx: a.fx || b.fx }); return mk(`Math.imul(${arg(a)}, ${arg(b)})`, P.CALL, T.INT, { fx: a.fx || b.fx }); }
        case "+": case "-": { return mk(`${w(a, P.ADD)} ${n.op} ${w(b, P.MUL)} | 0`, P.BOR, T.INT, { fx: a.fx || b.fx }); }
        case "&": case "|": case "^": {
          const p = { "&": P.BAND, "|": P.BOR, "^": P.BXOR }[n.op];
          return mk(`${w(a, p)} ${n.op} ${w(b, p + 1)}`, p, T.INT, { fx: a.fx || b.fx });
        }
        case "<<": {
          const by = this.E(n.b, ctx).lit;
          if (by !== undefined && by >= 0) return by > 31 ? mk("0", P.ATOM, T.INT) : mk(`${w(a, P.SHIFT)} << ${by}`, P.SHIFT, T.INT, { fx: a.fx });
        }
      }
    }
    const e = this.E(n, ctx);
    if (e.t.k !== "int") this.err(ctx.s, n.line, `ビットの計算の中身が int でない（${typeName(e.t)}）`);
    if (e.lit !== undefined) return mk(String(e.lit | 0), e.lit < 0 ? P.UN : P.ATOM, T.INT, { cheap: true });
    return mk(`${w(e, P.BOR)} | 0`, P.BOR, T.INT, { fx: e.fx, mem: e.mem });
  }

  inTest(n, ctx) {
    const s = ctx.s;
    let r = n.b;
    while (r.k === "group") r = r.e;
    const a0 = this.E(n.a, ctx);
    // 直書きの並びなら、配列を作らずに1つずつ比べる
    if (r.k === "arr" && r.els.length > 0 && r.els.length <= 12) {
      const es = r.els.map((e) => this.E(e, ctx));
      if (es.every((e) => e.lit !== undefined && (e.t.k === "str" || e.t.k === "int" || e.t.k === "bool") && Math.abs(typeof e.lit === "number" ? e.lit : 0) < 2 ** 53)) {
        const a = this.conv(a0, T.VAR, s, n.line);
        let v = a.c;
        let pre = "";
        if (!a.cheap && !(a.mem && !a.fx) && es.length > 1) { v = ctx.konst ? null : ctx.tmp(); if (v) pre = `(${v} = ${arg(a)})`; }
        if (v !== null) {
          const first = pre === "" ? w(a, P.REL) : pre;
          return mk(es.map((e, i) => `${i === 0 ? first : v} === ${w(e, P.REL)}`).join(" || "), es.length > 1 ? P.OR : P.EQ, T.BOOL, { fx: a.fx });
        }
      }
    }
    const { pre: pre0, es: [a1, b] } = this.seq([a0, this.E(n.b, ctx)], ctx);
    const x = { fx: a1.fx || b.fx };
    let a = a1;
    let pre = pre0;
    if (b.t.k !== "var" && !a.cheap && !a.mem && (b.fx || (a.fx && !b.cheap))) { // JS では右を先に書くので、左を先に計算しておく
      const t = ctx.tmp();
      pre += `${t} = ${arg(a)}, `;
      a = { ...a, c: t, p: P.ATOM };
    }
    const va = () => arg(this.conv(a, T.VAR, s, n.line));
    let e;
    if (b.t.k === "arr" || b.t.k === "pack") e = mk(`$ahas(${arg(b)}, ${va()})`, P.CALL, T.BOOL, x);
    else if (b.t.k === "dict") { const k = this.key(a, s, n.line); e = this.hasKey(b, k, x); } else if (b.t.k === "str") {
      if (a.t.k !== "str" && a.t.k !== "var") this.err(s, n.line, "文字列の in の左が文字列でない");
      e = a.lit ? mk(`${w(b, P.CALL)}.includes(${arg(a)})`, P.CALL, T.BOOL, x) : mk(`$shas(${arg(b)}, ${a.t.k === "str" ? arg(a) : `$S(${arg(a)})`})`, P.CALL, T.BOOL, x);
    } else if (b.t.k === "var") e = mk(`$in(${va()}, ${arg(b)})`, P.CALL, T.BOOL, x);
    else this.err(s, n.line, `in の右に置けない型 ${typeName(b.t)}`);
    return this.wrap(pre, e);
  }

  /** 辞書の鍵。lit（書いた時点で決まる文字列）か、鍵を作る JS */
  key(e, s, line) {
    if (e.lit !== undefined && e.t.k === "str") return { lit: mangle(e.lit), c: str(mangle(e.lit)) };
    if (e.lit !== undefined && e.t.k === "int") return this.breaks.has("intkey") ? { lit: String(e.lit), c: str(String(e.lit)) } : { lit: `#${e.lit}`, c: str(`#${e.lit}`) };
    if (e.t.k === "str") return { c: `$ks(${arg(e)})` };
    if (e.t.k === "int") return { c: this.breaks.has("intkey") ? `String(${arg(e)})` : `$ki(${arg(e)})` };
    if (e.t.k === "var") return { c: `$k(${arg(e)})` };
    return this.err(s, line, `辞書の鍵に ${typeName(e.t)} は対応していない（整数と文字列だけ）`);
  }
  /** 鍵で読む JS。lit なら、その場所専用の読み出しになる（V8 が速くできる） */
  dget(base, k) { return k.lit !== undefined && !PROTO.has(k.lit) ? (IDENT.test(k.lit) ? `${base}.${k.lit}` : `${base}[${k.c}]`) : null; }
  hasKey(d, k, x) {
    const g = this.dget(w(d, P.CALL), k);
    if (g !== null) return mk(`${g} !== undefined`, P.EQ, T.BOOL, x);
    return mk(`$dhas(${arg(d)}, ${k.c})`, P.CALL, T.BOOL, x);
  }

  common(a, b) {
    if (same(a, b)) return a;
    if (a.k === "arr" && b.k === "arr") return ARR();
    const o = ["inst", "obj", "script", "anyscript"];
    if (o.includes(a.k) && o.includes(b.k)) return T.OBJ;
    return T.VAR;
  }

  ternary(n, ctx, want) {
    const s = ctx.s;
    const c = this.truth(this.E(n.c, ctx), s, n.line);
    let a = this.E(n.a, ctx, want);
    let b = this.E(n.b, ctx, want);
    const t = want && want.k !== "var" ? want : this.common(a.t, b.t);
    a = this.conv(a, t, s, n.line);
    b = this.conv(b, t, s, n.line);
    return mk(`${w(c, P.OR)} ? ${w(a, P.COND)} : ${w(b, P.COND)}`, P.COND, t, { fx: a.fx || b.fx || c.fx });
  }

  attr(n, ctx) {
    const s = ctx.s;
    if (n.a.k === "id" && !ctx.local(n.a.name) && !s.find(n.a.name) && Object.hasOwn(CLASSES, n.a.name)) this.err(s, n.line, `${n.a.name}.${n.name} は対応していない`);
    const a = this.E(n.a, ctx);
    const at = `${s.rel}:${n.line}`;
    switch (a.t.k) {
      case "script": {
        const m = a.t.s.find(n.name);
        if (!m) this.err(s, n.line, `${a.t.s.rel} に「${n.name}」が無い`);
        if (m.k === "var") this.err(s, n.line, `${n.name} は実体の変数（スクリプトからは読めない）`);
        return this.memberRef(m, ctx, n, a.c);
      }
      case "inst": {
        const m = a.t.s.find(n.name);
        if (!m) this.err(s, n.line, `${a.t.s.rel} に「${n.name}」が無い`);
        const r = this.memberRef(m, ctx, n, w(a, P.CALL));
        if (a.c === "this" && m.k === "var") r.mem = true;
        r.fx = r.fx || a.fx;
        return r;
      }
      case "color": if (["r", "g", "b", "a"].includes(n.name)) return mk(`${w(a, P.CALL)}.${n.name}`, P.CALL, T.FLOAT, { fx: a.fx }); break;
      case "native": { const t = NATIVE[a.t.n].props[n.name]; if (t) return mk(`${w(a, P.CALL)}.${n.name}`, P.CALL, t, { fx: a.fx }); break; }
      case "dict": case "var": case "obj": case "anyscript": {
        if (a.en && Object.hasOwn(a.en.vals, n.name)) return mk(String(a.en.vals[n.name]), P.ATOM, T.INT, { lit: a.en.vals[n.name], cheap: true });
        const b = w(a, P.CALL);
        let c = PROTO.has(n.name) ? `$dk(${arg(a)}, ${str(mangle(n.name))})` : prop(b, n.name);
        if (a.t.k !== "dict" && this.floatVars.has(n.name)) c = `$gmf(${arg(a)}, ${str(n.name)})`;
        if (this.checked) c = `$ck(${c}, ${str(at)})`;
        const r = mk(c, P.CALL, T.VAR, { fx: a.fx });
        return a.cn ? this.inConst(a.cn, n.name, r, s, n.line) : r;
      }
    }
    return this.err(s, n.line, `${typeName(a.t)} の「.${n.name}」は対応していない`);
  }

  index(n, ctx) {
    const s = ctx.s;
    const { pre, es: [a, i] } = this.seq([this.E(n.a, ctx), this.E(n.i, ctx)], ctx);
    return this.wrap(pre, this.at(a, i, s, n.line));
  }

  /** a[i] を読む */
  at(a, i, s, line) {
    if (a.cn && i.lit !== undefined) return this.inConst(a.cn, i.lit, this.at({ ...a, cn: undefined }, i, s, line), s, line);
    const x = { fx: a.fx || i.fx };
    switch (a.t.k) {
      case "arr": case "pack": {
        const ii = this.conv(i, T.INT, s, line);
        return mk(`$at(${arg(a)}, ${arg(ii)})`, P.CALL, a.t.e, x);
      }
      case "str": return mk(`$sat(${arg(a)}, ${arg(this.conv(i, T.INT, s, line))})`, P.CALL, T.STR, x);
      case "dict": case "var": {
        if (a.t.k === "var" && i.t.k !== "str") {
          if (i.t.k === "int") return mk(`$idxi(${arg(a)}, ${arg(i)})`, P.CALL, T.VAR, x);
          return mk(`$idx(${arg(a)}, ${arg(this.conv(i, T.VAR, s, line))})`, P.CALL, T.VAR, x);
        }
        const k = this.key(i, s, line);
        const g = this.dget(w(a, P.CALL), k);
        if (g !== null && !(a.t.k === "var" && this.floatVars.has(k.lit))) return mk(this.checked ? `$ck(${g}, ${str(`${s.rel}:${line}`)})` : g, P.CALL, T.VAR, x);
        return mk(`$dk(${arg(a)}, ${k.c})`, P.CALL, T.VAR, x);
      }
    }
    return this.err(s, line, `${typeName(a.t)} の [ ] は対応していない`);
  }

  array(n, ctx, want) {
    const s = ctx.s;
    const et = want && want.k === "arr" ? want.e : T.VAR;
    const { pre, es } = this.seq(n.els.map((e) => this.E(e, ctx)), ctx);
    const cs = es.map((e, i) => arg(this.conv(this.conv(e, et, s, n.els[i].line), et.k === "var" ? T.VAR : et, s, n.els[i].line)));
    return this.wrap(pre, mk(`[${cs.join(", ")}]`, P.ATOM, ARR(et), { fx: es.some((e) => e.fx), typedLit: et.k !== "var" }));
  }

  dict(n, ctx) {
    const s = ctx.s;
    const flat = [];
    for (const { key, val } of n.ents) flat.push(this.E(key, ctx), this.E(val, ctx));
    const { pre, es } = this.seq(flat, ctx);
    const parts = [];
    const seen = new Set();
    for (let i = 0; i < es.length; i += 2) {
      const ln = n.ents[i / 2].line;
      const k = this.key(es[i], s, ln);
      const v = arg(this.conv(es[i + 1], T.VAR, s, ln));
      if (k.lit !== undefined) {
        if (seen.has(k.lit)) this.err(s, ln, `辞書に同じ鍵 ${k.c} が2つある`);
        seen.add(k.lit);
        parts.push(`${IDENT.test(k.lit) ? k.lit : k.c}: ${v}`);
      } else parts.push(`[${k.c}]: ${v}`);
    }
    return this.wrap(pre, mk(parts.length ? `{ ${parts.join(", ")} }` : "{}", P.ATOM, T.DICT, { fx: es.some((e) => e.fx) }));
  }

  lambda(n, ctx) {
    const s = ctx.s;
    const ret = n.ret ? this.type(n.ret, s, n.line) : T.VAR;
    const c2 = new Ctx(s, { isStatic: ctx.isStatic, outer: ctx, fn: n, ret });
    c2.lambda = true;
    const head = [];
    const ps = n.params.map((p) => {
      let t = this.type(p.type, s, p.line);
      let def = "";
      if (p.def) {
        if (uses(p.def, n.params.map((q) => q.name))) this.err(s, p.line, `内包の func の引数 ${p.name} の既定値で、ほかの引数を使っている`);
        const d = this.E(p.def, c2, p.infer ? null : t);
        if (p.infer) t = this.inferred(d.t, s, p.line, p.name);
        def = ` = ${arg(this.conv(this.conv(d, t, s, p.line), T.VAR, s, p.line))}`;
        if (c2.temps.length) this.err(s, p.line, `引数 ${p.name} の既定値の式が複雑すぎる（順番を保つ一時変数が要る）`);
      }
      const v = c2.declare(p.name, t, p);
      const cv = this.conv(mk(v.js, P.ATOM, T.VAR), t, s, p.line);
      if (cv.c !== v.js) head.push(`${v.js} = ${cv.c};`);
      return v.js + def;
    });
    const out = [];
    this.block(n.body, c2, out, 1);
    let code;
    const m = out.length === 1 && head.length === 0 && c2.temps.length === 0 ? /^\s*return (.*); \/\/ \d+$/s.exec(out[0]) : null;
    if (m && !m[1].includes("\n")) code = `(${ps.join(", ")}) => ${m[1].startsWith("{") ? `(${m[1]})` : m[1]}`;
    else {
      const tail = ret.k === "void" || !this.endsWithReturn(n.body) ? ["  return null;"] : [];
      code = `(${ps.join(", ")}) => {\n${c2.temps.length ? `  let ${c2.temps.join(", ")};\n` : ""}${[...head.map((h) => "  " + h), ...out, ...tail].join("\n")}\n}`;
    }
    // 外の変数が、あとで代入し直されるなら、作った時点の値を写す（GDScript の内包の func は値で捕まえる）
    if (c2.copies.size && !this.breaks.has("capture")) {
      const names = [...c2.copies.keys()];
      if (ctx.outer) for (const v of c2.copies.values()) if (v.ctx !== ctx) ctx.local(v.name);
      return mk(`((${names.join(", ")}) => ${code})(${names.join(", ")})`, P.CALL, T.CALL, { still: true });
    }
    return mk(code, P.ASSIGN, T.CALL, { still: true }); // still：いつ計算しても同じ（受け手との順を気にしなくてよい）
  }

  endsWithReturn(body) {
    const x = body[body.length - 1];
    if (!x) return false;
    if (x.k === "return") return true;
    if (x.k === "if") return x.els !== null && this.endsWithReturn(x.then) && this.endsWithReturn(x.els);
    if (x.k === "match") return x.arms.some((a) => a.guard === null && a.pats.some((p) => p.k === "wild" || p.k === "bind")) && x.arms.every((a) => this.endsWithReturn(a.body));
    return false;
  }

  cast(n, ctx) {
    const s = ctx.s;
    const t = this.type(n.type, s, n.line);
    const a = this.E(n.a, ctx);
    if (["int", "float", "bool"].includes(t.k)) return this.castTo(t, a, s, n.line);
    if (t.k === "inst") return mk(`$as(${arg(a)}, ${t.s.js}$S)`, P.CALL, t, { fx: a.fx });
    if (a.t.k === "null" && !["obj", "anyscript", "native"].includes(t.k)) this.err(s, n.line, `null を ${typeName(t)} にはできない`);
    return { ...this.conv(a, t, s, n.line), mem: false };
  }

  /** int(x)・float(x)・bool(x)・String(x) */
  castTo(t, e, s, line) {
    const x = { fx: e.fx };
    const f = e.t.k;
    if (t.k === f) return { ...e, mem: false };
    if (f === "var") return mk(`${{ int: "$int", float: "$flt", bool: "$bool", str: "$S" }[t.k]}(${arg(e)})`, P.CALL, t, x);
    if (f === "str" && t.k === "int") return mk(`$toInt(${arg(e)})`, P.CALL, t, x);
    if (f === "str" && t.k === "float") return mk(`$toFloat(${arg(e)})`, P.CALL, t, x);
    if (t.k === "str" || f === "str") this.err(s, line, `${typeName(t)}(${typeName(e.t)}) は無い（文字列にするなら str()）`);
    return this.conv(e, t, s, line);
  }
  /** 条件つきの式の枝の中へ変換を押しこむ */
  castNode(t, n, ctx) {
    let x = n;
    while (x.k === "group") x = x.e;
    if (x.k === "tern") {
      const c = this.truth(this.E(x.c, ctx), ctx.s, x.line);
      const a = this.castNode(t, x.a, ctx);
      const b = this.castNode(t, x.b, ctx);
      return mk(`${w(c, P.OR)} ? ${w(a, P.COND)} : ${w(b, P.COND)}`, P.COND, t, { fx: a.fx || b.fx || c.fx });
    }
    return this.castTo(t, this.E(x, ctx), ctx.s, n.line);
  }

  isTest(n, ctx) {
    const s = ctx.s;
    const a = this.E(n.a, ctx);
    const name = n.type.name;
    const v = arg(this.conv(a, T.VAR, s, n.line));
    let c;
    const plain = { String: "$isStr", Dictionary: "$isDict", int: "$isInt", float: "$isFloat", Callable: "$isCallable", Script: "$isScript", GDScript: "$isScript" };
    if (n.type.args.length && name !== "Dictionary") this.err(s, n.line, "is Array[…] は対応していない");
    if (Object.hasOwn(plain, name)) c = `${plain[name]}(${v})`;
    else if (name === "Array") c = `$isArr(${v})`;
    else if (name === "bool") c = `(typeof ${v} === "boolean")`;
    else if (name === "StringName") c = "false"; // StringName を作る書き方は全部止めているので、ここへ来る文字列は必ず String
    else if (Object.hasOwn(TYPE_NAMES, name) && TYPE_NAMES[name].k === "pack") c = `(${v} instanceof ${name})`;
    else if (Object.hasOwn(TYPE_NAMES, name)) this.err(s, n.line, `is ${name} は対応していない`);
    else { const t = this.type(n.type, s, n.line); c = `$isInst(${v}, ${t.s.js}$S)`; }
    return n.not ? mk(`!${c}`, P.UN, T.BOOL, { fx: a.fx }) : mk(c, P.CALL, T.BOOL, { fx: a.fx });
  }

  /** "…%s…" % [a, b]。書式が直書きで %s と %d だけなら、つなぐだけの式にする */
  format(f, n, ctx) {
    const s = ctx.s;
    let r = n.b;
    while (r.k === "group") r = r.e;
    const vals = r.k === "arr" ? r.els : null;
    if (f.lit !== undefined && vals && /^(?:[^%]|%s|%d|%%)*$/s.test(f.lit)) {
      const parts = f.lit.split(/(%s|%d|%%)/);
      const kinds = parts.filter((p) => p === "%s" || p === "%d");
      if (kinds.length !== vals.length) this.err(s, n.line, `書式の差し込みが ${kinds.length} 個、値が ${vals.length} 個`);
      const { pre, es } = this.seq(vals.map((v) => this.E(v, ctx)), ctx);
      const out = [];
      let i = 0;
      let lit = "";
      for (const p of parts) {
        if (p === "%%") { lit += "%"; continue; }
        if (p !== "%s" && p !== "%d") { lit += p; continue; }
        if (lit !== "" || out.length === 0) { out.push(str(lit)); lit = ""; }
        const e = es[i++];
        if (e.t.k === "int" || (p === "%s" && e.t.k === "str")) out.push(w(e, P.MUL));
        else if (p === "%s") out.push(`$str1(${arg(this.conv(e, T.VAR, s, n.line))})`);
        else if (e.t.k === "float") out.push(`$f2i(${arg(e)})`);
        else if (e.t.k === "var") out.push(`$fmtd(${arg(e)})`);
        else this.err(s, n.line, `%d に ${typeName(e.t)} は入れられない`);
      }
      if (lit !== "" || out.length === 0) out.push(str(lit));
      return this.wrap(pre, mk(out.join(" + "), out.length > 1 ? P.ADD : P.ATOM, T.STR, { fx: es.some((e) => e.fx) }));
    }
    const { pre, es: [a, b] } = this.seq([f, this.E(n.b, ctx)], ctx);
    return this.wrap(pre, mk(`$fmt(${arg(a)}, ${arg(this.conv(b, T.VAR, s, n.line))})`, P.CALL, T.STR, { fx: a.fx || b.fx }));
  }

  // ================================================================ 呼び出し

  call(n, ctx) {
    const f = n.f;
    if (f.k === "id") return this.callId(n, ctx);
    if (f.k === "attr") return this.callAttr(n, ctx);
    return this.err(ctx.s, n.line, "この形の呼び出しは対応していない（Callable は .call() で呼ぶ）");
  }

  /** 引数の列を、書いてある型に合わせる。types は型の並び、min は最低の数 */
  args(nodes, types, min, ctx, line, what, elem = T.VAR, recv = null) {
    const s = ctx.s;
    if (nodes.length > types.length || nodes.length < min) this.err(s, line, `${what} の引数の数が合わない（${nodes.length} 個。要るのは ${min}〜${types.length} 個）`);
    const real = types.map((t) => (t.k === "elem" ? elem : t));
    const raw = nodes.map((a, i) => this.E(a, ctx, real[i]));
    const { pre, es } = this.seq(recv ? [recv, ...raw] : raw, ctx);
    const list = recv ? es.slice(1) : es;
    // 型つきの配列は、数でも型の違う物を受けない（Godot は実行時に止まる）
    list.forEach((e, i) => { if (types[i].k === "elem" && ["int", "float", "bool"].includes(e.t.k) && elem.k !== "var" && elem.k !== e.t.k) this.err(s, nodes[i].line ?? line, `Array[${typeName(elem)}] の ${what}() に ${typeName(e.t)} を渡している`); });
    return { pre, recv: recv ? es[0] : null, es: list.map((e, i) => this.conv(e, real[i], s, nodes[i].line ?? line)), fx: es.some((e) => e.fx) };
  }

  callId(n, ctx) {
    const s = ctx.s;
    const name = n.f.name;
    if (ctx.local(name)) this.err(s, n.line, `変数 ${name} は .call() で呼ぶ`);
    const m = s.find(name);
    if (m) {
      if (m.k !== "func") this.err(s, n.line, `「${name}」は関数でない`);
      return this.callFunc(m, n, ctx, null);
    }
    if (name === "new") return this.construct(s, n, ctx); // 自分のクラスの実体
    if (SPECIAL.has(name)) return this.special(name, n, ctx);
    if (Object.hasOwn(FUNCS, name)) {
      const d = FUNCS[name];
      if (name === "load" && n.args.length === 1 && n.args[0].k === "str") {
        const p = this.scripts.get(this.resolve(s, n.args[0].v));
        if (p) return mk(`${p.js}$S`, P.ATOM, SCR(p), { cheap: true });
      }
      if (d.ul) this.note(s, n.line, `${name}() は OS の数学ライブラリと末尾の1桁がずれることがある`);
      const a = this.args(n.args, d.a, d.min ?? d.a.length, ctx, n.line, name);
      return this.wrap(a.pre, mk(d.g(...a.es.map(arg)), d.p ?? P.CALL, d.r, { fx: a.fx }));
    }
    if (Object.hasOwn(REFUSED, name)) this.err(s, n.line, `${name}() は対応していない（${REFUSED[name]}）`);
    return this.err(s, n.line, `知らない関数 ${name}()`);
  }

  overridden(m) {
    const look = (s) => s.derived.some((d) => d.members.has(m.d.name) || look(d));
    return look(m.s);
  }

  /** 書いた時点で行き先が決まる関数の呼び出し。recv は「実体.」の実体（無ければ自分） */
  callFunc(m, n, ctx, recv, explicit = false) {
    const s = ctx.s;
    const sig = this.sig(m);
    const a = this.args(n.args, sig.ps.map((p) => p.t), sig.min, ctx, n.line, m.d.name, T.VAR, recv);
    const list = a.es.map(arg).join(", ");
    let c;
    if (m.d.isStatic) {
      // 実体から呼ぶ static は、継承した側で書き替えられていたらそちらが動く
      if (this.overridden(m) && !explicit && (recv !== null || !ctx.isStatic)) c = `${recv ? w(a.recv, P.CALL) : "this"}.${m.d.name}(${list})`;
      else c = `${m.s.js}$${m.d.name}(${list})`;
    } else {
      if (recv === null && ctx.isStatic) this.err(s, n.line, `static の中で、static でない関数 ${m.d.name}() を呼んでいる`);
      c = `${recv ? w(a.recv, P.CALL) : "this"}.${m.d.name}(${list})`;
    }
    return this.wrap(a.pre, mk(c, P.CALL, sig.ret, { fx: true }));
  }

  superCall(n, ctx) {
    const s = ctx.s;
    let c = ctx;
    while (c.outer) c = c.outer;
    const name = n.name ?? c.fn.name;
    const m = s.base ? s.base.find(name) : null;
    if (!m || m.k !== "func") this.err(s, n.line, `super の先に ${name}() が無い`);
    const sig = this.sig(m);
    const a = this.args(n.args, sig.ps.map((p) => p.t), sig.min, ctx, n.line, name);
    const list = a.es.map(arg).join(", ");
    return this.wrap(a.pre, mk(m.d.isStatic ? `${m.s.js}$${name}(${list})` : `super.${name}(${list})`, P.CALL, sig.ret, { fx: true }));
  }

  table(t) { return { arr: ARRAY, pack: PACKED, str: STRING, dict: DICTM }[t.k] ?? null; }

  callAttr(n, ctx) {
    const s = ctx.s;
    const name = n.f.name;
    const bn = n.f.a;
    if (bn.k === "id" && !ctx.local(bn.name) && !s.find(bn.name) && Object.hasOwn(CLASSES, bn.name)) {
      const c = CLASSES[bn.name];
      if (name === "new" && c.isNew) return mk(`new ${c.js}()`, P.CALL, NAT(bn.name));
      const d = c.statics[name];
      if (!d) this.err(s, n.line, `${bn.name}.${name}() は対応していない`);
      const a = this.args(n.args, d.a, d.min ?? d.a.length, ctx, n.line, `${bn.name}.${name}`);
      return this.wrap(a.pre, mk(`${c.js}.${name}(${a.es.map(arg).join(", ")})`, P.CALL, d.r, { fx: a.fx }));
    }
    const recv = this.E(bn, ctx);
    // Godot は、引数を全部計算してから受け手を計算する（f(1).g(f(2)) は f(2) が先）。順で答えが変わりうるときは、引数を先に取っておく
    if (!recv.cheap && !this.breaks.has("order")) {
      const raw = n.args.map((x) => this.E(x, ctx));
      const loose = (e) => !(e.cheap || e.mem || e.still);
      if (raw.some((e) => e.fx) || (recv.fx && raw.some(loose))) {
        let pre = "";
        const args = raw.map((e, i) => {
          if (!loose(e)) return n.args[i];
          const t = ctx.tmp();
          pre += `${t} = ${arg(e)}, `;
          return { k: "done", e: { ...e, c: t, p: P.ATOM, fx: false, cheap: true }, line: n.args[i].line ?? n.line };
        });
        if (pre !== "") { this.reorders++; const r = this.callOn(recv, name, { ...n, args }, ctx); return this.wrap(pre, { ...r, fx: true }); }
      }
    }
    return this.callOn(recv, name, n, ctx);
  }

  callOn(recv, name, n, ctx) {
    const s = ctx.s;
    switch (recv.t.k) {
      case "script": {
        const m = recv.t.s.find(name);
        if (name === "new") return this.construct(recv.t.s, n, ctx);
        if (m && m.k === "func") {
          if (!m.d.isStatic) this.err(s, n.line, `${name}() は static でない（${m.s.rel}）`);
          return this.callFunc(m, n, ctx, null, true);
        }
        if (name === "get_script_constant_map" || name === "has_method") break;
        this.err(s, n.line, `${recv.t.s.rel} に ${name}() が無い`);
      }
      // falls through
      case "inst": {
        const m = recv.t.s.find(name);
        if (m && m.k === "func") return this.callFunc(m, n, ctx, recv.c === "this" ? null : recv);
        if (name === "get_script" && n.args.length === 0) return mk(`${w(recv, P.CALL)}.$script`, P.CALL, T.SCRIPT, { fx: recv.fx });
        if (!["has_method", "get", "call", "get_script_constant_map"].includes(name)) this.err(s, n.line, `${recv.t.s.rel} に ${name}() が無い`);
        break;
      }
      case "native": {
        const d = NATIVE[recv.t.n].m[name];
        if (!d) this.err(s, n.line, `${recv.t.n}.${name}() は対応していない`);
        const a = this.args(n.args, d.a, d.min ?? d.a.length, ctx, n.line, name, T.VAR, recv);
        return this.wrap(a.pre, mk(`${w(a.recv, P.CALL)}.${name}(${a.es.map(arg).join(", ")})`, P.CALL, d.r, { fx: a.fx || !!d.fx }));
      }
      case "call": return this.callCallable(name, recv, n, ctx);
      case "dict": if (["has", "get", "erase", "get_or_add", "has_all"].includes(name)) return this.dictKeyed(name, recv, n, ctx); break;
    }
    if (recv.t.k === "dict" && name === "is_empty" && n.args.length === 0) return this.emptyDict(recv);
    const tb = this.table(recv.t);
    if (tb) {
      const d = Object.hasOwn(tb, name) ? tb[name] : null;
      if (!d) this.err(s, n.line, `${typeName(recv.t)}.${name}() は対応していない`);
      return this.builtin(d, recv, name, n, ctx);
    }
    return this.dynamic(recv, name, n, ctx);
  }

  builtin(d, recv, name, n, ctx) {
    const elem = recv.t.e ?? T.VAR;
    const a = this.args(n.args, d.a, d.min ?? d.a.length, ctx, n.line, name, elem, recv);
    let xs = a.es.map(arg);
    if (recv.t.k === "pack" && recv.t.n === "PackedInt32Array") xs = xs.map((x, i) => (d.a[i].k === "elem" ? `${w(a.es[i], P.BOR)} | 0` : x));
    let c = d.g(w(a.recv, P.CALL), ...xs);
    if (c.includes("$ZERO$")) c = c.replace("$ZERO$", { int: "0", str: '""', bool: "false" }[elem.k] ?? "null");
    const t = d.r.k === "elem" ? elem : d.r.k === "selftype" ? recv.t : d.r;
    // 値を返す複製などは、受け手がメンバーでも、できた物は別物
    return this.wrap(a.pre, mk(c, d.p ?? P.CALL, t, { fx: a.fx || !!d.fx }));
  }

  callCallable(name, recv, n, ctx) {
    const s = ctx.s;
    const V = n.args.map(() => T.VAR);
    if (name === "call") {
      const a = this.args(n.args, V, 0, ctx, n.line, "call", T.VAR, recv);
      return this.wrap(a.pre, mk(`${w(a.recv, P.CALL)}(${a.es.map(arg).join(", ")})`, P.CALL, T.VAR, { fx: true }));
    }
    if (name === "callv") { const a = this.args(n.args, [ARR()], 1, ctx, n.line, "callv", T.VAR, recv); return this.wrap(a.pre, mk(`${w(a.recv, P.CALL)}(...${arg(a.es[0])})`, P.CALL, T.VAR, { fx: true })); }
    if (name === "bind") { const a = this.args(n.args, V, 0, ctx, n.line, "bind", T.VAR, recv); return this.wrap(a.pre, mk(`$bind(${[arg(a.recv), ...a.es.map(arg)].join(", ")})`, P.CALL, T.CALL, { fx: a.fx })); }
    if (name === "is_valid") return mk(`${w(recv, P.REL)} !== null`, P.EQ, T.BOOL, { fx: recv.fx });
    if (name === "is_null") return mk(`${w(recv, P.REL)} === null`, P.EQ, T.BOOL, { fx: recv.fx });
    return this.err(s, n.line, `Callable.${name}() は対応していない`);
  }

  dictKeyed(name, recv, n, ctx) {
    const s = ctx.s;
    const V = T.VAR;
    const want = { has: [V], get: [V, V], erase: [V], get_or_add: [V, V], has_all: [ARR()] }[name];
    const min = name === "get" || name === "get_or_add" ? 1 : want.length;
    if (n.args.length < min || n.args.length > want.length) this.err(s, n.line, `${name} の引数の数が合わない`);
    // 鍵は型を落とさずに見る（文字列の定数なら、その場所専用の読み出しにする）
    const raw = n.args.map((a) => this.E(a, ctx));
    const { pre, es } = this.seq([recv, ...raw], ctx);
    const d = es[0];
    const x = { fx: es.some((e) => e.fx) };
    if (name === "has_all") return this.wrap(pre, mk(`$dhasall(${arg(d)}, ${arg(this.conv(es[1], ARR(), s, n.line))})`, P.CALL, T.BOOL, x));
    const k = this.key(es[1], s, n.line);
    if (name === "has") return this.wrap(pre, this.hasKey(d, k, x));
    if (name === "erase") return this.wrap(pre, mk(`$derase(${arg(d)}, ${k.c})`, P.CALL, T.BOOL, { fx: true }));
    const def = es[2] ? this.conv(es[2], V, s, n.line) : mk("null", P.ATOM, T.NULL, { cheap: true });
    if (name === "get_or_add") return this.wrap(pre, mk(`$dgetadd(${arg(d)}, ${k.c}, ${arg(def)})`, P.CALL, V, { fx: true }));
    return this.wrap(pre, this.getOr(d, k, def, ctx, x));
  }

  /** d.get(鍵, 無いとき) */
  getOr(d, k, def, ctx, x) {
    const g = this.dget(w(d, P.CALL), k);
    if (g === null || def.fx) return mk(`$dg(${arg(d)}, ${k.c}, ${arg(def)})`, P.CALL, T.VAR, x);
    if (def.cheap || ctx.konst) return mk(`$or2(${g}, ${arg(def)})`, P.CALL, T.VAR, x);
    const t = ctx.tmp();
    return mk(`(${t} = ${g}) === undefined ? ${w(def, P.COND)} : ${t}`, P.COND, T.VAR, x);
  }

  /** 受け手の種類が決まらない呼び出し：全部のスクリプトの同じ名前の関数と、組み込みの両方から探す */
  dynamic(recv, name, n, ctx) {
    const s = ctx.s;
    const cnt = n.args.length;
    // 引数の数か型が合わない関数へは行かない（行けば Godot でも止まる）
    let types = null;
    const users = (this.funcs.get(name) ?? []).filter((m) => {
      const g = this.sig(m);
      if (cnt < g.min || cnt > g.ps.length) return false;
      types ??= n.args.map((a) => this.E(a, ctx).t);
      return types.every((t, i) => this.fits(t, g.ps[i].t, s, n.line));
    });
    const objOnly = recv.t.k === "obj" || recv.t.k === "anyscript";
    // 辞書だけが持つもの：辞書かどうかを確かめて、辞書の書き方にする
    if (["get_or_add", "has_all"].includes(name) && users.length === 0 && recv.t.k === "var") return this.dictKeyed(name, mk(`$nD(${arg(recv)}, ${str(name)})`, P.CALL, T.DICT, { fx: recv.fx }), n, ctx);
    let d = Object.hasOwn(DYN, name) ? DYN[name] : null;
    if (d && objOnly && !["new", "call", "get", "has_method", "get_script_constant_map"].includes(name)) d = null;
    if (name === "get_script" && cnt === 0) return mk(`${w(recv, P.CALL)}.$script`, P.CALL, T.SCRIPT, { fx: recv.fx });
    if (users.length === 0 && d === null) this.err(s, n.line, `${name}() を持つ物が見つからない（組み込みなら builtins.mjs に足す）`);
    if (d === null) return this.dynUser(users, recv, name, n, ctx);
    if (name === "call" && recv.t.k !== "call" && cnt > 0) {
      // 受け手が Callable でなく実体なら、最初の引数は関数の名前。その名前の関数に、名前で呼ぶための口をつける
      const a0 = this.E(n.args[0], ctx);
      if (a0.lit !== undefined && a0.t.k === "str") this.needV.add(a0.lit); else if (a0.t.k === "str" || a0.t.k === "var") this.allV = true;
    }
    if (users.length === 0) {
      // 書いた時点で決まる文字列の鍵なら、その場所専用の読み出しにする
      if ((name === "has" || name === "get") && n.args.length >= 1) {
        const k0 = this.E(n.args[0], ctx);
        if (k0.lit !== undefined && k0.t.k === "str" && !PROTO.has(k0.lit)) return this.dynKeyed(name, recv, k0, n, ctx);
      }
      const V = d.a ?? n.args.map(() => T.VAR);
      const a = this.args(n.args, V, d.a ? d.min ?? d.a.length : 0, ctx, n.line, name, T.VAR, recv);
      return this.wrap(a.pre, mk(d.g(arg(a.recv), ...a.es.map(arg)), P.CALL, d.r, { fx: a.fx || !!d.fx }));
    }
    // どちらもありうる：実行時に分ける
    if (ctx.konst) this.err(s, n.line, "定数の中では使えない呼び出し");
    const t = ctx.tmp();
    const r2 = { ...recv, c: t, p: P.ATOM, mem: false, fx: false };
    const u = this.dynUser(users, r2, name, n, ctx);
    const V = d.a ?? n.args.map(() => T.VAR);
    const a = this.args(n.args, V, d.a ? d.min ?? d.a.length : 0, ctx, n.line, name, T.VAR, r2);
    const b = this.wrap(a.pre, mk(d.g(arg(a.recv), ...a.es.map(arg)), P.CALL, d.r, { fx: a.fx || !!d.fx }));
    const rt = u.t.k === "void" || b.t.k === "void" ? T.VOID : this.common(u.t, b.t);
    const uu = rt.k === "void" ? u : this.conv(u, rt, s, n.line);
    const bb = rt.k === "void" ? b : this.conv(b, rt, s, n.line);
    return mk(`$isO(${t} = ${arg(recv)}) ? ${w(uu, P.COND)} : ${w(bb, P.COND)}`, P.COND, rt, { fx: true });
  }

  dynKeyed(name, recv, k0, n, ctx) {
    const s = ctx.s;
    const raw = n.args.slice(1).map((a) => this.E(a, ctx));
    const { pre, es } = this.seq([recv, ...raw], ctx);
    const d = es[0];
    const k = { lit: mangle(k0.lit), c: str(mangle(k0.lit)) };
    const x = { fx: es.some((e) => e.fx) };
    if (name === "has") {
      if (d.cheap || d.c === "this") return this.wrap(pre, mk(`$hasv(${arg(d)}, ${this.dget(w(d, P.CALL), k)}, ${str(k0.lit)})`, P.CALL, T.BOOL, x));
      const t = ctx.tmp();
      return this.wrap(pre, mk(`$hasv(${t} = ${arg(d)}, ${this.dget(t, k)}, ${str(k0.lit)})`, P.CALL, T.BOOL, x));
    }
    const def = es[1] ? this.conv(es[1], T.VAR, s, n.line) : mk("null", P.ATOM, T.NULL, { cheap: true });
    if (this.floatVars.has(k0.lit) || this.checked) return this.wrap(pre, mk(`$get(${arg(d)}, ${str(k0.lit)}, ${arg(def)})`, P.CALL, T.VAR, x));
    return this.wrap(pre, this.getOr(d, k, def, ctx, x));
  }

  dynUser(users, recv, name, n, ctx) {
    const s = ctx.s;
    const sigs = users.map((m) => this.sig(m));
    const cls = (t) => (["int", "float", "bool"].includes(t.k) ? t.k : "x");
    const okArgs = n.args.every((_, i) => sigs.every((g) => cls(g.ps[i].t) === cls(sigs[0].ps[i].t)));
    const okRet = sigs.every((g) => (g.ret.k === "float") === (sigs[0].ret.k === "float"));
    if (okArgs && okRet) {
      const ts = n.args.map((_, i) => (cls(sigs[0].ps[i].t) !== "x" ? sigs[0].ps[i].t : sigs.every((g) => same(g.ps[i].t, sigs[0].ps[i].t)) ? sigs[0].ps[i].t : T.VAR));
      let ret = sigs[0].ret;
      for (const g of sigs) if (!same(g.ret, ret)) ret = g.ret.k === "void" || ret.k === "void" ? T.VAR : this.common(ret, g.ret);
      const a = this.args(n.args, ts, 0, ctx, n.line, name, T.VAR, recv);
      return this.wrap(a.pre, mk(`${w(a.recv, P.CALL)}.${name}(${a.es.map(arg).join(", ")})`, P.CALL, ret, { fx: true }));
    }
    this.needV.add(name);
    const a = this.args(n.args, n.args.map(() => T.VAR), 0, ctx, n.line, name, T.VAR, recv);
    return this.wrap(a.pre, mk(`${w(a.recv, P.CALL)}.${name}$v(${a.es.map(arg).join(", ")})`, P.CALL, T.VAR, { fx: true }));
  }

  construct(cs, n, ctx) {
    const m = cs.find("_init");
    if (!m) {
      if (n.args.length) this.err(ctx.s, n.line, "_init が無いのに new に引数がある");
      return mk(`new ${cs.js}$C()`, P.CALL, INST(cs), { fx: true });
    }
    const sig = this.sig(m);
    const a = this.args(n.args, sig.ps.map((p) => p.t), sig.min, ctx, n.line, "new");
    return this.wrap(a.pre, mk(`$init(new ${cs.js}$C(), [${a.es.map(arg).join(", ")}])`, P.CALL, INST(cs), { fx: true }));
  }

  special(name, n, ctx) {
    const s = ctx.s;
    const cnt = n.args.length;
    const one = () => { if (cnt !== 1) this.err(s, n.line, `${name}() の引数は1つ`); return n.args[0]; };
    switch (name) {
      case "int": return cnt === 0 ? mk("0", P.ATOM, T.INT, { lit: 0, cheap: true }) : this.castNode(T.INT, one(), ctx);
      case "float": return cnt === 0 ? mk("0", P.ATOM, T.FLOAT, { lit: 0, cheap: true }) : this.castNode(T.FLOAT, one(), ctx);
      case "bool": return this.castNode(T.BOOL, one(), ctx);
      case "String": return cnt === 0 ? mk('""', P.ATOM, T.STR, { lit: "", cheap: true }) : this.castNode(T.STR, one(), ctx);
      case "str": {
        const a = this.args(n.args, n.args.map(() => T.VAR), 1, ctx, n.line, "str");
        const raw = n.args.map((x) => this.E(x, ctx).t.k);
        if (a.pre === "" && raw.every((k) => k === "str" || k === "int")) return mk(`"" + ${a.es.map((e) => w(e, P.MUL)).join(" + ")}`, P.ADD, T.STR, { fx: a.fx });
        return this.wrap(a.pre, mk(`$str(${a.es.map(arg).join(", ")})`, P.CALL, T.STR, { fx: a.fx }));
      }
      case "Array": {
        if (cnt === 0) return mk("[]", P.ATOM, ARR());
        const e = this.E(one(), ctx);
        if (e.t.k === "arr") return e;
        if (e.t.k === "pack") return mk(`Array.from(${arg(e)})`, P.CALL, ARR(), { fx: e.fx });
        if (e.t.k === "var") return mk(`$toArr(${arg(e)})`, P.CALL, ARR(), { fx: e.fx });
        return this.err(s, n.line, `Array(${typeName(e.t)}) は無い`);
      }
      case "Dictionary": if (cnt === 0) return mk("{}", P.ATOM, T.DICT); return this.conv(this.E(one(), ctx), T.DICT, s, n.line);
      case "PackedInt32Array": case "PackedInt64Array": case "PackedByteArray": case "PackedStringArray": {
        if (cnt === 0) return mk(`new ${name}()`, P.CALL, PACK(name));
        const e = this.E(one(), ctx);
        if (e.t.k === "var" || e.t.k === "arr" || same(e.t, PACK(name))) return mk(`$toPacked(${name}, ${arg(e)})`, P.CALL, PACK(name), { fx: e.fx });
        return this.err(s, n.line, `${name}(${typeName(e.t)}) は対応していない`);
      }
      case "Color": { const a = this.args(n.args, n.args.map(() => T.VAR), 0, ctx, n.line, "Color"); return this.wrap(a.pre, mk(`$color(${a.es.map(arg).join(", ")})`, P.CALL, T.COLOR, { fx: a.fx })); }
      case "range": {
        const a = this.args(n.args, [T.INT, T.INT, T.INT], 1, ctx, n.line, "range");
        const c = a.es.map(arg);
        return this.wrap(a.pre, mk(cnt === 1 ? `$range(0, ${c[0]}, 1)` : cnt === 2 ? `$range(${c[0]}, ${c[1]}, 1)` : `$range(${c.join(", ")})`, P.CALL, ARR(), { fx: a.fx }));
      }
      case "print": case "printerr": case "push_error": case "push_warning": case "prints": {
        const a = this.args(n.args, n.args.map(() => T.VAR), 0, ctx, n.line, name);
        return this.wrap(a.pre, mk(`${name === "print" ? "$print" : name === "prints" ? "$prints" : "$printerr"}(${a.es.map(arg).join(", ")})`, P.CALL, T.VOID, { fx: true }));
      }
      case "get_script": if (ctx.isStatic) this.err(s, n.line, "static の中の get_script()"); return mk("this.$script", P.CALL, T.SCRIPT);
      case "max": case "min": case "abs": case "sign": case "clamp": case "floor": case "ceil": case "round": case "lerp": return this.varMath(name, n, ctx);
    }
    return this.err(s, n.line, `${name}() は対応していない`);
  }

  /** 引数の型で答えの型が変わる数学の関数 */
  varMath(name, n, ctx) {
    const s = ctx.s;
    const { pre, es } = this.seq(n.args.map((a) => this.E(a, ctx)), ctx);
    const cnt = { max: [2, 99], min: [2, 99], clamp: [3, 3], lerp: [3, 3] }[name] ?? [1, 1];
    if (es.length < cnt[0] || es.length > cnt[1]) this.err(s, n.line, `${name}() の引数の数が合わない`);
    const x = { fx: es.some((e) => e.fx) };
    const all = (k) => es.every((e) => e.t.k === k);
    const cs = es.map(arg);
    const out = (c, t) => this.wrap(pre, mk(c, P.CALL, t, x));
    if (name === "lerp") { if (es.every((e) => isNum(e.t))) return out(`$lerpf(${cs.join(", ")})`, T.FLOAT); this.err(s, n.line, "lerp() は数だけ（lerpf を使う）"); }
    if (all("int") || all("float")) {
      const t = es[0].t;
      if (name === "max") return out(cs.reduce((a, b) => `$maxi(${a}, ${b})`), t);
      if (name === "min") return out(cs.reduce((a, b) => `$mini(${a}, ${b})`), t);
      if (name === "clamp") return out(`$clamp(${cs.join(", ")})`, t);
      if (name === "abs") return out(`Math.abs(${cs[0]})`, t);
      if (name === "sign") return out(`$signi(${cs[0]})`, t);
      if (t.k === "int") return this.wrap(pre, es[0]);
      return out({ floor: `Math.floor(${cs[0]})`, ceil: `Math.ceil(${cs[0]})`, round: `$round(${cs[0]})` }[name], t);
    }
    if (es.some((e) => !isNum(e.t) && e.t.k !== "var")) this.err(s, n.line, `${name}() の引数の型が決まらない`);
    const v = es.map((e) => arg(this.conv(e, T.VAR, s, n.line)));
    return out(`$v${name}(${v.join(", ")})`, T.VAR);
  }

  // ================================================================ 文

  block(body, ctx, out, ind) {
    ctx.push();
    for (const n of body) this.S(n, ctx, out, ind);
    ctx.pop();
  }

  S(n, ctx, out, ind) {
    const s = ctx.s;
    const pad = "  ".repeat(ind);
    const put = (c) => out.push(`${pad}${c} // ${n.line}`);
    switch (n.k) {
      case "pass": return;
      case "break": put("break;"); return;
      case "continue": put("continue;"); return;
      case "expr": {
        if (n.e.k === "str") return; // 注釈がわりの文字列
        const e = this.E(n.e, ctx);
        const c = e.c.startsWith("{") || e.c.startsWith("function") ? `(${e.c})` : e.c;
        put(`${c};`);
        return;
      }
      case "var": this.localVar(n, ctx, put); return;
      case "asgn": this.assign(n, ctx, put); return;
      case "return": {
        const r = ctx.ret;
        if (n.e === null) { put(r.k === "void" ? (ctx.lambda ? "return null;" : "return;") : "return null;"); return; }
        if (r.k === "void") {
          const e = this.E(n.e, ctx);
          if (e.t.k !== "void") this.err(s, n.line, "void の関数が値を返している");
          put(`${e.c};`); put(ctx.lambda ? "return null;" : "return;");
          return;
        }
        let e = this.conv(this.E(n.e, ctx, r), r, s, n.line);
        if (ctx.lambda) e = this.conv(e, T.VAR, s, n.line); // Callable の答えは Variant
        put(`return ${e.c};`);
        return;
      }
      case "if": {
        const c = this.truth(this.E(n.c, ctx), s, n.line);
        put(`if (${c.c}) {`);
        this.block(n.then, ctx, out, ind + 1);
        let els = n.els;
        while (els !== null) {
          if (els.length === 1 && els[0].k === "if") {
            const k = els[0];
            const cc = this.truth(this.E(k.c, ctx), s, k.line);
            out.push(`${pad}} else if (${cc.c}) { // ${k.line}`);
            this.block(k.then, ctx, out, ind + 1);
            els = k.els;
          } else {
            out.push(`${pad}} else {`);
            this.block(els, ctx, out, ind + 1);
            els = null;
          }
        }
        out.push(`${pad}}`);
        return;
      }
      case "while": {
        const c = this.truth(this.E(n.c, ctx), s, n.line);
        put(`while (${c.c}) {`);
        this.block(n.body, ctx, out, ind + 1);
        out.push(`${pad}}`);
        return;
      }
      case "for": this.forLoop(n, ctx, out, ind, put); return;
      case "match": this.match(n, ctx, out, ind, put); return;
      case "assert": {
        const c = this.truth(this.E(n.args[0], ctx), s, n.line);
        const m = n.args[1] ? this.conv(this.E(n.args[1], ctx), T.STR, s, n.line) : mk('"assert"', P.ATOM, T.STR);
        put(`if (!${w(c, P.UN)}) $fail(${arg(m)});`);
        return;
      }
    }
    this.err(s, n.line, `文 ${n.k} は対応していない`);
  }

  zero(t) {
    return { int: "0", float: "0", bool: "false", str: '""', arr: "[]", dict: "{}" }[t.k] ?? (t.k === "pack" ? `new ${t.n}()` : t.k === "color" ? "$color()" : "null");
  }

  localVar(n, ctx, put) {
    const s = ctx.s;
    const t0 = n.type ? this.type(n.type, s, n.line) : null;
    if (n.init === null) {
      const t = t0 ?? T.VAR;
      const v = ctx.declare(n.name, t, n);
      put(`let ${v.js} = ${this.zero(t)};`);
      return;
    }
    let e = this.E(n.init, ctx, t0);
    // スクリプトを入れた変数は、入れ直さないかぎり別名として扱う（呼び先が書いた時点で決まる）
    if (e.t.k === "script" && n.assigned === 0) { ctx.declare(n.name, e.t, n, { alias: { ...e, cheap: true } }); return; }
    let t = t0;
    if (n.infer) this.inferred(e.t, s, n.line, n.name);
    const cn = n.isConst ? this.constNode(n.init, s, e, t0) : undefined;
    if (t === null) t = n.infer || n.isConst || n.assigned === 0 ? (["null", "void"].includes(e.t.k) ? T.VAR : e.t) : T.VAR;
    if (n.isConst && e.lit !== undefined) { ctx.declare(n.name, t, n, { alias: { ...this.conv(e, t, s, n.line), cheap: true } }); return; }
    e = this.conv(e, t, s, n.line);
    const v = ctx.declare(n.name, t, n, { cn });
    put(`${n.assigned === 0 ? "const" : "let"} ${v.js} = ${arg(e)};`);
  }

  assign(n, ctx, put) {
    const s = ctx.s;
    const { a, b, op, line } = n;
    const bop = op === "=" ? null : op.slice(0, -1);
    if (a.k === "id" || (a.k === "attr" && a.a.k === "self")) {
      const v = a.k === "id" ? ctx.local(a.name) : null;
      if (v) {
        if (v.alias) this.err(s, line, `${a.name} には代入できない`);
        if (v.ctx !== ctx) this.err(s, line, "内包の func の中で外の変数に代入している");
        let e = this.E(b, ctx, bop ? null : v.t);
        if (bop) e = this.op(bop, mk(v.js, P.ATOM, v.t), e, s, line);
        put(`${v.js} = ${arg(this.conv(e, v.t, s, line))};`);
        return;
      }
      const m = s.find(a.name);
      if (!m) this.err(s, line, `知らない名前「${a.name}」`);
      if (m.k !== "var" && m.k !== "static") this.err(s, line, `${a.name} には代入できない`);
      const t = this.varType(m);
      const r = this.memberRef(m, ctx, a, null);
      let e = this.E(b, ctx, bop ? null : t);
      if (bop) {
        // Godot は右を先に計算してから、いまの値を読む
        if (e.fx) { const tmp = ctx.tmp(); put(`${tmp} = ${arg(e)};`); e = { ...e, c: tmp, p: P.ATOM }; }
        e = this.op(bop, { ...r, mem: false }, e, s, line);
      }
      put(`${r.c} = ${arg(this.conv(e, t, s, line))};`);
      return;
    }
    // 土台.名前 = 値 ／ 土台[鍵] = 値。Godot の順：土台 → 値 → 鍵 → （いまの値）→ 書く
    let base = this.E(a.a, ctx);
    if (base.t.k === "script") {
      const m = base.t.s.find(a.name);
      if (a.k !== "attr" || !m || m.k !== "static") this.err(s, line, "ここには代入できない");
      const t = this.varType(m);
      let e = this.E(b, ctx, bop ? null : t);
      const r = this.memberRef(m, ctx, a, null);
      if (bop) { if (e.fx) { const tmp = ctx.tmp(); put(`${tmp} = ${arg(e)};`); e = { ...e, c: tmp, p: P.ATOM }; } e = this.op(bop, r, e, s, line); }
      put(`${r.c} = ${arg(this.conv(e, t, s, line))};`);
      return;
    }
    const pre = [];
    let e = this.E(b, ctx, null);
    let key = a.k === "idx" ? this.E(a.i, ctx) : null;
    const hold = (x) => { const v = ctx.tmp(); pre.push(`${v} = ${arg(x)}`); return { ...x, c: v, p: P.ATOM, mem: false, fx: false, cheap: true }; };
    const simple = (x) => x.cheap || x.mem || x.c === "this";
    // 値を先に取っておくのは、値か鍵の中の関数が、ほかの読み取りを変えうるとき
    const early = !simple(e) && ((e.fx && (bop || base.mem || (key && !key.cheap))) || (key && key.fx));
    if (!simple(base) && (bop || e.fx || (early && base.fx))) base = hold(base);
    if (early) e = hold(e);
    if (key && bop && !key.cheap) key = hold(key);
    const slot = this.slot(a, base, key, s, line);
    if (bop) e = this.op(bop, slot.get(), e, s, line);
    const c = slot.set(e);
    if (pre.length) put(`${pre.join(", ")};`);
    put(`${c};`);
  }

  /** 書く場所。get は今の値、set(e) は書く JS */
  slot(a, base, key, s, line) {
    const t = base.t;
    const V = (e) => arg(this.conv(e, T.VAR, s, line));
    if (a.k === "attr") {
      const name = a.name;
      if (t.k === "inst") {
        const m = t.s.find(name);
        if (!m || m.k !== "var") this.err(s, line, `${t.s.rel} の「${name}」には代入できない`);
        const vt = this.varType(m);
        const c = `${w(base, P.CALL)}.${name}`;
        return { get: () => mk(c, P.CALL, vt), set: (e) => `${c} = ${arg(this.conv(e, vt, s, line))}` };
      }
      if (t.k === "native" && NATIVE[t.n].props[name]) {
        const vt = NATIVE[t.n].props[name];
        const c = `${w(base, P.CALL)}.${name}`;
        return { get: () => mk(c, P.CALL, vt), set: (e) => `${c} = ${arg(this.conv(e, vt, s, line))}` };
      }
      if (!["dict", "var", "obj"].includes(t.k)) this.err(s, line, `${typeName(t)} の「.${name}」には代入できない`);
      const c = prop(w(base, P.CALL), name);
      const get = () => mk(this.checked ? `$ck(${c}, ${str(`${s.rel}:${line}`)})` : c, P.CALL, T.VAR);
      // 型つきのメンバー変数と同じ名前なら、実体に書くときは型を合わせる
      const vts = t.k === "dict" ? [] : (this.varTypes.get(name) ?? []).filter((x) => ["int", "float", "bool"].includes(x.k));
      return {
        get: vts.some((x) => x.k === "float") ? () => mk(`$gmf(${arg(base)}, ${str(name)})`, P.CALL, T.VAR) : get,
        set: (e) => {
          if (vts.length && !vts.every((x) => same(x, e.t))) {
            if (!vts.every((x) => x.k === vts[0].k)) this.err(s, line, `「.${name}」の型がスクリプトごとに違うので、型の決まらない実体へは書けない`);
            return `$setm(${arg(base)}, ${str(name)}, ${V(e)}, ${str(vts[0].k)})`;
          }
          if (vts.length && vts[0].k === "float") return `$setm(${arg(base)}, ${str(name)}, ${V(e)}, "float")`;
          return `${c} = ${V(e)}`;
        },
      };
    }
    if (t.k === "arr" || t.k === "pack") {
      const i = arg(this.conv(key, T.INT, s, line));
      const et = t.e;
      const cut = t.k === "pack" && t.n === "PackedInt32Array" ? " | 0" : "";
      return { get: () => mk(`$at(${arg(base)}, ${i})`, P.CALL, et), set: (e) => `$aset(${arg(base)}, ${i}, ${cut ? `${w(this.conv(e, et, s, line), P.BOR)}${cut}` : arg(this.conv(e, et, s, line))})` };
    }
    if (t.k === "dict" || (t.k === "var" && key.t.k === "str")) {
      const k = this.key(key, s, line);
      const c = k.lit !== undefined && IDENT.test(k.lit) ? `${w(base, P.CALL)}.${k.lit}` : `${w(base, P.CALL)}[${k.c}]`;
      return { get: () => this.at(base, key, s, line), set: (e) => `${c} = ${V(e)}` };
    }
    if (t.k === "var") return { get: () => this.at(base, key, s, line), set: (e) => `$iset(${arg(base)}, ${arg(this.conv(key, T.VAR, s, line))}, ${V(e)})` };
    return this.err(s, line, `${typeName(t)} の [ ] には代入できない`);
  }

  forLoop(n, ctx, out, ind, put) {
    const s = ctx.s;
    const pad = "  ".repeat(ind);
    let it = n.it;
    while (it.k === "group") it = it.e;
    const want = n.type ? this.type(n.type, s, n.line) : null;
    ctx.push();
    const close = () => { ctx.pop(); out.push(`${pad}}`); };
    const body = () => { for (const x of n.body) this.S(x, ctx, out, ind + 1); };
    const count = (from, to, step) => { // 整数で数える
      const t = want ?? T.INT;
      const lit = to.lit !== undefined;
      const nn = lit ? null : ctx.id("n");
      const st = step === null ? 1 : step.lit;
      const lim = lit ? arg(to) : nn;
      const inner = n.assigned > 0 || t.k !== "int";
      const v = ctx.declare(n.v, t, n);
      const i = inner ? ctx.id("i") : v.js;
      if (st === undefined) {
        const sv = ctx.id("s");
        put(`for (let ${i} = ${arg(from)}${nn ? `, ${nn} = ${arg(to)}` : ""}, ${sv} = $step(${arg(step)}); ${sv} > 0 ? ${i} < ${lim} : ${i} > ${lim}; ${i} += ${sv}) {`);
      } else {
        if (st === 0) this.err(s, n.line, "range の歩幅が 0");
        put(`for (let ${i} = ${arg(from)}${nn ? `, ${nn} = ${arg(to)}` : ""}; ${i} ${st > 0 ? "<" : ">"} ${lim}; ${st === 1 ? `${i}++` : st === -1 ? `${i}--` : `${i} += ${st}`}) {`);
      }
      if (inner) out.push(`${pad}  ${n.assigned > 0 ? "let" : "const"} ${v.js} = ${arg(this.conv(mk(i, P.ATOM, T.INT), t, s, n.line))};`);
      body();
      close();
    };
    if (it.k === "call" && it.f.k === "id" && it.f.name === "range" && !s.find("range")) {
      const a = this.args(it.args, [T.INT, T.INT, T.INT], 1, ctx, n.line, "range");
      if (a.pre !== "") this.err(s, n.line, "range の引数は先に変数へ取り出す");
      const z = mk("0", P.ATOM, T.INT, { lit: 0 });
      if (a.es.length === 1) count(z, a.es[0], null);
      else count(a.es[0], a.es[1], a.es[2] ?? null);
      return;
    }
    let e = this.E(it, ctx);
    if (e.t.k === "int") { count(mk("0", P.ATOM, T.INT, { lit: 0 }), e, null); return; }
    let et = T.VAR;
    let list;
    let ckKeys = null;
    switch (e.t.k) {
      case "arr": case "pack": {
        et = e.t.e;
        // 直書きの定数の並びは1回だけ作る
        if (it.k === "arr" && this.isLit(it) && !ctx.konst) e = mk(this.hoist(s, e.c), P.ATOM, e.t);
        list = arg(e);
        break;
      }
      case "dict": if (this.checked) { ckKeys = ctx.id("d"); list = `$dkeys(${ckKeys})`; } else list = `$dkeys(${arg(e)})`; break;
      case "str": list = `$iter(${arg(e)})`; et = T.STR; break;
      case "var": list = `$iter(${arg(e)})`; break;
      default: this.err(s, n.line, `for で回せない型 ${typeName(e.t)}`);
    }
    const i = ctx.id("i");
    const a = ctx.id("a");
    if (ckKeys) out.push(`${pad}const ${ckKeys} = ${arg(e)};`);
    put(`for (let ${i} = 0, ${a} = ${list}; ${i} < ${a}.length; ${i}++) {`);
    const t = want ?? et;
    const v = ctx.declare(n.v, t, n);
    if (ckKeys) out.push(`${pad}  if (${i} > 0) $ckKeys(${ckKeys}, ${a}, ${str(`${s.rel}:${n.line}`)});`);
    out.push(`${pad}  ${n.assigned > 0 ? "let" : "const"} ${v.js} = ${arg(this.conv(mk(`${a}[${i}]`, P.CALL, et), t, s, n.line))};`);
    body();
    close();
  }

  isLit(n) {
    if (n.k === "group") return this.isLit(n.e);
    if (n.k === "arr") return n.els.every((x) => this.isLit(x));
    if (n.k === "un" && n.op === "neg") return this.isLit(n.a);
    return ["int", "float", "str", "bool", "null"].includes(n.k);
  }
  hoist(s, c) {
    if (!this.hoisted) this.hoisted = new Map();
    const key = `${s.js}|${c}`;
    if (!this.hoisted.has(key)) {
      const n = `${s.js}$k${this.hoisted.size + 1}`;
      this.hoisted.set(key, n);
      this.consts.push([n, c, ""]);
    }
    return this.hoisted.get(key);
  }

  match(n, ctx, out, ind, put) {
    const s = ctx.s;
    const pad = "  ".repeat(ind);
    const e0 = this.E(n.e, ctx);
    const e = this.conv(e0, e0.t.k === "float" ? T.VAR : e0.t, s, n.line);
    const v = ctx.id("m");
    put(`const ${v} = ${arg(e)};`);
    /** 1つの形に合うかを見る JS（いつも合うなら null）。at: 値を読む JS、t: その型、binds: 「var 名前」とその中身 */
    const one = (p, at, t, binds) => {
      if (p.k === "wild") return null;
      if (p.k === "bind") { binds.push({ p, at, t }); return null; }
      if (p.k === "parr" || p.k === "pdict") {
        const kind = p.k === "parr" ? "arr" : "dict";
        if (t.k !== "var" && t.k !== kind) this.err(s, p.line, `match の値（${typeName(t)}）と、${kind === "arr" ? "配列" : "辞書"}の形が合わない`);
        const ts = [`${kind === "arr" ? "$marr" : "$mdict"}(${at}, ${p.items.length}, ${p.rest})`];
        const sub = (q, c) => { const x = one(q, c, T.VAR, binds); if (x !== null) ts.push(x); };
        if (kind === "arr") p.items.forEach((q, i) => sub(q, `${at}[${i}]`));
        else {
          for (const { key, pat } of p.items) {
            const k = this.key(this.E(key, ctx), s, p.line);
            const plainKey = k.lit !== undefined && !PROTO.has(k.lit);
            ts.push(plainKey ? `${at}[${k.c}] !== undefined` : `$dhas(${at}, ${k.c})`);
            if (pat !== null) sub(pat, plainKey ? `${at}[${k.c}]` : `$dk(${at}, ${k.c})`);
          }
        }
        return ts.join(" && ");
      }
      const q = this.E(p.e, ctx);
      const a = t.k; const b = q.t.k;
      // match は型も同じでないと合わない（1 と 1.0 は別）
      if (["str", "int", "bool", "null"].includes(b) && (a === b || a === "var")) return `${at} === ${w(q, P.REL)}`;
      if ([a, b].every((k) => ["str", "int", "float", "bool", "null"].includes(k)) && a !== b) return "false";
      if (a === "var" || b === "var") return `$same(${at}, ${arg(this.conv(q, T.VAR, s, p.line))})`;
      return this.err(s, p.line, `match の値（${typeName(t)}）と型が合わない（${typeName(q.t)}）`);
    };
    const all = n.arms.map((a) => {
      const binds = [];
      const ts = a.pats.map((p) => one(p, v, e.t, binds));
      if (binds.length && a.pats.length > 1) this.err(s, a.line, "match の「var 名前」は、形を並べた枝では使えない");
      return { a, binds, ts: a.pats.length > 1 ? ts.map((x) => (x !== null && x.includes(" && ") ? `(${x})` : x)) : ts };
    });
    const plain = all.every((x) => x.a.guard === null && x.binds.length === 0);
    if (plain) {
      let first = true;
      for (const { a, ts } of all) {
        const always = ts.includes(null);
        const c = always ? null : ts.join(" || ");
        if (first && always) out.push(`${pad}{ // ${a.line}`);
        else out.push(`${pad}${first ? "" : "} else "}${always ? "" : `if (${c}) `}{ // ${a.line}`);
        this.block(a.body, ctx, out, ind + 1);
        first = false;
        if (always) break; // 後ろの枝へは来ない
      }
      if (!first) out.push(`${pad}}`);
      return;
    }
    const label = ctx.id("L");
    out.push(`${pad}${label}: {`);
    for (const { a, binds, ts } of all) {
      ctx.push();
      out.push(`${pad}  ${ts.includes(null) ? "" : `if (${ts.join(" || ")}) `}{ // ${a.line}`);
      let i2 = ind + 2;
      for (const { p, at, t } of binds) { const b = ctx.declare(p.name, t, p); out.push(`${pad}    ${p.assigned > 0 ? "let" : "const"} ${b.js} = ${at};`); }
      if (a.guard) { const g = this.truth(this.E(a.guard, ctx), s, a.line); out.push(`${pad}    if (${g.c}) {`); i2++; }
      this.block(a.body, ctx, out, i2);
      if (!this.endsWithReturn(a.body)) out.push(`${"  ".repeat(i2)}break ${label};`);
      if (a.guard) out.push(`${pad}    }`);
      out.push(`${pad}  }`);
      ctx.pop();
    }
    out.push(`${pad}}`);
  }

  // ================================================================ スクリプト1つ

  genFunc(m) {
    const { d, s } = m;
    const sig = this.sig(m);
    const ctx = new Ctx(s, { isStatic: d.isStatic, fn: d, ret: sig.ret });
    const ps = d.params.map((p, i) => {
      const v = ctx.declare(p.name, sig.ps[i].t, p);
      return p.def ? { v, p, t: sig.ps[i].t } : { v };
    });
    const head = ps.map(({ v, p, t }) => (p ? `${v.js} = ${arg(this.conv(this.E(p.def, ctx, t), t, s, p.line))}` : v.js)).join(", ");
    if (ctx.temps.length) this.err(s, d.line, `${d.name} の引数の既定値の式が複雑すぎる（順番を保つ一時変数が要る）`);
    const out = [];
    const ind = d.isStatic ? 1 : 2;
    this.block(d.body, ctx, out, ind);
    const pad = "  ".repeat(ind);
    if (sig.ret.k !== "void" && !this.endsWithReturn(d.body)) out.push(`${pad}return ${d.ret ? this.zero(sig.ret) : "null"};`);
    const chk = [];
    if (this.checked) for (const { v } of ps) { const k = { int: "int", float: "float", bool: "bool", str: "String", arr: "Array", dict: "Dictionary", call: "Callable", pack: "Packed", var: "Variant" }[v.t.k]; if (k) chk.push(`${pad}$ckT(${v.js}, "${k}", ${str(`${s.rel}:${d.line} 引数 ${v.name}`)});`); }
    const open = d.isStatic ? `function ${s.js}$${d.name}(${head}) { // ${s.rel}:${d.line}` : `  ${d.name}(${head}) { // ${s.rel}:${d.line}`;
    return [open, ...(ctx.temps.length ? [`${pad}let ${ctx.temps.join(", ")};`] : []), ...chk, ...out, d.isStatic ? "}" : "  }"].join("\n");
  }

  genScript(s) {
    const out = [`\n// ==== ${s.rel}`];
    const inst = [];
    const ctx = new Ctx(s, { isStatic: false });
    const fields = s.ast.vars.map((v) => {
      const m = s.members.get(v.name);
      const t = this.varType(m);
      const c = v.init === null ? this.zero(t) : arg(this.conv(this.E(v.init, ctx, t), t, s, v.line));
      return `    this.${v.name} = ${c}; // ${v.line}`;
    });
    if (ctx.temps.length) fields.unshift(`    let ${ctx.temps.join(", ")};`);
    for (const f of s.ast.funcs) {
      const code = this.genFunc(s.members.get(f.name));
      if (f.isStatic) out.push(code); else inst.push(code);
    }
    out.push(`var ${s.js}$C = class ${s.js} extends ${s.base ? `${s.base.js}$C` : "GObject"} {`);
    if (fields.length) out.push("  constructor() {", "    super();", ...fields, "  }");
    out.push(...inst, "};");
    // static var
    const st = [];
    const sc = new Ctx(s, { isStatic: true });
    const lines = [];
    for (const v of s.ast.statics) {
      const m = s.members.get(v.name);
      const t = this.varType(m);
      const c = v.init === null ? this.zero(t) : arg(this.conv(this.E(v.init, sc, t), t, s, v.line));
      out.push(`var ${s.js}$${v.name} = ${this.zero(t).startsWith("$") || this.zero(t).startsWith("new") ? "null" : this.zero(t)}; // ${v.line}`);
      lines.push(`  ${s.js}$${v.name} = ${c}; // ${s.rel}:${v.line}`);
    }
    if (s.members.get("_static_init")) lines.push(`  ${s.js}$_static_init();`);
    if (lines.length) st.push(`{ // ${s.rel}`, ...(sc.temps.length ? [`  let ${sc.temps.join(", ")};`] : []), ...lines, "}");
    // 定数は、使われていなくても型と値を確かめておく（外から名前で引かれるため）
    for (const c of s.ast.consts) this.constInfo(s.members.get(c.name));
    return { code: out.join("\n"), statics: st };
  }

  /** スクリプトの物（Script）と実体の原型に、名前で引ける口をつける */
  genTable(s) {
    const out = [];
    const S = `${s.js}$S`;
    const consts = [];
    const stat = [];
    const fv = [];
    const names = [];
    for (const m of s.members.values()) {
      if (m.k === "const") { const e = this.conv(this.constInfo(m), T.VAR, s, m.d.line); consts.push(`${m.d.name}: ${arg(e)}`); }
      if (m.k === "enumv") consts.push(`${[...s.members].find(([, x]) => x === m)[0]}: ${m.v}`);
      if (m.k === "enum") consts.push(`${m.d.name}: ${this.memberRef(m, new Ctx(s, { isStatic: true }), m.d, null).c}`);
      if (m.k === "static") {
        const f = this.varType(m).k === "float";
        const n = `${s.js}$${m.d.name}`;
        const set = this.conv(mk("v", P.ATOM, T.VAR), this.varType(m), s, m.d.line).c;
        stat.push(`${m.d.name}: { get: () => ${f ? `$F(${n})` : n}, set: (v) => { ${n} = ${set}; } }`);
      }
      if (m.k === "func") {
        names.push(m.d.name);
        if (m.d.isStatic) fv.push(`${m.d.name}: ${s.js}$${m.d.name}`);
      }
    }
    out.push(`$script(${S}, ${s.js}$C, ${s.base ? `${s.base.js}$S` : "null"}, { ${consts.join(", ")} }, { ${fv.join(", ")} }, ${str(names)}, ${str(s.ast.vars.filter((v) => this.varType(s.members.get(v.name)).k === "float").map((v) => v.name))}${stat.length ? `, { ${stat.join(", ")} }` : ""});`);
    const vs = [];
    for (const m of s.members.values()) {
      if (m.k !== "func" || !(this.allV || this.needV.has(m.d.name))) continue;
      const a = this.adaptor(m, (x) => (m.d.isStatic ? `${s.js}$${m.d.name}(${x})` : `this.${m.d.name}(${x})`));
      // this を使うので関数の形にする
      const i = a.indexOf(" => ");
      const body = a.slice(i + 4);
      vs.push(`${m.d.name}$v${a.slice(0, i)} ${body.startsWith("{") ? body : `{ return ${body}; }`}`);
    }
    if (vs.length) out.push(`$vtable(${S}, { ${vs.join(", ")} });`);
    for (const [n, c] of this.cbs) if (n.startsWith(`${s.js}$`)) { out.unshift(c); this.cbs.delete(n); }
    return out.join("\n");
  }

  /** play.mjs などの JS から使う口。型は書いてあるとおり（float は素の数） */
  genExport(s) {
    const parts = [`$S: ${s.js}$S`, `$new: (...a) => $new(${s.js}$S, a)`];
    for (const m of s.members.values()) {
      if (m.k === "const") parts.push(`${m.d.name}: ${this.constInfo(m).c}`);
      if (m.k === "static") parts.push(`get ${m.d.name}() { return ${s.js}$${m.d.name}; }`);
      if (m.k === "func" && m.d.isStatic) parts.push(`${m.d.name}: ${s.js}$${m.d.name}`);
    }
    return `  ${str(s.rel)}: { ${parts.join(", ")} },`;
  }
}

// GDScript の字句解析。
// 字下げは記号にせず、各トークンに「行の先頭か（nl）」と「その行の字下げ（ind＝幅、lead＝文字）」を持たせる。
// 括弧の中の改行をどう扱うかは構文解析の側が決める（内包の func が括弧の中で字下げを使うため）。

import { $toFloat } from "./runtime.mjs";

/** 変換できない書き方。ファイル名と行を必ず持つ。 */
export class GdError extends Error {
  constructor(file, line, message) {
    super(`${file}:${line}: ${message}`);
    this.name = "GdError";
    this.file = file;
    this.line = line;
    this.reason = message;
  }
}

export const KEYWORDS = new Set([
  "if", "elif", "else", "for", "while", "match", "when", "break", "continue", "pass", "return",
  "class", "class_name", "extends", "is", "in", "as", "self", "super", "signal", "func", "static",
  "const", "enum", "var", "await", "preload", "assert", "breakpoint", "yield", "namespace", "trait",
  "void", "and", "or", "not", "true", "false", "null", "PI", "TAU", "INF", "NAN",
]);

const OPS = [
  "<<=", ">>=", "**=", "...", "&&", "||", "**", "<<", ">>", "<=", ">=", "==", "!=", "+=", "-=", "*=",
  "/=", "%=", "&=", "|=", "^=", "->", ":=", "..", "+", "-", "*", "/", "%", "&", "|", "^", "~", "<",
  ">", "=", "!", ".", ",", ":", ";", "(", ")", "[", "]", "{", "}", "@", "$", "?",
];

/** このトークンのあとの + と - は、足し算・引き算（エンジンの can_precede_bin_op） */
const beforeBin = (t) => t !== undefined && (["id", "int", "float", "str", "sname", "npath"].includes(t.t) || (t.t === "kw" ? ["self", "true", "false", "null", "PI", "TAU", "INF", "NAN"] : ["]", "}", ")"]).includes(t.v));

const ID_START = /[\p{ID_Start}_]/u;
const ID_PART = /[\p{ID_Continue}_]/u;
const ESC = { n: "\n", t: "\t", r: "\r", a: "\x07", b: "\b", f: "\f", v: "\v", "0": "\0", '"': '"', "'": "'", "\\": "\\" };

/**
 * @returns {{t:string,v:any,line:number,nl:boolean,ind:number,pos:number}[]}
 * t: id / kw / int / float / str / sname / npath / op / eof
 */
export function lex(src, file) {
  const out = [];
  const n = src.length;
  let i = 0;
  let line = 1;
  let atStart = true; // 論理行の先頭
  let ind = 0;
  let lead = ""; // その行の字下げの文字（タブか空白。混ざっていれば mix）
  if (src.charCodeAt(0) === 0xfeff) i = 1;

  const err = (msg, at = line) => { throw new GdError(file, at, msg); };
  const push = (t, v, ln = line, pos = i) => {
    out.push({ t, v, line: ln, nl: atStart, ind, lead, pos });
    atStart = false;
  };

  const readString = (raw) => {
    const q = src[i];
    const startLine = line;
    const triple = src.startsWith(q + q + q, i);
    i += triple ? 3 : 1;
    let s = "";
    for (;;) {
      if (i >= n) err("文字列が閉じていない", startLine);
      const c = src[i];
      if (triple ? src.startsWith(q + q + q, i) : c === q) {
        i += triple ? 3 : 1;
        return s;
      }
      if (c === "\n") {
        if (!triple) err("文字列の途中で改行している", startLine);
        line++;
        s += c;
        i++;
        continue;
      }
      if (c === "\\") {
        const e = src[i + 1];
        if (raw) { s += c + (e ?? ""); if (e === "\n") line++; i += 2; continue; }
        if (e === "\n") { line++; i += 2; continue; }
        if (e === "u" || e === "U") {
          const len = e === "u" ? 4 : 6;
          const hex = src.slice(i + 2, i + 2 + len);
          if (!/^[0-9a-fA-F]+$/.test(hex) || hex.length !== len) err(`文字列の \\${e} の書き方が読めない`);
          s += String.fromCodePoint(parseInt(hex, 16));
          i += 2 + len;
          continue;
        }
        if (!(e in ESC)) err(`文字列の \\${e} は対応していない`);
        s += ESC[e];
        i += 2;
        continue;
      }
      s += c;
      i++;
    }
  };

  while (i < n) {
    if (atStart) {
      // 行の先頭：字下げを数える。空行と注釈だけの行は飛ばす。
      let k = i;
      while (k < n && (src[k] === "\t" || src[k] === " ")) k++;
      if (k >= n) break;
      if (src[k] === "\r" && src[k + 1] === "\n") { i = k + 2; line++; continue; }
      if (src[k] === "\n") { i = k + 1; line++; continue; }
      if (src[k] === "#") {
        while (k < n && src[k] !== "\n") k++;
        i = k;
        if (i < n) { i++; line++; }
        continue;
      }
      ind = k - i;
      lead = src.slice(i, k);
      lead = lead.includes("\t") && lead.includes(" ") ? "mix" : lead[0] ?? "";
      i = k;
    }
    const c = src[i];
    if (c === "\n") { i++; line++; atStart = true; continue; }
    if (c === " " || c === "\t" || c === "\r") { i++; continue; }
    if (c === "#") { while (i < n && src[i] !== "\n") i++; continue; }
    if (c === "\\") {
      let k = i + 1;
      while (src[k] === "\r" || src[k] === " " || src[k] === "\t") k++;
      if (src[k] !== "\n") err("行の続き（\\）のあとに文字がある");
      i = k + 1;
      line++;
      // 続きの行は先頭とみなさない
      continue;
    }
    if (c === '"' || c === "'") {
      const ln = line;
      const pos = i;
      const v = readString(false);
      push("str", v, ln, pos);
      continue;
    }
    if (c === "r" && (src[i + 1] === '"' || src[i + 1] === "'")) {
      const ln = line;
      const pos = i;
      i++;
      push("str", readString(true), ln, pos);
      continue;
    }
    if ((c === "&" || c === "^") && (src[i + 1] === '"' || src[i + 1] === "'")) {
      const ln = line;
      const pos = i;
      i++;
      push(c === "&" ? "sname" : "npath", readString(false), ln, pos);
      continue;
    }
    // 引き算になりえない所の「-5」は、エンジンと同じく、符号ごと1つの数にする（-2 ** 2 は 4、-x ** 2 は -(x ** 2)）
    const signed = (c === "-" || c === "+") && src[i + 1] >= "0" && src[i + 1] <= "9" && !beforeBin(out[out.length - 1]);
    if (signed || (c >= "0" && c <= "9") || (c === "." && src[i + 1] >= "0" && src[i + 1] <= "9")) {
      const pos = i;
      if (signed) i++;
      let m;
      if ((m = /^0[xX][0-9a-fA-F_]+/.exec(src.slice(i, i + 40))) || (m = /^0[bB][01_]+/.exec(src.slice(i, i + 80)))) {
        i += m[0].length;
        push("int", BigInt(m[0].replace(/_/g, "")) * (c === "-" ? -1n : 1n), line, pos);
      } else {
        m = /^(?:[0-9][0-9_]*)?(?:\.(?!\.)[0-9_]*)?(?:[eE][+-]?[0-9_]+)?/.exec(src.slice(i, i + 80));
        const text = m[0].replace(/_/g, "");
        i += m[0].length;
        if (/[.eE]/.test(text)) push("float", $toFloat(c === "-" ? `-${text}` : text), line, pos);
        else push("int", BigInt(text) * (c === "-" ? -1n : 1n), line, pos);
      }
      const last = out[out.length - 1];
      if (last.t === "int" && (last.v > 9223372036854775807n || last.v < -9223372036854775808n)) err("整数が 64bit に入らない");
      if (ID_START.test(src[i] ?? "")) err(`数字の直後に文字がある（${src.slice(pos, i + 1)}）`);
      continue;
    }
    const cp = String.fromCodePoint(src.codePointAt(i));
    if (ID_START.test(cp)) {
      const pos = i;
      let k = i + cp.length;
      while (k < n) {
        const p = String.fromCodePoint(src.codePointAt(k));
        if (!ID_PART.test(p)) break;
        k += p.length;
      }
      const w = src.slice(i, k);
      i = k;
      push(KEYWORDS.has(w) ? "kw" : "id", w, line, pos);
      continue;
    }
    let hit = "";
    for (const op of OPS) if (src.startsWith(op, i)) { hit = op; break; }
    if (hit === "") err(`読めない文字 ${JSON.stringify(cp)}`);
    push("op", hit);
    i += hit.length;
  }
  atStart = true;
  ind = 0;
  push("eof", null);
  return out;
}

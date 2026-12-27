// GDScript の構文解析。優先順位は Godot 4.7 の gdscript_parser.cpp の表と同じ。
// 変換できない書き方は GdError（ファイル名と行つき）で止める。
import { GdError, lex } from "./lexer.mjs";

const P = {
  NONE: 0, ASSIGNMENT: 1, CAST: 2, TERNARY: 3, LOGIC_OR: 4, LOGIC_AND: 5, LOGIC_NOT: 6, CONTENT_TEST: 7,
  COMPARISON: 8, BIT_OR: 9, BIT_XOR: 10, BIT_AND: 11, BIT_SHIFT: 12, ADD: 13, FACTOR: 14, SIGN: 15,
  BIT_NOT: 16, POWER: 17, TYPE_TEST: 18, AWAIT: 19, CALL: 20, ATTRIBUTE: 21, SUBSCRIPT: 22, PRIMARY: 23,
};

const BIN = new Map([
  ["<", P.COMPARISON], ["<=", P.COMPARISON], [">", P.COMPARISON], [">=", P.COMPARISON], ["==", P.COMPARISON],
  ["!=", P.COMPARISON], ["and", P.LOGIC_AND], ["&&", P.LOGIC_AND], ["or", P.LOGIC_OR], ["||", P.LOGIC_OR],
  ["in", P.CONTENT_TEST], ["&", P.BIT_AND], ["|", P.BIT_OR], ["^", P.BIT_XOR], ["<<", P.BIT_SHIFT],
  [">>", P.BIT_SHIFT], ["+", P.ADD], ["-", P.ADD], ["*", P.FACTOR], ["/", P.FACTOR], ["%", P.FACTOR],
  ["**", P.POWER],
]);

const ASSIGN = new Set(["=", "+=", "-=", "*=", "/=", "%=", "**=", "<<=", ">>=", "&=", "|=", "^="]);

export function parse(src, file) {
  return new Parser(lex(src, file), file).script();
}

class Parser {
  constructor(toks, file) {
    this.toks = toks;
    this.p = 0;
    this.file = file;
    this.tok = toks[0];
    this.paren = 0; // 0 より大きい間は改行を無視する
    this.inLambda = 0;
    this.lead = ""; // このファイルの字下げの文字
  }

  /** 字下げの幅。タブと空白が混ざっていれば止める（括弧の中の続きの行は、ここへ来ない） */
  indent(t = this.tok) {
    if (t.ind > 0) {
      if (this.lead === "") this.lead = t.lead;
      if (t.lead === "mix" || t.lead !== this.lead) this.err("字下げにタブと空白が混ざっている", t.line);
    }
    return t.ind;
  }

  err(msg, line = this.tok.line) { throw new GdError(this.file, line, msg); }

  next() {
    const t = this.tok;
    this.tok = this.toks[++this.p] ?? t;
    return t;
  }

  /** 式や文の切れ目（括弧の外の改行・終わり）か */
  eol() { return this.tok.t === "eof" || (this.paren === 0 && this.tok.nl); }

  is(v) { return (this.tok.t === "op" || this.tok.t === "kw") && this.tok.v === v && !this.eol(); }
  /** 改行の直後でもよい照合（ブロックの頭など） */
  isAny(v) { return (this.tok.t === "op" || this.tok.t === "kw") && this.tok.v === v; }
  accept(v) { if (this.is(v)) { this.next(); return true; } return false; }
  expect(v, what = "") {
    if (!this.is(v)) this.err(`「${v}」が要る${what ? `（${what}）` : ""}。ここにあるのは ${this.show()}`);
    return this.next();
  }
  show() { return this.eol() ? "行の終わり" : `「${this.tok.v}」`; }
  ident(what) {
    if (this.tok.t !== "id" || this.eol()) {
      // when / trait などは名前にも使える
      if (this.tok.t === "kw" && ["when", "trait", "namespace"].includes(this.tok.v) && !this.eol()) return this.next().v;
      this.err(`${what}の名前が要る。ここにあるのは ${this.show()}`);
    }
    return this.next().v;
  }

  // ---- 1つのファイル（クラス） ----

  script() {
    const cls = {
      file: this.file, extends: null, className: null, consts: [], vars: [], statics: [], funcs: [], enums: [],
      signals: [], line: 1,
    };
    while (this.tok.t !== "eof") {
      if (!this.tok.nl) this.err(`文の終わりが要る。ここにあるのは ${this.show()}`);
      if (this.tok.ind !== 0) this.err("思わぬ字下げ");
      this.member(cls);
    }
    return cls;
  }

  begin() { // 行の先頭のトークンを、改行を気にせず取る
    const t = this.next();
    return t;
  }

  member(cls) {
    const line = this.tok.line;
    if (this.isAny("@")) {
      this.begin();
      const name = this.ident("注釈");
      const okay = ["tool", "warning_ignore", "warning_ignore_start", "warning_ignore_restore", "static_unload", "icon"];
      if (!okay.includes(name)) this.err(`@${name} は対応していない`, line);
      if (this.is("(")) this.args();
      if (this.eol()) return;
      // 同じ行に続く宣言
      this.memberDecl(cls, line);
      return;
    }
    this.memberDecl(cls, line);
  }

  memberDecl(cls, line) {
    const t = this.begin();
    if (t.t !== "kw") this.err(`クラスの中身として読めない（${t.v}）`, line);
    switch (t.v) {
      case "extends": {
        if (this.tok.t === "str") cls.extends = { path: this.next().v, line };
        else cls.extends = { name: this.typeName(), line };
        break;
      }
      case "class_name":
        cls.className = this.ident("class_name");
        if (this.is("extends")) { this.next(); cls.extends = { name: this.typeName(), line }; }
        break;
      case "const":
        cls.consts.push(this.varDecl(line, true));
        break;
      case "var":
        cls.vars.push(this.varDecl(line, false));
        break;
      case "static": {
        if (this.accept("var")) { const v = this.varDecl(line, false); v.isStatic = true; cls.statics.push(v); break; }
        this.expect("func");
        cls.funcs.push(this.func(line, true));
        return; // 本体が行の終わりまで読んでいる
      }
      case "func":
        cls.funcs.push(this.func(line, false));
        return;
      case "enum":
        cls.enums.push(this.enumDecl(line));
        break;
      case "pass":
        break;
      default:
        this.err(`クラスの直下の「${t.v}」は対応していない`, line);
    }
    this.endStmt();
  }

  typeName() {
    let s = this.ident("型");
    while (this.accept(".")) s += "." + this.ident("型");
    return s;
  }

  /** 型の書き方。{name, args} */
  type() {
    if (this.is("void")) { this.next(); return { name: "void", args: [] }; }
    const name = this.typeName();
    const args = [];
    if (this.is("[")) {
      this.next();
      do args.push(this.type()); while (this.accept(","));
      this.expect("]", "型の [ ]");
    }
    return { name, args };
  }

  varDecl(line, isConst) {
    const name = this.ident(isConst ? "定数" : "変数");
    let type = null;
    let infer = false;
    let init = null;
    if (this.accept(":=")) { infer = true; init = this.expr(); } else {
      if (this.is(":")) {
        this.next();
        if (this.eol()) this.err("var の get / set は対応していない", line);
        if (this.is("=")) { infer = true; } else type = this.type();
      }
      if (this.accept("=")) init = this.expr();
    }
    if (this.is(":")) this.err("var の get / set は対応していない", line);
    if (isConst && init === null) this.err(`const ${name} に値がない`, line);
    return { k: "var", name, type, infer, init, isConst, isStatic: false, line };
  }

  enumDecl(line) {
    let name = null;
    if (this.tok.t === "id" && !this.eol()) name = this.next().v;
    this.expect("{", "enum");
    this.paren++;
    const items = [];
    while (!this.is("}")) {
      const ln = this.tok.line;
      const id = this.ident("enum");
      let value = null;
      if (this.accept("=")) value = this.expr();
      items.push({ name: id, value, line: ln });
      if (!this.accept(",")) break;
    }
    this.paren--;
    if (!this.isAny("}")) this.err("enum の } が要る");
    this.next();
    return { name, items, line };
  }

  params() {
    if (!this.is("(")) this.err("引数の ( が要る");
    this.next();
    const saved = this.paren;
    this.paren = 1;
    const out = [];
    while (!this.is(")")) {
      const line = this.tok.line;
      if (this.is("...")) this.err("可変長の引数（...）は対応していない");
      const name = this.ident("引数");
      let type = null;
      let infer = false;
      let def = null;
      if (this.accept(":=")) { infer = true; def = this.expr(); } else {
        if (this.accept(":")) {
          if (this.is("=")) infer = true; else type = this.type();
        }
        if (this.accept("=")) def = this.expr();
      }
      out.push({ name, type, infer, def, line });
      if (!this.accept(",")) break;
    }
    this.paren = saved;
    if (!this.isAny(")")) this.err("引数の ) が要る");
    this.next();
    return out;
  }

  func(line, isStatic) {
    const name = this.ident("func");
    const params = this.params();
    let ret = null;
    if (this.accept("->")) ret = this.type();
    this.expect(":", "func");
    const body = this.block(0);
    return { k: "func", name, params, ret, body, isStatic, line };
  }

  // ---- 文 ----

  /** 「:」の後ろ。改行していれば字下げの塊、していなければ同じ行の文の並び */
  block(parentInd) {
    const out = [];
    if (!this.tok.nl && this.tok.t !== "eof") {
      for (;;) {
        out.push(this.statement(true));
        if (this.eol() || this.closer()) break;
        if (this.toks[this.p - 1].v === ";") { if (this.eol()) break; continue; }
        break;
      }
      return out;
    }
    const ind = this.indent();
    if (this.tok.t === "eof" || ind <= parentInd) this.err("字下げした中身が要る");
    while (this.tok.t !== "eof" && this.tok.nl && !this.closer() && this.indent() === ind) out.push(this.statement(false));
    if (this.tok.t !== "eof" && this.tok.nl && this.tok.ind > ind && !this.closer()) this.err("思わぬ字下げ");
    if (this.tok.t !== "eof" && !this.tok.nl && !this.closer()) this.err(`文の終わりが要る。ここにあるのは ${this.show()}`);
    return out;
  }

  /** 内包の func の本体を閉じる記号か */
  closer() {
    return this.inLambda > 0 && this.tok.t === "op" && [")", "]", "}", ","].includes(this.tok.v);
  }

  endStmt() {
    if (this.is(";")) { this.next(); return; }
    if (this.eol() || this.closer()) return;
    this.err(`文の終わりが要る。ここにあるのは ${this.show()}`);
  }

  statement(inline) {
    const t = this.tok;
    const line = t.line;
    const ind = t.ind;
    if (t.t === "kw") {
      switch (t.v) {
        case "pass": this.begin(); this.endStmt(); return { k: "pass", line };
        case "break": this.begin(); this.endStmt(); return { k: "break", line };
        case "continue": this.begin(); this.endStmt(); return { k: "continue", line };
        case "return": {
          this.begin();
          const e = this.eol() || this.closer() || this.is(";") ? null : this.expr();
          this.endStmt();
          return { k: "return", e, line };
        }
        case "var": case "const": {
          this.begin();
          const v = this.varDecl(line, t.v === "const");
          this.endStmt();
          return v;
        }
        case "if": this.begin(); return this.ifStmt(line, ind, inline);
        case "for": {
          this.begin();
          const v = this.ident("for");
          let type = null;
          if (this.accept(":")) type = this.type();
          this.expect("in", "for");
          const it = this.expr();
          this.expect(":", "for");
          return { k: "for", v, type, it, body: this.block(ind), line };
        }
        case "while": {
          this.begin();
          const c = this.expr();
          this.expect(":", "while");
          return { k: "while", c, body: this.block(ind), line };
        }
        case "match": {
          // match は名前としても使えるが、文の頭では文とみなす
          this.begin();
          return this.matchStmt(line, ind);
        }
        case "assert": {
          this.begin();
          const args = this.args();
          this.endStmt();
          return { k: "assert", args, line };
        }
        case "breakpoint": case "class": case "signal": case "static": case "enum": case "extends": case "class_name":
          this.err(`関数の中の「${t.v}」は対応していない`);
      }
    }
    if (this.isAny("@")) {
      this.begin();
      const name = this.ident("注釈");
      if (!name.startsWith("warning_ignore")) this.err(`@${name} は対応していない`, line);
      if (this.is("(")) this.args();
      if (this.eol()) return { k: "pass", line };
      return this.statement(inline);
    }
    // 式か代入
    const e = this.exprFrom(P.CAST, true);
    if (this.tok.t === "op" && ASSIGN.has(this.tok.v) && !this.eol()) {
      const op = this.next().v;
      if (!["id", "attr", "idx"].includes(e.k)) this.err("ここには代入できない", line);
      const b = this.expr();
      this.endStmt();
      return { k: "asgn", op, a: e, b, line };
    }
    this.endStmt();
    return { k: "expr", e, line };
  }

  ifStmt(line, ind, inline) {
    const c = this.expr();
    this.expect(":", "if");
    const then = this.block(ind);
    let els = null;
    const t = this.tok;
    if (t.t === "kw" && (t.v === "elif" || t.v === "else") && t.nl && this.indent(t) === ind) {
      if (inline) this.err("1行に書いた if の次の行の else は、どの if のものか決まらない");
      this.begin();
      if (t.v === "elif") els = [this.ifStmt(t.line, ind, inline)];
      else { this.expect(":", "else"); els = this.block(ind); }
    }
    return { k: "if", c, then, els, line };
  }

  matchStmt(line, ind) {
    const e = this.expr();
    this.expect(":", "match");
    if (!this.tok.nl || this.indent() <= ind) this.err("match の中身が要る");
    const aind = this.tok.ind;
    const arms = [];
    while (this.tok.t !== "eof" && this.tok.nl && !this.closer() && this.indent() === aind) {
      const ln = this.tok.line;
      const pats = [];
      // 行の先頭のトークンから読む
      const first = this.toks[this.p];
      const savedNl = first.nl;
      first.nl = false;
      do pats.push(this.pattern()); while (this.accept(","));
      first.nl = savedNl;
      let guard = null;
      if (this.is("when")) { this.next(); guard = this.expr(); }
      this.expect(":", "match の枝");
      arms.push({ pats, guard, body: this.block(aind), line: ln });
    }
    if (this.tok.t !== "eof" && this.tok.nl && this.tok.ind > ind && !this.closer()) this.err("思わぬ字下げ");
    return { k: "match", e, arms, line };
  }

  pattern() {
    const line = this.tok.line;
    if (this.tok.t === "id" && this.tok.v === "_") { this.next(); return { k: "wild", line }; }
    if (this.is("var")) { this.next(); return { k: "bind", name: this.ident("match の変数"), line }; }
    if (this.is("[")) {
      this.next();
      this.paren++;
      const items = [];
      let rest = false;
      while (!this.is("]")) {
        if (this.is("..")) { this.next(); rest = true; } else items.push(this.pattern());
        if (!this.accept(",")) break;
      }
      this.expect("]", "match の配列");
      this.paren--;
      return { k: "parr", items, rest, line };
    }
    if (this.is("{")) {
      this.next();
      this.paren++;
      const items = [];
      let rest = false;
      while (!this.is("}")) {
        if (this.is("..")) { this.next(); rest = true; } else {
          const key = this.expr();
          let pat = null;
          if (this.accept(":")) pat = this.pattern();
          items.push({ key, pat });
        }
        if (!this.accept(",")) break;
      }
      this.expect("}", "match の辞書");
      this.paren--;
      return { k: "pdict", items, rest, line };
    }
    return { k: "pexpr", e: this.expr(), line };
  }

  // ---- 式 ----

  expr() { return this.exprFrom(P.CAST, false); }

  /** 優先順位 prec 以上の式。start なら行の先頭のトークンから読む */
  exprFrom(prec, start) {
    if (!start && this.eol()) this.err("式が要る");
    let left = this.prefix();
    for (;;) {
      if (this.eol()) break;
      const t = this.tok;
      let ip = P.NONE;
      if (t.t === "op" || t.t === "kw") {
        if (BIN.has(t.v)) ip = BIN.get(t.v);
        else if (t.v === "not") ip = P.CONTENT_TEST;
        else if (t.v === "if") ip = P.TERNARY;
        else if (t.v === "as") ip = P.CAST;
        else if (t.v === "is") ip = P.TYPE_TEST;
        else if (t.v === "[") ip = P.SUBSCRIPT;
        else if (t.v === "(") ip = P.CALL;
        else if (t.v === ".") ip = P.ATTRIBUTE;
        else if (t.v === "?") this.err("「?」は対応していない");
      }
      if (ip === P.NONE || ip < prec) break;
      left = this.infix(left, ip);
    }
    return left;
  }

  infix(left, ip) {
    const t = this.next();
    const line = t.line;
    switch (t.v) {
      case "not": {
        this.expect("in", "not in");
        const b = this.exprFrom(P.CONTENT_TEST + 1, false);
        return { k: "un", op: "not", a: { k: "bin", op: "in", a: left, b, line }, line };
      }
      case "if": {
        const c = this.exprFrom(P.TERNARY, false);
        this.expect("else", "A if 条件 else B");
        const b = this.exprFrom(P.TERNARY, false);
        return { k: "tern", c, a: left, b, line };
      }
      case "as": return { k: "as", a: left, type: this.type(), line };
      case "is": {
        const not = this.accept("not");
        return { k: "is", a: left, type: this.type(), not, line };
      }
      case "[": {
        this.paren++;
        const i = this.expr();
        this.paren--;
        this.closeBr("]");
        return { k: "idx", a: left, i, line };
      }
      case "(": {
        const args = this.argsRest();
        return { k: "call", f: left, args, line };
      }
      case ".": {
        if (this.eol()) this.err("「.」の後ろの名前が要る");
        const n = this.tok;
        if (n.t !== "id" && n.t !== "kw") this.err("「.」の後ろの名前が要る");
        this.next();
        return { k: "attr", a: left, name: n.v, line };
      }
      default: {
        const op = t.v === "&&" ? "and" : t.v === "||" ? "or" : t.v;
        const b = this.exprFrom(ip + 1, false);
        return { k: "bin", op, a: left, b, line };
      }
    }
  }

  /** 括弧の中では改行してよいので、閉じ括弧は行の頭でも受ける */
  closeBr(v) {
    if (!this.isAny(v)) this.err(`閉じる「${v}」が要る。ここにあるのは ${this.show()}`);
    this.next();
  }

  args() {
    this.expect("(");
    return this.argsRest();
  }

  argsRest() {
    const out = [];
    this.paren++;
    while (!this.is(")")) {
      out.push(this.expr());
      if (!this.accept(",")) break;
    }
    this.paren--;
    this.closeBr(")");
    return out;
  }

  prefix() {
    const t = this.next();
    const line = t.line;
    switch (t.t) {
      case "int": return { k: "int", v: t.v, line };
      case "float": return { k: "float", v: t.v, line };
      case "str": return { k: "str", v: t.v, line };
      case "sname": return { k: "str", v: t.v, sname: true, line };
      case "npath": this.err("ノードの道（^\"...\"）は対応していない", line); break;
      case "id": return { k: "id", name: t.v, line };
      case "eof": this.err("式が要る", line);
    }
    switch (t.v) {
      case "true": return { k: "bool", v: true, line };
      case "false": return { k: "bool", v: false, line };
      case "null": return { k: "null", line };
      case "PI": case "TAU": case "INF": case "NAN": return { k: "mconst", name: t.v, line };
      case "self": return { k: "self", line };
      case "when": case "trait": case "namespace": return { k: "id", name: t.v, line };
      case "super": {
        if (this.is("(")) { this.next(); return { k: "supercall", name: null, args: this.argsRest(), line }; }
        this.expect(".", "super");
        const name = this.ident("super");
        this.expect("(", "super");
        return { k: "supercall", name, args: this.argsRest(), line };
      }
      case "preload": {
        const a = this.args();
        if (a.length !== 1 || a[0].k !== "str") this.err("preload の中身が文字列の定数でない", line);
        return { k: "preload", path: a[0].v, line };
      }
      case "-": case "+": return { k: "un", op: t.v === "-" ? "neg" : "pos", a: this.exprFrom(P.SIGN, false), line };
      case "~": return { k: "un", op: "~", a: this.exprFrom(P.BIT_NOT, false), line };
      case "not": case "!": return { k: "un", op: "not", a: this.exprFrom(P.LOGIC_NOT, false), line };
      case "(": {
        this.paren++;
        const e = this.expr();
        this.paren--;
        this.closeBr(")");
        return { k: "group", e, line };
      }
      case "[": {
        const els = [];
        this.paren++;
        while (!this.is("]")) {
          els.push(this.expr());
          if (!this.accept(",")) break;
        }
        this.paren--;
        this.closeBr("]");
        return { k: "arr", els, line };
      }
      case "{": {
        const ents = [];
        this.paren++;
        while (!this.is("}")) {
          const ln = this.tok.line;
          // Lua 風（名前 = 値）と Python 風（式 : 値）
          const nx = this.toks[this.p + 1];
          if (this.tok.t === "id" && nx && nx.t === "op" && nx.v === "=") {
            const key = { k: "str", v: this.next().v, line: ln };
            this.next();
            ents.push({ key, val: this.expr(), line: ln });
          } else {
            const key = this.expr();
            this.expect(":", "辞書");
            ents.push({ key, val: this.expr(), line: ln });
          }
          if (!this.accept(",")) break;
        }
        this.paren--;
        this.closeBr("}");
        return { k: "dict", ents, line };
      }
      case "func": return this.lambda(line);
      case "await": case "yield": this.err(`「${t.v}」は対応していない`, line); break;
      case "$": case "%": this.err("ノードの参照（$ と %）は対応していない", line); break;
    }
    this.err(`式として読めない「${t.v}」`, line);
  }

  lambda(line) {
    let name = null;
    if (this.tok.t === "id" && !this.eol()) name = this.next().v;
    const saved = this.paren;
    const params = this.params();
    let ret = null;
    if (this.is("->")) { this.next(); ret = this.type(); }
    this.expect(":", "内包の func");
    this.paren = 0;
    this.inLambda += 1;
    // 本体の字下げは、囲んでいる文より深ければよい（細かい検査は Godot に任せる）
    const body = this.block(-1);
    this.inLambda -= 1;
    this.paren = saved;
    return { k: "lambda", name, params, ret, body, line };
  }
}

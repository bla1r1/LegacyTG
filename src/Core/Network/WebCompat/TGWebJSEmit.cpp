//
// TGWebJSEmit.cpp - ES5 code generator from TGWebJSAST.
// Lowers ES6-ES2023 (let/const, arrows, classes, destructuring, spread/rest,
// defaults, for..of, optional chaining, nullish/logical assign, templates,
// computed keys, ES modules) to strict ES5 compatible with iOS 6 JSC.
//
#include "../TGWebCompat.h"
#include "TGWebJSAST.h"
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

namespace tgjs {

struct Emitter {
	tg_sb_t *out;
	int tmp_id;
	const char *cur_super;
	uint32_t cur_super_len;
	bool in_constructor;
	bool is_module;

	void next_tmp(char buf[16]) {
		snprintf(buf, 16, "_t%d", tmp_id++);
	}

	void emit_ident(const char *s, size_t n) { sb_put(out, s, n); }

	void emit_priv_name(const char *s, size_t n) {
		sb_puts(out, "_tgP_");
		sb_put(out, s, n);
	}

	void emit_num(const char *s, size_t n);
	void emit_str_or_regex(const char *s, size_t n);
	void emit_template_chunk(const char *s, size_t n);
	void emit_stmt(const Node *n);
	void emit_block_inner(const Node *b);
	void emit_expr(const Node *n);
	void emit_func(const Node *fn, bool as_expr, const char *override_name = nullptr, size_t override_len = 0);
	void emit_class(const Node *cls, bool as_expr);
	void emit_pat_assign(const Node *pat, const char *rhs_var, bool is_decl);
	void emit_destructure_expr(const Node *lhs, const Node *rhs);
	void emit_opt_chain(const Node *n, const char *base_tmp);
	void emit_object(const Node *obj);
	void emit_array(const Node *arr);
	void emit_call_or_new(const Node *n, bool is_new);
	void emit_import(const Node *n);
	void emit_export(const Node *n);
	void emit_export_binding_names(const Node *pat);
};

// Check if an AST subtree references `this` (outside nested non-arrow functions).
static bool subtree_uses_this(const Node *n) {
	if (!n) return false;
	if (n->kind == N_LITERAL && n->op == T_THIS) return true;
	if (n->kind == N_FUNC && !(n->flags & F_ARROW)) return false;
	if (subtree_uses_this(n->a) || subtree_uses_this(n->b) ||
	    subtree_uses_this(n->c) || subtree_uses_this(n->d))
		return true;
	for (const Node *c = n->list.head; c; c = c->next)
		if (subtree_uses_this(c)) return true;
	for (const Node *c = n->list2.head; c; c = c->next)
		if (subtree_uses_this(c)) return true;
	return false;
}

static bool has_spread_arg(const NodeList &list) {
	for (const Node *c = list.head; c; c = c->next)
		if (c->kind == N_SPREAD) return true;
	return false;
}

static bool subtree_has_func(const Node *n) {
	if (!n) return false;
	if (n->kind == N_FUNC) return true;
	if (subtree_has_func(n->a) || subtree_has_func(n->b) ||
	    subtree_has_func(n->c) || subtree_has_func(n->d))
		return true;
	for (const Node *c = n->list.head; c; c = c->next)
		if (subtree_has_func(c)) return true;
	for (const Node *c = n->list2.head; c; c = c->next)
		if (subtree_has_func(c)) return true;
	return false;
}

static bool subtree_has_control_flow(const Node *n) {
	if (!n || n->kind == N_FUNC) return false;
	if (n->kind == N_RETURN || n->kind == N_BREAK || n->kind == N_CONTINUE) return true;
	if (subtree_has_control_flow(n->a) || subtree_has_control_flow(n->b) ||
	    subtree_has_control_flow(n->c) || subtree_has_control_flow(n->d))
		return true;
	for (const Node *c = n->list.head; c; c = c->next)
		if (subtree_has_control_flow(c)) return true;
	return false;
}

static bool is_opt_chain(const Node *n) {
	if (!n) return false;
	if ((n->kind == N_MEMBER || n->kind == N_CALL) && (n->flags & F_OPTIONAL))
		return true;
	if (n->kind == N_MEMBER || n->kind == N_CALL)
		return is_opt_chain(n->a);
	return false;
}

static const char *tok_op_str(TokKind k) {
	switch (k){
		case T_PLUS: return "+"; case T_MINUS: return "-";
		case T_STAR: return "*"; case T_SLASH: return "/"; case T_PCT: return "%";
		case T_EQ: return "=="; case T_NEQ: return "!=";
		case T_SEQ: return "==="; case T_SNEQ: return "!==";
		case T_LT: return "<"; case T_LE: return "<=";
		case T_GT: return ">"; case T_GE: return ">=";
		case T_SHL: return "<<"; case T_SHR: return ">>"; case T_USHR: return ">>>";
		case T_BITAND: return "&"; case T_BITOR: return "|"; case T_BITXOR: return "^";
		case T_LAND: return "&&"; case T_LOR: return "||";
		case T_IN: return " in "; case T_INSTANCEOF: return " instanceof ";
		case T_BANG: return "!"; case T_TILDE: return "~";
		case T_TYPEOF: return "typeof "; case T_VOID: return "void ";
		case T_DELETE: return "delete ";
		case T_INC: return "++"; case T_DEC: return "--";
		case T_ASSIGN: return "=";
		case T_PLUS_EQ: return "+="; case T_MINUS_EQ: return "-=";
		case T_STAR_EQ: return "*="; case T_SLASH_EQ: return "/="; case T_PCT_EQ: return "%=";
		case T_SHL_EQ: return "<<="; case T_SHR_EQ: return ">>="; case T_USHR_EQ: return ">>>=";
		case T_AND_EQ: return "&="; case T_OR_EQ: return "|="; case T_XOR_EQ: return "^=";
		default: return "";
	}
}

void Emitter::emit_num(const char *s, size_t n) {
	// Strip numeric separators '_' and BigInt 'n'; convert 0b.../0o... to decimal for iOS 6 JSC.
	char clean[128];
	size_t cl = 0;
	for (size_t i = 0; i < n && cl + 1 < sizeof(clean); i++){
		if (s[i] == '_') continue;
		if (i + 1 == n && s[i] == 'n') continue;
		clean[cl++] = s[i];
	}
	clean[cl] = '\0';
	if (cl > 2 && clean[0] == '0' && (clean[1] == 'b' || clean[1] == 'B' || clean[1] == 'o' || clean[1] == 'O')){
		int base = (clean[1] == 'b' || clean[1] == 'B') ? 2 : 8;
		unsigned long long v = strtoull(clean + 2, nullptr, base);
		char dbuf[32];
		snprintf(dbuf, sizeof(dbuf), "%llu", v);
		sb_puts(out, dbuf);
		return;
	}
	sb_put(out, clean, cl);
}

static void emit_unicode_cp(tg_sb_t *out, unsigned long cp) {
	char buf[16];
	if (cp <= 0xFFFF){
		snprintf(buf, sizeof(buf), "\\u%04lX", cp);
		sb_puts(out, buf);
	} else if (cp <= 0x10FFFF){
		unsigned long u = cp - 0x10000;
		unsigned long hi = 0xD800 + (u >> 10);
		unsigned long lo = 0xDC00 + (u & 0x3FF);
		snprintf(buf, sizeof(buf), "\\u%04lX\\u%04lX", hi, lo);
		sb_puts(out, buf);
	}
}

void Emitter::emit_str_or_regex(const char *s, size_t n) {
	// Lower ES6 \u{XXXXXX} escapes to ES5 \uXXXX / UTF-16 surrogate pairs for iOS 6 JSC.
	for (size_t i = 0; i < n; i++){
		if (s[i] == '\\' && i + 3 < n && s[i + 1] == 'u' && s[i + 2] == '{'){
			size_t j = i + 3;
			unsigned long cp = 0;
			int digits = 0;
			while (j < n && isxdigit((unsigned char)s[j]) && digits < 8){
				char c = s[j++];
				unsigned long d = (c >= '0' && c <= '9') ? (c - '0') :
				                  (c >= 'a' && c <= 'f') ? (c - 'a' + 10) : (c - 'A' + 10);
				cp = (cp << 4) | d;
				digits++;
			}
			if (digits > 0 && j < n && s[j] == '}'){
				emit_unicode_cp(out, cp);
				i = j;
				continue;
			}
		}
		sb_putc(out, s[i]);
	}
}

void Emitter::emit_template_chunk(const char *s, size_t n) {
	// s includes leading ` or } and trailing ` or ${
	size_t start = (n > 0 && (s[0] == '`' || s[0] == '}')) ? 1 : 0;
	size_t end = n;
	if (end > start && s[end - 1] == '`') end--;
	else if (end >= start + 2 && s[end - 2] == '$' && s[end - 1] == '{') end -= 2;

	sb_putc(out, '"');
	for (size_t i = start; i < end; i++){
		char c = s[i];
		if (c == '\\' && i + 1 < end){
			char nx = s[i + 1];
			if (nx == '`' || nx == '$'){
				sb_putc(out, nx);
				i++;
				continue;
			}
			sb_putc(out, '\\');
			sb_putc(out, nx);
			i++;
		} else if (c == '"'){
			sb_puts(out, "\\\"");
		} else if (c == '\n'){
			sb_puts(out, "\\n");
		} else if (c == '\r'){
			sb_puts(out, "\\r");
		} else {
			sb_putc(out, c);
		}
	}
	sb_putc(out, '"');
}

void Emitter::emit_pat_assign(const Node *pat, const char *rhs_var, bool is_decl) {
	if (!pat) return;
	if (pat->kind == N_IDENT){
		if (is_decl) sb_puts(out, "var ");
		emit_ident(pat->text, pat->text_len);
		sb_putc(out, '=');
		sb_puts(out, rhs_var);
		sb_putc(out, ';');
		return;
	}
	if (pat->kind == N_ASSIGN_PAT){
		char t[16];
		next_tmp(t);
		sb_puts(out, "var "); sb_puts(out, t); sb_putc(out, '='); sb_puts(out, rhs_var);
		sb_puts(out, "===void 0?("); emit_expr(pat->b); sb_puts(out, "):"); sb_puts(out, rhs_var); sb_putc(out, ';');
		emit_pat_assign(pat->a, t, is_decl);
		return;
	}
	if (pat->kind == N_ARRAY_PAT){
		int idx = 0;
		for (const Node *el = pat->list.head; el; el = el->next, idx++){
			if (el->kind == N_EMPTY) continue;
			char t[16];
			next_tmp(t);
			if (el->kind == N_REST){
				sb_puts(out, "var "); sb_puts(out, t);
				sb_puts(out, "=Array.prototype.slice.call("); sb_puts(out, rhs_var);
				char nbuf[16]; snprintf(nbuf, sizeof(nbuf), ",%d);", idx);
				sb_puts(out, nbuf);
				emit_pat_assign(el->a, t, is_decl);
				break;
			}
			sb_puts(out, "var "); sb_puts(out, t); sb_putc(out, '=');
			sb_puts(out, rhs_var);
			char ibuf[16]; snprintf(ibuf, sizeof(ibuf), "[%d];", idx);
			sb_puts(out, ibuf);
			emit_pat_assign(el, t, is_decl);
		}
		return;
	}
	if (pat->kind == N_OBJ_PAT){
		// Collect excluded keys if there's a ...rest property
		for (const Node *pp = pat->list.head; pp; pp = pp->next){
			char t[16];
			next_tmp(t);
			if (pp->kind == N_REST){
				sb_puts(out, "var "); sb_puts(out, t);
				sb_puts(out, "=__tgObjRest("); sb_puts(out, rhs_var); sb_puts(out, ",[");
				bool first = true;
				for (const Node *k = pat->list.head; k && k != pp; k = k->next){
					if (k->kind != N_PROP_PAT) continue;
					if (!first) sb_putc(out, ',');
					first = false;
					if (k->flags & F_COMPUTED){
						sb_puts(out, "String("); emit_expr(k->a); sb_putc(out, ')');
					} else if (k->op == T_STR){
						sb_put(out, k->text, k->text_len);
					} else {
						sb_putc(out, '"'); sb_put(out, k->text, k->text_len); sb_putc(out, '"');
					}
				}
				sb_puts(out, "]);");
				emit_pat_assign(pp->a, t, is_decl);
				break;
			}
			sb_puts(out, "var "); sb_puts(out, t); sb_putc(out, '='); sb_puts(out, rhs_var);
			if (pp->flags & F_COMPUTED){
				sb_putc(out, '['); emit_expr(pp->a); sb_putc(out, ']');
			} else if (pp->op == T_STR || pp->op == T_NUM){
				sb_putc(out, '['); sb_put(out, pp->text, pp->text_len); sb_putc(out, ']');
			} else {
				sb_putc(out, '.'); sb_put(out, pp->text, pp->text_len);
			}
			sb_putc(out, ';');
			if (pp->c){
				sb_puts(out, "if("); sb_puts(out, t); sb_puts(out, "===void 0)");
				sb_puts(out, t); sb_puts(out, "=("); emit_expr(pp->c); sb_puts(out, ");");
			}
			emit_pat_assign(pp->b, t, is_decl);
		}
	}
}

void Emitter::emit_destructure_expr(const Node *lhs, const Node *rhs) {
	// Convert N_ARRAY / N_OBJECT assignment target into an ES5 IIFE returning rhs
	char rt[16];
	next_tmp(rt);
	sb_puts(out, "(function("); sb_puts(out, rt); sb_puts(out, "){");
	if (lhs->kind == N_ARRAY){
		int idx = 0;
		for (const Node *el = lhs->list.head; el; el = el->next, idx++){
			if (el->kind == N_EMPTY) continue;
			if (el->kind == N_SPREAD){
				emit_expr(el->a);
				sb_puts(out, "=Array.prototype.slice.call("); sb_puts(out, rt);
				char nb[16]; snprintf(nb, sizeof(nb), ",%d);", idx);
				sb_puts(out, nb);
				break;
			}
			if (el->kind == N_ASSIGN && el->op == T_ASSIGN){
				char et[16]; next_tmp(et);
				sb_puts(out, "var "); sb_puts(out, et); sb_putc(out, '='); sb_puts(out, rt);
				char ib[16]; snprintf(ib, sizeof(ib), "[%d];", idx); sb_puts(out, ib);
				emit_expr(el->a); sb_putc(out, '='); sb_puts(out, et);
				sb_puts(out, "===void 0?("); emit_expr(el->b); sb_puts(out, "):"); sb_puts(out, et); sb_putc(out, ';');
			} else {
				emit_expr(el); sb_putc(out, '='); sb_puts(out, rt);
				char ib[16]; snprintf(ib, sizeof(ib), "[%d];", idx); sb_puts(out, ib);
			}
		}
	} else if (lhs->kind == N_OBJECT){
		for (const Node *pp = lhs->list.head; pp; pp = pp->next){
			if (pp->flags & F_SPREAD){
				emit_expr(pp->b); sb_puts(out, "=__tgObjRest("); sb_puts(out, rt); sb_puts(out, ",[]);");
				break;
			}
			char pt[16]; next_tmp(pt);
			sb_puts(out, "var "); sb_puts(out, pt); sb_putc(out, '='); sb_puts(out, rt);
			if (pp->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(pp->a); sb_putc(out, ']'); }
			else { sb_putc(out, '.'); sb_put(out, pp->text, pp->text_len); }
			sb_putc(out, ';');
			if (pp->b && pp->b->kind == N_ASSIGN_PAT){
				emit_expr(pp->b->a); sb_putc(out, '='); sb_puts(out, pt);
				sb_puts(out, "===void 0?("); emit_expr(pp->b->b); sb_puts(out, "):"); sb_puts(out, pt); sb_putc(out, ';');
			} else if (pp->b){
				emit_expr(pp->b); sb_putc(out, '='); sb_puts(out, pt); sb_putc(out, ';');
			}
		}
	}
	sb_puts(out, "return "); sb_puts(out, rt); sb_puts(out, ";})(");
	emit_expr(rhs);
	sb_putc(out, ')');
}

void Emitter::emit_func(const Node *fn, bool as_expr, const char *override_name, size_t override_len) {
	bool is_arrow = (fn->flags & F_ARROW) != 0;
	bool bind_this = is_arrow && subtree_uses_this(fn->a);
	if (bind_this) sb_putc(out, '(');
	sb_puts(out, "function");
	if (override_name && override_len > 0){
		sb_putc(out, ' ');
		sb_put(out, override_name, override_len);
	} else if (fn->text && fn->text_len > 0 && !is_arrow){
		sb_putc(out, ' ');
		sb_put(out, fn->text, fn->text_len);
	}
	sb_putc(out, '(');

	// Emit simple param names; destructured/rest params get synthetic names lowered in body prologue
	struct ParamLower { const Node *p; char syn[16]; int idx; };
	ParamLower lowers[64];
	int nlow = 0;
	int pidx = 0;
	bool first = true;
	for (const Node *p = fn->list.head; p; p = p->next, pidx++){
		if (p->flags & F_SPREAD){
			if (nlow < 64){
				lowers[nlow].p = p;
				lowers[nlow].syn[0] = '\0';
				lowers[nlow].idx = pidx;
				nlow++;
			}
			break;
		}
		if (!first) sb_putc(out, ',');
		first = false;
		if (p->a && p->a->kind == N_IDENT){
			emit_ident(p->a->text, p->a->text_len);
			if (p->b && nlow < 64){
				lowers[nlow].p = p;
				size_t cp = p->a->text_len < 15 ? p->a->text_len : 15;
				memcpy(lowers[nlow].syn, p->a->text, cp);
				lowers[nlow].syn[cp] = '\0';
				lowers[nlow].idx = pidx;
				nlow++;
			}
		} else {
			char syn[16];
			next_tmp(syn);
			sb_puts(out, syn);
			if (nlow < 64){
				lowers[nlow].p = p;
				strcpy(lowers[nlow].syn, syn);
				lowers[nlow].idx = pidx;
				nlow++;
			}
		}
	}
	sb_puts(out, "){");

	// Parameter prologue (defaults, destructuring, rest)
	for (int i = 0; i < nlow; i++){
		const Node *p = lowers[i].p;
		if (p->flags & F_SPREAD){
			char rt[16];
			next_tmp(rt);
			sb_puts(out, "var "); sb_puts(out, rt);
			char sl[48]; snprintf(sl, sizeof(sl), "=Array.prototype.slice.call(arguments,%d);", lowers[i].idx);
			sb_puts(out, sl);
			emit_pat_assign(p->a, rt, true);
		} else if (p->a && p->a->kind == N_IDENT){
			sb_puts(out, "if("); emit_ident(p->a->text, p->a->text_len);
			sb_puts(out, "===void 0)"); emit_ident(p->a->text, p->a->text_len);
			sb_puts(out, "=("); emit_expr(p->b); sb_puts(out, ");");
		} else {
			if (p->b){
				sb_puts(out, "if("); sb_puts(out, lowers[i].syn);
				sb_puts(out, "===void 0)"); sb_puts(out, lowers[i].syn);
				sb_puts(out, "=("); emit_expr(p->b); sb_puts(out, ");");
			}
			emit_pat_assign(p->a, lowers[i].syn, true);
		}
	}

	if (fn->flags & F_ASYNC){
		emit_async_body(fn, out, &tmp_id);
	} else if (fn->flags & F_EXPR_BODY){
		sb_puts(out, "return (");
		emit_expr(fn->a);
		sb_puts(out, ");");
	} else if (fn->a){
		emit_block_inner(fn->a);
	}

	sb_putc(out, '}');
	if (bind_this) sb_puts(out, ".bind(this))");
	(void)as_expr;
}

void Emitter::emit_class(const Node *cls, bool as_expr) {
	char cname_buf[32];
	const char *cname = cls->text;
	size_t clen = cls->text_len;
	if (!cname || clen == 0){
		next_tmp(cname_buf);
		cname = cname_buf;
		clen = strlen(cname_buf);
	}

	const char *saved_super = cur_super;
	uint32_t saved_super_len = cur_super_len;
	char sup_tmp[16] = {};

	if (as_expr) sb_puts(out, "(function(");
	else { sb_puts(out, "var "); sb_put(out, cname, clen); sb_puts(out, "=(function("); }

	if (cls->a){
		next_tmp(sup_tmp);
		sb_puts(out, sup_tmp);
		cur_super = sup_tmp;
		cur_super_len = (uint32_t)strlen(sup_tmp);
	} else {
		cur_super = nullptr;
		cur_super_len = 0;
	}
	sb_puts(out, "){");

	// Find constructor
	const Node *ctor = nullptr;
	for (const Node *m = cls->list.head; m; m = m->next){
		if (!(m->flags & F_STATIC) && m->op != T_ASSIGN && m->text_len == 11 &&
		    memcmp(m->text, "constructor", 11) == 0){
			ctor = m;
			break;
		}
	}

	// Emit constructor function (injecting instance field initializers)
	bool saved_ctor = in_constructor;
	in_constructor = true;
	auto emit_instance_fields = [&](const char *target) {
		for (const Node *m = cls->list.head; m; m = m->next){
			if (!(m->flags & F_STATIC) && m->op == T_ASSIGN){
				sb_puts(out, target);
				if (m->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(m->a); sb_putc(out, ']'); }
				else if (m->flags & F_PRIVATE){ sb_putc(out, '.'); emit_priv_name(m->text, m->text_len); }
				else { sb_putc(out, '.'); sb_put(out, m->text, m->text_len); }
				sb_putc(out, '=');
				if (m->b) emit_expr(m->b); else sb_puts(out, "void 0");
				sb_putc(out, ';');
			}
		}
	};
	if (ctor && ctor->b){
		// Emit explicit constructor with instance fields prepended (or after super())
		sb_puts(out, "function "); sb_put(out, cname, clen); sb_putc(out, '(');
		bool f = true;
		int pidx = 0;
		for (const Node *p = ctor->b->list.head; p; p = p->next, pidx++){
			if (p->flags & F_SPREAD) break;
			if (!f) sb_putc(out, ','); f = false;
			if (p->a && p->a->kind == N_IDENT) emit_ident(p->a->text, p->a->text_len);
			else { char syn[16]; next_tmp(syn); sb_puts(out, syn); }
		}
		sb_puts(out, "){");
		pidx = 0;
		for (const Node *p = ctor->b->list.head; p; p = p->next, pidx++){
			if (p->flags & F_SPREAD){
				char rt[16]; next_tmp(rt);
				sb_puts(out, "var "); sb_puts(out, rt);
				char sl[48]; snprintf(sl, sizeof(sl), "=Array.prototype.slice.call(arguments,%d);", pidx);
				sb_puts(out, sl);
				emit_pat_assign(p->a, rt, true);
				break;
			}
			if (p->b && p->a && p->a->kind == N_IDENT){
				sb_puts(out, "if("); emit_ident(p->a->text, p->a->text_len);
				sb_puts(out, "===void 0)"); emit_ident(p->a->text, p->a->text_len);
				sb_puts(out, "=("); emit_expr(p->b); sb_puts(out, ");");
			}
		}
		emit_instance_fields("this");
		if (ctor->b->a) emit_block_inner(ctor->b->a);
		sb_putc(out, '}');
	} else {
		sb_puts(out, "function "); sb_put(out, cname, clen); sb_puts(out, "(){");
		if (cur_super){
			sb_puts(out, "var _self="); sb_put(out, cur_super, cur_super_len);
			sb_puts(out, ".apply(this,arguments)||this;");
		}
		emit_instance_fields(cur_super ? "_self" : "this");
		if (cur_super) sb_puts(out, "return _self;");
		sb_putc(out, '}');
	}
	in_constructor = saved_ctor;

	if (cur_super){
		sb_puts(out, "__tgInherits("); sb_put(out, cname, clen);
		sb_putc(out, ','); sb_put(out, cur_super, cur_super_len); sb_puts(out, ");");
	}

	// Emit methods, getters/setters, static fields, static blocks
	for (const Node *m = cls->list.head; m; m = m->next){
		if (m == ctor) continue;
		if (m->op == T_LBRACE && (m->flags & F_STATIC)){
			sb_puts(out, "(function(){");
			emit_block_inner(m->b);
			sb_puts(out, "}).call("); sb_put(out, cname, clen); sb_puts(out, ");");
			continue;
		}
		if (m->op == T_ASSIGN){
			if (!(m->flags & F_STATIC)) continue; // instance fields handled in ctor
			sb_put(out, cname, clen);
			if (m->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(m->a); sb_putc(out, ']'); }
			else if (m->flags & F_PRIVATE){ sb_putc(out, '.'); emit_priv_name(m->text, m->text_len); }
			else { sb_putc(out, '.'); sb_put(out, m->text, m->text_len); }
			sb_putc(out, '=');
			if (m->b) emit_expr(m->b); else sb_puts(out, "void 0");
			sb_putc(out, ';');
			continue;
		}
		bool is_static = (m->flags & F_STATIC) != 0;
		if (m->flags & (F_GETTER | F_SETTER)){
			sb_puts(out, "Object.defineProperty(");
			sb_put(out, cname, clen);
			if (!is_static) sb_puts(out, ".prototype");
			sb_putc(out, ',');
			if (m->flags & F_COMPUTED) emit_expr(m->a);
			else { sb_putc(out, '"'); sb_put(out, m->text, m->text_len); sb_putc(out, '"'); }
			sb_puts(out, (m->flags & F_GETTER) ? ",{get:" : ",{set:");
			emit_func(m->b, true);
			sb_puts(out, ",configurable:true});");
		} else {
			sb_put(out, cname, clen);
			if (!is_static) sb_puts(out, ".prototype");
			if (m->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(m->a); sb_putc(out, ']'); }
			else if (m->flags & F_PRIVATE){ sb_putc(out, '.'); emit_priv_name(m->text, m->text_len); }
			else if (m->op == T_STR || m->op == T_NUM){ sb_putc(out, '['); sb_put(out, m->text, m->text_len); sb_putc(out, ']'); }
			else { sb_putc(out, '.'); sb_put(out, m->text, m->text_len); }
			sb_putc(out, '=');
			emit_func(m->b, true);
			sb_putc(out, ';');
		}
	}

	sb_puts(out, "return "); sb_put(out, cname, clen); sb_puts(out, ";})(");
	if (cls->a) emit_expr(cls->a);
	sb_putc(out, ')');
	if (!as_expr) sb_putc(out, ';');

	cur_super = saved_super;
	cur_super_len = saved_super_len;
}

void Emitter::emit_opt_chain(const Node *n, const char *base_tmp) {
	// Flatten optional chain recursively: ((_t = base) == null ? void 0 : _t.prop)
	if (n->kind == N_MEMBER){
		char t[16];
		next_tmp(t);
		if (n->flags & F_OPTIONAL){
			sb_puts(out, "(("); sb_puts(out, t); sb_putc(out, '=');
			if (is_opt_chain(n->a)) emit_opt_chain(n->a, nullptr);
			else emit_expr(n->a);
			sb_puts(out, ")==null?void 0:");
			sb_puts(out, t);
			if (n->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(n->b); sb_putc(out, ']'); }
			else if (n->flags & F_PRIVATE){ sb_putc(out, '.'); emit_priv_name(n->text, n->text_len); }
			else { sb_putc(out, '.'); sb_put(out, n->text, n->text_len); }
			sb_putc(out, ')');
		} else {
			sb_puts(out, "(("); sb_puts(out, t); sb_putc(out, '=');
			emit_opt_chain(n->a, nullptr);
			sb_puts(out, ")==null?void 0:");
			sb_puts(out, t);
			if (n->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(n->b); sb_putc(out, ']'); }
			else { sb_putc(out, '.'); sb_put(out, n->text, n->text_len); }
			sb_putc(out, ')');
		}
		(void)base_tmp;
		return;
	}
	if (n->kind == N_CALL){
		char t[16];
		next_tmp(t);
		sb_puts(out, "(("); sb_puts(out, t); sb_putc(out, '=');
		if (is_opt_chain(n->a)) emit_opt_chain(n->a, nullptr);
		else emit_expr(n->a);
		sb_puts(out, ")==null?void 0:");
		sb_puts(out, t);
		if (has_spread_arg(n->list)){
			sb_puts(out, ".apply(void 0,__tgSpread(");
			bool first = true;
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				if (!first) sb_putc(out, ',');
				first = false;
				if (arg->kind == N_SPREAD){ sb_puts(out, "{__tgS:1,v:"); emit_expr(arg->a); sb_putc(out, '}'); }
				else emit_expr(arg);
			}
			sb_puts(out, ")))");
		} else {
			sb_putc(out, '(');
			bool first = true;
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				if (!first) sb_putc(out, ',');
				first = false;
				emit_expr(arg);
			}
			sb_puts(out, "))");
		}
		return;
	}
	emit_expr(n);
}

void Emitter::emit_object(const Node *obj) {
	bool needs_assign = false;
	for (const Node *p = obj->list.head; p; p = p->next){
		if (p->flags & (F_SPREAD | F_COMPUTED)){ needs_assign = true; break; }
	}
	if (!needs_assign){
		sb_putc(out, '{');
		bool first = true;
		for (const Node *p = obj->list.head; p; p = p->next){
			if (!first) sb_putc(out, ',');
			first = false;
			if (p->flags & F_GETTER) sb_puts(out, "get ");
			else if (p->flags & F_SETTER) sb_puts(out, "set ");
			sb_put(out, p->text, p->text_len);
			if (p->flags & (F_GETTER | F_SETTER)){
				// ES5 supports `get foo(){}` natively on iOS 6!
				sb_putc(out, '(');
				bool fp = true;
				for (const Node *pm = p->b->list.head; pm; pm = pm->next){
					if (!fp) sb_putc(out, ',');
					fp = false;
					emit_ident(pm->a->text, pm->a->text_len);
				}
				sb_puts(out, "){");
				emit_block_inner(p->b->a);
				sb_putc(out, '}');
			} else {
				sb_putc(out, ':');
				emit_expr(p->b);
			}
		}
		sb_putc(out, '}');
		return;
	}

	// Lower object spread & computed keys via IIFE + Object.assign
	char ot[16];
	next_tmp(ot);
	sb_puts(out, "(function(){var "); sb_puts(out, ot); sb_puts(out, "={};");
	for (const Node *p = obj->list.head; p; p = p->next){
		if (p->flags & F_SPREAD){
			sb_puts(out, "Object.assign("); sb_puts(out, ot); sb_putc(out, ',');
			emit_expr(p->b); sb_puts(out, ");");
		} else if (p->flags & F_COMPUTED){
			sb_puts(out, ot); sb_putc(out, '['); emit_expr(p->a); sb_puts(out, "]=");
			emit_expr(p->b); sb_putc(out, ';');
		} else {
			sb_puts(out, ot);
			if (p->op == T_STR || p->op == T_NUM){ sb_putc(out, '['); sb_put(out, p->text, p->text_len); sb_putc(out, ']'); }
			else { sb_putc(out, '.'); sb_put(out, p->text, p->text_len); }
			sb_putc(out, '=');
			emit_expr(p->b); sb_putc(out, ';');
		}
	}
	sb_puts(out, "return "); sb_puts(out, ot); sb_puts(out, ";})()");
}

void Emitter::emit_array(const Node *arr) {
	if (!has_spread_arg(arr->list)){
		sb_putc(out, '[');
		bool first = true;
		for (const Node *el = arr->list.head; el; el = el->next){
			if (!first) sb_putc(out, ',');
			first = false;
			if (el->kind != N_EMPTY) emit_expr(el);
			else if (!el->next) sb_putc(out, ','); // trailing hole
		}
		sb_putc(out, ']');
		return;
	}
	sb_puts(out, "__tgSpread(");
	bool first = true;
	for (const Node *el = arr->list.head; el; el = el->next){
		if (!first) sb_putc(out, ',');
		first = false;
		if (el->kind == N_SPREAD){ sb_puts(out, "{__tgS:1,v:"); emit_expr(el->a); sb_putc(out, '}'); }
		else if (el->kind == N_EMPTY) sb_puts(out, "void 0");
		else emit_expr(el);
	}
	sb_putc(out, ')');
}

void Emitter::emit_call_or_new(const Node *n, bool is_new) {
	// super(...) inside constructor
	if (!is_new && n->a && n->a->kind == N_LITERAL && n->a->op == T_SUPER && cur_super){
		sb_put(out, cur_super, cur_super_len);
		if (has_spread_arg(n->list)){
			sb_puts(out, ".apply(this,__tgSpread(");
			bool f = true;
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				if (!f) sb_putc(out, ','); f = false;
				if (arg->kind == N_SPREAD){ sb_puts(out, "{__tgS:1,v:"); emit_expr(arg->a); sb_putc(out, '}'); }
				else emit_expr(arg);
			}
			sb_puts(out, "))");
		} else {
			sb_puts(out, ".call(this");
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				sb_putc(out, ','); emit_expr(arg);
			}
			sb_putc(out, ')');
		}
		return;
	}
	// super.method(...)
	if (!is_new && n->a && n->a->kind == N_MEMBER && n->a->a &&
	    n->a->a->kind == N_LITERAL && n->a->a->op == T_SUPER && cur_super){
		sb_put(out, cur_super, cur_super_len);
		sb_puts(out, ".prototype");
		if (n->a->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(n->a->b); sb_putc(out, ']'); }
		else { sb_putc(out, '.'); sb_put(out, n->a->text, n->a->text_len); }
		sb_puts(out, ".call(this");
		for (const Node *arg = n->list.head; arg; arg = arg->next){
			sb_putc(out, ','); emit_expr(arg);
		}
		sb_putc(out, ')');
		return;
	}

	if (is_new){
		if (has_spread_arg(n->list)){
			sb_puts(out, "new (Function.prototype.bind.apply(");
			emit_expr(n->a);
			sb_puts(out, ",__tgSpread(null");
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				sb_putc(out, ',');
				if (arg->kind == N_SPREAD){ sb_puts(out, "{__tgS:1,v:"); emit_expr(arg->a); sb_putc(out, '}'); }
				else emit_expr(arg);
			}
			sb_puts(out, ")))()");
			return;
		}
		sb_puts(out, "new ");
		bool wrap = (n->a && (n->a->kind == N_CALL || n->a->kind == N_FUNC || n->a->kind == N_CLASS));
		if (wrap) sb_putc(out, '(');
		emit_expr(n->a);
		if (wrap) sb_putc(out, ')');
		sb_putc(out, '(');
		bool f = true;
		for (const Node *arg = n->list.head; arg; arg = arg->next){
			if (!f) sb_putc(out, ','); f = false;
			emit_expr(arg);
		}
		sb_putc(out, ')');
		return;
	}

	if (has_spread_arg(n->list)){
		if (n->a && n->a->kind == N_MEMBER){
			char ct[16]; next_tmp(ct);
			sb_puts(out, "(function("); sb_puts(out, ct); sb_puts(out, "){return ");
			sb_puts(out, ct);
			if (n->a->flags & F_COMPUTED){ sb_putc(out, '['); emit_expr(n->a->b); sb_putc(out, ']'); }
			else { sb_putc(out, '.'); sb_put(out, n->a->text, n->a->text_len); }
			sb_puts(out, ".apply("); sb_puts(out, ct); sb_puts(out, ",__tgSpread(");
			bool f = true;
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				if (!f) sb_putc(out, ','); f = false;
				if (arg->kind == N_SPREAD){ sb_puts(out, "{__tgS:1,v:"); emit_expr(arg->a); sb_putc(out, '}'); }
				else emit_expr(arg);
			}
			sb_puts(out, "));})(");
			emit_expr(n->a->a);
			sb_putc(out, ')');
		} else {
			emit_expr(n->a);
			sb_puts(out, ".apply(void 0,__tgSpread(");
			bool f = true;
			for (const Node *arg = n->list.head; arg; arg = arg->next){
				if (!f) sb_putc(out, ','); f = false;
				if (arg->kind == N_SPREAD){ sb_puts(out, "{__tgS:1,v:"); emit_expr(arg->a); sb_putc(out, '}'); }
				else emit_expr(arg);
			}
			sb_puts(out, "))");
		}
		return;
	}

	bool wrap = (n->a && (n->a->kind == N_FUNC || n->a->kind == N_CLASS));
	if (wrap) sb_putc(out, '(');
	emit_expr(n->a);
	if (wrap) sb_putc(out, ')');
	sb_putc(out, '(');
	bool f = true;
	for (const Node *arg = n->list.head; arg; arg = arg->next){
		if (!f) sb_putc(out, ','); f = false;
		emit_expr(arg);
	}
	sb_putc(out, ')');
}

void Emitter::emit_import(const Node *n) {
	if (n->list.count == 0){
		sb_puts(out, "__tgReq("); sb_put(out, n->text, n->text_len); sb_puts(out, ");");
		return;
	}
	char mt[16]; next_tmp(mt);
	sb_puts(out, "var "); sb_puts(out, mt); sb_puts(out, "=__tgReq(");
	sb_put(out, n->text, n->text_len); sb_puts(out, ");");
	for (const Node *sp = n->list.head; sp; sp = sp->next){
		sb_puts(out, "var "); emit_ident(sp->text, sp->text_len); sb_putc(out, '=');
		if (sp->flags & F_SPREAD){
			sb_puts(out, mt);
		} else if (sp->flags & F_DEFAULT){
			sb_puts(out, mt); sb_puts(out, ".default");
		} else {
			sb_puts(out, mt); sb_putc(out, '.');
			emit_ident(sp->a->text, sp->a->text_len);
		}
		sb_putc(out, ';');
	}
}

void Emitter::emit_export_binding_names(const Node *pat) {
	if (!pat) return;
	if (pat->kind == N_IDENT){
		sb_puts(out, "__tgExp."); emit_ident(pat->text, pat->text_len);
		sb_putc(out, '='); emit_ident(pat->text, pat->text_len); sb_putc(out, ';');
		return;
	}
	if (pat->kind == N_ASSIGN_PAT || pat->kind == N_REST){
		emit_export_binding_names(pat->a);
		return;
	}
	if (pat->kind == N_PROP_PAT){
		emit_export_binding_names(pat->b);
		return;
	}
	for (const Node *c = pat->list.head; c; c = c->next)
		emit_export_binding_names(c);
}

void Emitter::emit_export(const Node *n) {
	if (n->flags & F_DEFAULT){
		if (n->a && (n->a->kind == N_FUNC || n->a->kind == N_CLASS) && n->a->text_len > 0){
			emit_stmt(n->a);
			sb_puts(out, "__tgExp.default=");
			emit_ident(n->a->text, n->a->text_len);
			sb_putc(out, ';');
		} else {
			sb_puts(out, "__tgExp.default=(");
			emit_expr(n->a);
			sb_puts(out, ");");
		}
		return;
	}
	if (n->flags & F_SPREAD){
		char mt[16]; next_tmp(mt);
		sb_puts(out, "var "); sb_puts(out, mt); sb_puts(out, "=__tgReq(");
		sb_put(out, n->text, n->text_len); sb_puts(out, ");");
		if (n->a){
			sb_puts(out, "__tgExp."); emit_ident(n->a->text, n->a->text_len);
			sb_putc(out, '='); sb_puts(out, mt); sb_putc(out, ';');
		} else {
			sb_puts(out, "for(var _k in "); sb_puts(out, mt);
			sb_puts(out, ")if(_k!=='default')__tgExp[_k]="); sb_puts(out, mt); sb_puts(out, "[_k];");
		}
		return;
	}
	if (n->list.count > 0){
		if (n->text && n->text_len > 0){
			char mt[16]; next_tmp(mt);
			sb_puts(out, "var "); sb_puts(out, mt); sb_puts(out, "=__tgReq(");
			sb_put(out, n->text, n->text_len); sb_puts(out, ");");
			for (const Node *sp = n->list.head; sp; sp = sp->next){
				sb_puts(out, "__tgExp."); emit_ident(sp->text, sp->text_len);
				sb_putc(out, '='); sb_puts(out, mt); sb_putc(out, '.');
				emit_ident(sp->a->text, sp->a->text_len); sb_putc(out, ';');
			}
		} else {
			for (const Node *sp = n->list.head; sp; sp = sp->next){
				sb_puts(out, "__tgExp."); emit_ident(sp->text, sp->text_len);
				sb_putc(out, '='); emit_ident(sp->a->text, sp->a->text_len); sb_putc(out, ';');
			}
		}
		return;
	}
	if (n->a){
		emit_stmt(n->a);
		if (n->a->kind == N_VAR_DECL){
			for (const Node *it = n->a->list.head; it; it = it->next)
				emit_export_binding_names(it->a);
		} else if ((n->a->kind == N_FUNC || n->a->kind == N_CLASS) && n->a->text_len > 0){
			sb_puts(out, "__tgExp."); emit_ident(n->a->text, n->a->text_len);
			sb_putc(out, '='); emit_ident(n->a->text, n->a->text_len); sb_putc(out, ';');
		}
	}
}

void Emitter::emit_expr(const Node *n) {
	if (!n) return;
	switch (n->kind){
		case N_IDENT:
			emit_ident(n->text, n->text_len);
			break;
		case N_LITERAL:
			if (n->op == T_NUM) emit_num(n->text, n->text_len);
			else if (n->op == T_STR || n->op == T_REGEX) emit_str_or_regex(n->text, n->text_len);
			else sb_put(out, n->text, n->text_len);
			break;
		case N_ARRAY:
			emit_array(n);
			break;
		case N_OBJECT:
			emit_object(n);
			break;
		case N_FUNC:
			emit_func(n, true);
			break;
		case N_CLASS:
			emit_class(n, true);
			break;
		case N_TEMPLATE: {
			sb_putc(out, '(');
			const Node *q = n->list.head;
			const Node *e = n->list2.head;
			bool first = true;
			while (q){
				if (!first) sb_putc(out, '+');
				first = false;
				emit_template_chunk(q->text, q->text_len);
				if (e){
					sb_puts(out, "+(");
					emit_expr(e);
					sb_putc(out, ')');
					e = e->next;
				}
				q = q->next;
			}
			sb_putc(out, ')');
			break;
		}
		case N_TAGGED_TMPL: {
			emit_expr(n->a);
			sb_puts(out, "([");
			bool f = true;
			for (const Node *q = n->list.head; q; q = q->next){
				if (!f) sb_putc(out, ','); f = false;
				emit_template_chunk(q->text, q->text_len);
			}
			sb_putc(out, ']');
			for (const Node *e = n->list2.head; e; e = e->next){
				sb_putc(out, ',');
				emit_expr(e);
			}
			sb_putc(out, ')');
			break;
		}
		case N_MEMBER:
			if (is_opt_chain(n)){
				emit_opt_chain(n, nullptr);
			} else {
				bool wrap = (n->a && (n->a->kind == N_LITERAL && n->a->op == T_NUM));
				if (wrap) sb_putc(out, '(');
				emit_expr(n->a);
				if (wrap) sb_putc(out, ')');
				if (n->flags & F_COMPUTED){
					sb_putc(out, '['); emit_expr(n->b); sb_putc(out, ']');
				} else if (n->flags & F_PRIVATE){
					sb_putc(out, '.'); emit_priv_name(n->text, n->text_len);
				} else {
					sb_putc(out, '.'); sb_put(out, n->text, n->text_len);
				}
			}
			break;
		case N_CALL:
			if (is_opt_chain(n)) emit_opt_chain(n, nullptr);
			else emit_call_or_new(n, false);
			break;
		case N_NEW:
			emit_call_or_new(n, true);
			break;
		case N_UNARY:
			if (n->op == T_PLUS || n->op == T_MINUS) sb_putc(out, ' ');
			sb_puts(out, tok_op_str(n->op));
			sb_putc(out, '('); emit_expr(n->a); sb_putc(out, ')');
			break;
		case N_UPDATE:
			if (n->flags & F_PREFIX){ sb_puts(out, tok_op_str(n->op)); emit_expr(n->a); }
			else { emit_expr(n->a); sb_puts(out, tok_op_str(n->op)); }
			break;
		case N_BINARY:
			if (n->op == T_QQUESTION){
				char t[16]; next_tmp(t);
				sb_puts(out, "(("); sb_puts(out, t); sb_putc(out, '='); emit_expr(n->a);
				sb_puts(out, ")!=null?"); sb_puts(out, t); sb_puts(out, ":("); emit_expr(n->b); sb_puts(out, "))");
			} else if (n->op == T_EXP){
				sb_puts(out, "Math.pow("); emit_expr(n->a); sb_putc(out, ','); emit_expr(n->b); sb_putc(out, ')');
			} else {
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, tok_op_str(n->op)); emit_expr(n->b); sb_putc(out, ')');
			}
			break;
		case N_ASSIGN:
			if (n->op == T_ASSIGN && n->a && (n->a->kind == N_ARRAY || n->a->kind == N_OBJECT)){
				emit_destructure_expr(n->a, n->b);
			} else if (n->op == T_NULLISH_EQ){
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, "!=null?"); emit_expr(n->a);
				sb_puts(out, ":("); emit_expr(n->a); sb_puts(out, "=("); emit_expr(n->b); sb_puts(out, ")))");
			} else if (n->op == T_LOR_EQ){
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, "||("); emit_expr(n->a);
				sb_puts(out, "=("); emit_expr(n->b); sb_puts(out, ")))");
			} else if (n->op == T_LAND_EQ){
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, "&&("); emit_expr(n->a);
				sb_puts(out, "=("); emit_expr(n->b); sb_puts(out, ")))");
			} else if (n->op == T_EXP_EQ){
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, "=Math.pow(");
				emit_expr(n->a); sb_putc(out, ','); emit_expr(n->b); sb_puts(out, "))");
			} else {
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, tok_op_str(n->op)); emit_expr(n->b); sb_putc(out, ')');
			}
			break;
		case N_COND:
			sb_putc(out, '('); emit_expr(n->a); sb_putc(out, '?');
			emit_expr(n->b); sb_putc(out, ':'); emit_expr(n->c); sb_putc(out, ')');
			break;
		case N_SEQ: {
			sb_putc(out, '(');
			bool f = true;
			for (const Node *c = n->list.head; c; c = c->next){
				if (!f) sb_putc(out, ','); f = false;
				emit_expr(c);
			}
			sb_putc(out, ')');
			break;
		}
		case N_AWAIT:
			// Fallback if await appears outside async lowering
			emit_expr(n->a);
			break;
		case N_YIELD:
			if (n->a) emit_expr(n->a);
			else sb_puts(out, "void 0");
			break;
		case N_IMPORT_CALL:
			sb_puts(out, "__tgMod.imp("); emit_expr(n->a);
			sb_puts(out, is_module ? ",__tgMeta.url)" : ")");
			break;
		case N_IMPORT_META:
			sb_puts(out, is_module ? "__tgMeta" : "{url:(typeof location!=='undefined'?location.href:'')}");
			break;
		default:
			break;
	}
}

void Emitter::emit_block_inner(const Node *b) {
	if (!b) return;
	for (const Node *s = b->list.head; s; s = s->next)
		emit_stmt(s);
}

void Emitter::emit_stmt(const Node *n) {
	if (!n) return;
	switch (n->kind){
		case N_EMPTY:
			sb_putc(out, ';');
			break;
		case N_BLOCK:
			sb_putc(out, '{');
			emit_block_inner(n);
			sb_putc(out, '}');
			break;
		case N_EXPR_STMT:
			// iOS 6-8 WebKit exposes DOM [PutForwards] attrs (e.g. el.style) as readonly
			// own-properties, causing strict-mode assignments to throw TypeError.
			// On iOS 10+ [PutForwards] is native, so preserve "use strict".
			if (tg_web_compat_ios_version() < 1000 &&
			    n->a && n->a->kind == N_LITERAL && n->a->op == T_STR && n->a->text_len == 12 &&
			    (memcmp(n->a->text, "\"use strict\"", 12) == 0 ||
			     memcmp(n->a->text, "'use strict'", 12) == 0)){
				break;
			}
			if (n->a && (n->a->kind == N_FUNC || n->a->kind == N_OBJECT || n->a->kind == N_CLASS)){
				sb_putc(out, '('); emit_expr(n->a); sb_puts(out, ");");
			} else {
				emit_expr(n->a); sb_putc(out, ';');
			}
			break;
		case N_VAR_DECL: {
			for (const Node *it = n->list.head; it; it = it->next){
				if (it->a && it->a->kind == N_IDENT){
					sb_puts(out, "var "); emit_ident(it->a->text, it->a->text_len);
					if (it->b){ sb_putc(out, '='); emit_expr(it->b); }
					sb_putc(out, ';');
				} else if (it->a){
					char vt[16]; next_tmp(vt);
					sb_puts(out, "var "); sb_puts(out, vt); sb_putc(out, '=');
					if (it->b) emit_expr(it->b); else sb_puts(out, "void 0");
					sb_putc(out, ';');
					emit_pat_assign(it->a, vt, true);
				}
			}
			break;
		}
		case N_FUNC:
			emit_func(n, false);
			break;
		case N_CLASS:
			emit_class(n, false);
			break;
		case N_IF:
			sb_puts(out, "if("); emit_expr(n->a); sb_putc(out, ')');
			emit_stmt(n->b);
			if (n->c){ sb_puts(out, "else "); emit_stmt(n->c); }
			break;
		case N_WHILE:
			sb_puts(out, "while("); emit_expr(n->a); sb_putc(out, ')');
			emit_stmt(n->b);
			break;
		case N_DO_WHILE:
			sb_puts(out, "do{");
			if (n->a && n->a->kind == N_BLOCK) emit_block_inner(n->a);
			else emit_stmt(n->a);
			sb_puts(out, "}while("); emit_expr(n->b); sb_puts(out, ");");
			break;
		case N_FOR: {
			bool capture_let = (tg_web_compat_ios_version() < 1000 &&
			                    n->a && n->a->kind == N_VAR_DECL &&
			                    (n->a->flags & (F_LET | F_CONST)) &&
			                    n->a->list.count == 1 &&
			                    n->a->list.head->a && n->a->list.head->a->kind == N_IDENT &&
			                    subtree_has_func(n->d) && !subtree_has_control_flow(n->d));
			const char *kw = (tg_web_compat_ios_version() >= 1000 && n->a && n->a->kind == N_VAR_DECL &&
			                  (n->a->flags & F_LET)) ? "let " : "var ";
			sb_puts(out, "for(");
			if (n->a){
				if (n->a->kind == N_VAR_DECL){
					sb_puts(out, kw);
					bool f = true;
					for (const Node *it = n->a->list.head; it; it = it->next){
						if (!f) sb_putc(out, ','); f = false;
						if (it->a && it->a->kind == N_IDENT){
							emit_ident(it->a->text, it->a->text_len);
							if (it->b){ sb_putc(out, '='); emit_expr(it->b); }
						}
					}
				} else {
					emit_expr(n->a);
				}
			}
			sb_putc(out, ';');
			if (n->b) emit_expr(n->b);
			sb_putc(out, ';');
			if (n->c) emit_expr(n->c);
			sb_putc(out, ')');
			if (capture_let){
				const Node *id = n->a->list.head->a;
				sb_puts(out, "(function("); emit_ident(id->text, id->text_len); sb_puts(out, "){");
				if (n->d && n->d->kind == N_BLOCK) emit_block_inner(n->d);
				else emit_stmt(n->d);
				sb_puts(out, "})("); emit_ident(id->text, id->text_len); sb_puts(out, ");");
			} else {
				emit_stmt(n->d);
			}
			break;
		}
		case N_FOR_IN:
			sb_puts(out, "for(");
			if (n->a && n->a->kind == N_VAR_DECL && n->a->list.head && n->a->list.head->a){
				sb_puts(out, "var ");
				const Node *lhs = n->a->list.head->a;
				emit_ident(lhs->text, lhs->text_len);
			} else {
				emit_expr(n->a);
			}
			sb_puts(out, " in "); emit_expr(n->b); sb_putc(out, ')');
			emit_stmt(n->c);
			break;
		case N_FOR_OF: {
			char itv[16], stv[16];
			next_tmp(itv); next_tmp(stv);
			sb_puts(out, "for(var "); sb_puts(out, itv); sb_puts(out, "=__tgIter(");
			emit_expr(n->b); sb_puts(out, "),"); sb_puts(out, stv);
			sb_puts(out, ";!("); sb_puts(out, stv); sb_putc(out, '='); sb_puts(out, itv);
			sb_puts(out, ".next()).done;){");
			char val_ref[24];
			snprintf(val_ref, sizeof(val_ref), "%s.value", stv);
			if (n->a && n->a->kind == N_VAR_DECL && n->a->list.head)
				emit_pat_assign(n->a->list.head->a, val_ref, true);
			else if (n->a)
				emit_pat_assign(n->a, val_ref, false);
			if (n->c && n->c->kind == N_BLOCK) emit_block_inner(n->c);
			else emit_stmt(n->c);
			sb_putc(out, '}');
			break;
		}
		case N_SWITCH:
			sb_puts(out, "switch("); emit_expr(n->a); sb_puts(out, "){");
			for (const Node *cs = n->list.head; cs; cs = cs->next){
				if (cs->flags & F_DEFAULT) sb_puts(out, "default:");
				else { sb_puts(out, "case "); emit_expr(cs->a); sb_putc(out, ':'); }
				for (const Node *st = cs->list.head; st; st = st->next)
					emit_stmt(st);
			}
			sb_putc(out, '}');
			break;
		case N_TRY:
			sb_puts(out, "try");
			emit_stmt(n->a);
			if (n->c){
				sb_puts(out, "catch(");
				if ((n->flags & F_OPTIONAL) || !n->b){
					sb_puts(out, "__tgE)");
					emit_stmt(n->c);
				} else if (n->b->kind == N_IDENT){
					emit_ident(n->b->text, n->b->text_len);
					sb_putc(out, ')');
					emit_stmt(n->c);
				} else {
					char ct[16]; next_tmp(ct);
					sb_puts(out, ct); sb_puts(out, "){");
					emit_pat_assign(n->b, ct, true);
					emit_block_inner(n->c);
					sb_putc(out, '}');
				}
			}
			if (n->d){ sb_puts(out, "finally"); emit_stmt(n->d); }
			break;
		case N_RETURN:
			sb_puts(out, "return");
			if (n->a){ sb_putc(out, ' '); emit_expr(n->a); }
			sb_putc(out, ';');
			break;
		case N_THROW:
			sb_puts(out, "throw "); emit_expr(n->a); sb_putc(out, ';');
			break;
		case N_BREAK:
			sb_puts(out, "break");
			if (n->text_len > 0){ sb_putc(out, ' '); sb_put(out, n->text, n->text_len); }
			sb_putc(out, ';');
			break;
		case N_CONTINUE:
			sb_puts(out, "continue");
			if (n->text_len > 0){ sb_putc(out, ' '); sb_put(out, n->text, n->text_len); }
			sb_putc(out, ';');
			break;
		case N_LABELED:
			sb_put(out, n->text, n->text_len); sb_putc(out, ':');
			emit_stmt(n->a);
			break;
		case N_WITH:
			sb_puts(out, "with("); emit_expr(n->a); sb_putc(out, ')');
			emit_stmt(n->b);
			break;
		case N_DEBUGGER:
			sb_puts(out, "debugger;");
			break;
		case N_IMPORT:
			emit_import(n);
			break;
		case N_EXPORT:
			emit_export(n);
			break;
		default:
			break;
	}
}

static void collect_module_deps(const Node *root, tg_sb_t *out) {
	sb_putc(out, '[');
	bool first = true;
	for (const Node *s = root->list.head; s; s = s->next){
		if ((s->kind == N_IMPORT || s->kind == N_EXPORT) && s->text && s->text_len > 0){
			if (!first) sb_putc(out, ',');
			first = false;
			sb_put(out, s->text, s->text_len);
		}
	}
	sb_putc(out, ']');
}

// Hoisted temp declarations inside a generated buffer aren't needed if we declare
// `_t0.._tN` at program/module top so strict mode never throws ReferenceError.
bool emit_es5(const Node *root, bool is_module, int wrap_module_mode, tg_sb_t *out) {
	if (!root) return false;
	tg_sb_t body;
	sb_init(&body, 512);

	Emitter em;
	em.out = &body;
	em.tmp_id = 0;
	em.cur_super = nullptr;
	em.cur_super_len = 0;
	em.in_constructor = false;
	em.is_module = is_module;

	for (const Node *s = root->list.head; s; s = s->next)
		em.emit_stmt(s);

	if (body.oom){
		free(body.data);
		return false;
	}

	if (is_module && wrap_module_mode == 1){
		sb_puts(out, "__tgMod.def(null,");
		collect_module_deps(root, out);
		sb_puts(out, ",function(__tgReq,__tgExp,__tgMeta){");
	} else if (is_module && wrap_module_mode == 2){
		sb_puts(out, "__tgMod.inline(");
		collect_module_deps(root, out);
		sb_puts(out, ",function(__tgReq,__tgExp,__tgMeta){");
	}
	if (em.tmp_id > 0){
		sb_puts(out, "var ");
		for (int i = 0; i < em.tmp_id; i++){
			if (i > 0) sb_putc(out, ',');
			char tb[16];
			snprintf(tb, sizeof(tb), "_t%d", i);
			sb_puts(out, tb);
		}
		sb_putc(out, ';');
	}
	sb_put(out, body.data, body.len);
	if (is_module && (wrap_module_mode == 1 || wrap_module_mode == 2)){
		sb_puts(out, "});");
	}
	free(body.data);
	return !out->oom;
}

// Helper exposed for TGWebJSAsync.cpp to emit arbitrary sub-expressions/statements
void emit_sub_expr(const Node *n, tg_sb_t *out, int *tmp_counter) {
	Emitter em = { out, *tmp_counter, nullptr, 0, false, false };
	em.emit_expr(n);
	*tmp_counter = em.tmp_id;
}

void emit_sub_stmt(const Node *n, tg_sb_t *out, int *tmp_counter) {
	Emitter em = { out, *tmp_counter, nullptr, 0, false, false };
	em.emit_stmt(n);
	*tmp_counter = em.tmp_id;
}

} // namespace tgjs

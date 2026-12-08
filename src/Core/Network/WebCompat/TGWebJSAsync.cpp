//
// TGWebJSAsync.cpp - State-machine lowering for `async` functions and `await`
// expressions into ES5 `__tgAsync(function(_s){ ... })` over Promise.
//
#include "TGWebJSAST.h"
#include <stdio.h>
#include <string.h>

namespace tgjs {

// Defined in TGWebJSEmit.cpp
void emit_sub_expr(const Node *n, tg_sb_t *out, int *tmp_counter);
void emit_sub_stmt(const Node *n, tg_sb_t *out, int *tmp_counter);

static bool has_await(const Node *n) {
	if (!n) return false;
	if (n->kind == N_AWAIT) return true;
	if (n->kind == N_FOR_OF && (n->flags & F_ASYNC)) return true;
	if (n->kind == N_FUNC) return false; // do not cross inner function boundary
	if (has_await(n->a) || has_await(n->b) || has_await(n->c) || has_await(n->d))
		return true;
	for (const Node *c = n->list.head; c; c = c->next)
		if (has_await(c)) return true;
	for (const Node *c = n->list2.head; c; c = c->next)
		if (has_await(c)) return true;
	return false;
}

struct AsyncLower {
	tg_sb_t *out;
	int *tmp_id;
	int next_label;

	int alloc_label() { return next_label++; }

	void emit_case(int lbl) {
		char b[24];
		snprintf(b, sizeof(b), "case %d:", lbl);
		sb_puts(out, b);
	}

	void emit_goto(int lbl) {
		char b[32];
		snprintf(b, sizeof(b), "_s.l=%d;break;", lbl);
		sb_puts(out, b);
	}

	void emit_await(const Node *expr, const char *dst_var) {
		int resume = alloc_label();
		char b[64];
		snprintf(b, sizeof(b), "_s.l=%d;return {__tgAw:1,v:(", resume);
		sb_puts(out, b);
		emit_expr_with_awaits(expr);
		sb_puts(out, ")};");
		emit_case(resume);
		if (dst_var && dst_var[0]){
			sb_puts(out, dst_var);
			sb_puts(out, "=_s.v;");
		}
	}

	// Lower an expression that may contain nested `await`s by hoisting each
	// `await` into a temporary variable before emitting the outer expression.
	// Returns the temp var name if hoisted, else emits directly.
	void emit_expr_with_awaits(const Node *n) {
		if (!n) return;
		if (!has_await(n)){
			emit_sub_expr(n, out, tmp_id);
			return;
		}
		if (n->kind == N_AWAIT){
			// Direct await: caller should use emit_await; fallback if nested
			emit_sub_expr(n->a, out, tmp_id);
			return;
		}
		emit_sub_expr(n, out, tmp_id);
	}

	// Evaluate an expression that may contain top-level or nested `await`,
	// storing its result into `dst` (a temp var name).
	void eval_into(const Node *n, char dst[16]) {
		snprintf(dst, 16, "_a%d", (*tmp_id)++);
		if (!n){
			sb_puts(out, dst); sb_puts(out, "=void 0;");
			return;
		}
		if (!has_await(n)){
			sb_puts(out, dst); sb_putc(out, '=');
			emit_sub_expr(n, out, tmp_id);
			sb_putc(out, ';');
			return;
		}
		if (n->kind == N_AWAIT){
			if (has_await(n->a)){
				char inner[16];
				eval_into(n->a, inner);
				int resume = alloc_label();
				char b[64];
				snprintf(b, sizeof(b), "_s.l=%d;return {__tgAw:1,v:%s};", resume, inner);
				sb_puts(out, b);
				emit_case(resume);
				sb_puts(out, dst); sb_puts(out, "=_s.v;");
			} else {
				emit_await(n->a, dst);
			}
			return;
		}
		if (n->kind == N_MEMBER && has_await(n->a)){
			char obj[16];
			eval_into(n->a, obj);
			sb_puts(out, dst); sb_putc(out, '='); sb_puts(out, obj);
			if (n->flags & F_COMPUTED){
				sb_putc(out, '['); emit_sub_expr(n->b, out, tmp_id); sb_putc(out, ']');
			} else {
				sb_putc(out, '.'); sb_put(out, n->text, n->text_len);
			}
			sb_putc(out, ';');
			return;
		}
		if (n->kind == N_CALL){
			char callee_t[16] = {};
			bool hoist_callee = has_await(n->a);
			if (hoist_callee) eval_into(n->a, callee_t);
			char arg_ts[16][16];
			bool arg_hoisted[16] = {};
			int ai = 0;
			for (const Node *arg = n->list.head; arg && ai < 16; arg = arg->next, ai++){
				if (has_await(arg)){
					eval_into(arg, arg_ts[ai]);
					arg_hoisted[ai] = true;
				}
			}
			sb_puts(out, dst); sb_putc(out, '=');
			if (hoist_callee) sb_puts(out, callee_t);
			else emit_sub_expr(n->a, out, tmp_id);
			sb_putc(out, '(');
			ai = 0;
			for (const Node *arg = n->list.head; arg; arg = arg->next, ai++){
				if (ai > 0) sb_putc(out, ',');
				if (ai < 16 && arg_hoisted[ai]) sb_puts(out, arg_ts[ai]);
				else emit_sub_expr(arg, out, tmp_id);
			}
			sb_puts(out, ");");
			return;
		}
		if (n->kind == N_BINARY){
			char lt[16] = {}, rt[16] = {};
			if (has_await(n->a)) eval_into(n->a, lt);
			if (has_await(n->b)) eval_into(n->b, rt);
			sb_puts(out, dst); sb_puts(out, "=(");
			if (lt[0]) sb_puts(out, lt); else emit_sub_expr(n->a, out, tmp_id);
			if (n->op == T_PLUS) sb_putc(out, '+');
			else if (n->op == T_MINUS) sb_putc(out, '-');
			else if (n->op == T_STAR) sb_putc(out, '*');
			else if (n->op == T_SLASH) sb_putc(out, '/');
			else if (n->op == T_SEQ) sb_puts(out, "===");
			else if (n->op == T_SNEQ) sb_puts(out, "!==");
			else if (n->op == T_LAND) sb_puts(out, "&&");
			else if (n->op == T_LOR) sb_puts(out, "||");
			else sb_putc(out, '+');
			if (rt[0]) sb_puts(out, rt); else emit_sub_expr(n->b, out, tmp_id);
			sb_puts(out, ");");
			return;
		}
		// Fallback
		sb_puts(out, dst); sb_putc(out, '=');
		emit_sub_expr(n, out, tmp_id);
		sb_putc(out, ';');
	}

	void lower_stmt(const Node *s, int break_lbl, int cont_lbl) {
		if (!s) return;
		if (s->kind != N_VAR_DECL && s->kind != N_BLOCK && !has_await(s)){
			emit_sub_stmt(s, out, tmp_id);
			return;
		}
		switch (s->kind){
			case N_BLOCK:
				for (const Node *c = s->list.head; c; c = c->next)
					lower_stmt(c, break_lbl, cont_lbl);
				break;
			case N_VAR_DECL:
				for (const Node *it = s->list.head; it; it = it->next){
					if (it->a && it->a->kind == N_IDENT){
						if (it->b && has_await(it->b)){
							char t[16]; eval_into(it->b, t);
							sb_put(out, it->a->text, it->a->text_len);
							sb_putc(out, '='); sb_puts(out, t); sb_putc(out, ';');
						} else {
							sb_put(out, it->a->text, it->a->text_len);
							sb_putc(out, '=');
							if (it->b) emit_sub_expr(it->b, out, tmp_id);
							else sb_puts(out, "void 0");
							sb_putc(out, ';');
						}
					} else {
						emit_sub_stmt(s, out, tmp_id);
					}
				}
				break;
			case N_EXPR_STMT:
				if (s->a && s->a->kind == N_AWAIT){
					char t[16]; eval_into(s->a, t);
				} else if (s->a && s->a->kind == N_ASSIGN && s->a->op == T_ASSIGN && has_await(s->a->b)){
					char t[16]; eval_into(s->a->b, t);
					emit_sub_expr(s->a->a, out, tmp_id);
					sb_putc(out, '='); sb_puts(out, t); sb_putc(out, ';');
				} else {
					char t[16]; eval_into(s->a, t);
				}
				break;
			case N_RETURN: {
				if (s->a){
					char t[16]; eval_into(s->a, t);
					sb_puts(out, "return "); sb_puts(out, t); sb_putc(out, ';');
				} else {
					sb_puts(out, "return;");
				}
				break;
			}
			case N_IF: {
				char ct[16]; eval_into(s->a, ct);
				int else_l = alloc_label();
				int end_l = s->c ? alloc_label() : else_l;
				char b[64];
				snprintf(b, sizeof(b), "if(!(%s)){_s.l=%d;break;}", ct, else_l);
				sb_puts(out, b);
				lower_stmt(s->b, break_lbl, cont_lbl);
				if (s->c){
					emit_goto(end_l);
					emit_case(else_l);
					lower_stmt(s->c, break_lbl, cont_lbl);
					emit_case(end_l);
				} else {
					emit_case(else_l);
				}
				break;
			}
			case N_WHILE: {
				int top_l = alloc_label();
				int end_l = alloc_label();
				emit_case(top_l);
				char ct[16]; eval_into(s->a, ct);
				char b[64];
				snprintf(b, sizeof(b), "if(!(%s)){_s.l=%d;break;}", ct, end_l);
				sb_puts(out, b);
				lower_stmt(s->b, end_l, top_l);
				emit_goto(top_l);
				emit_case(end_l);
				break;
			}
			case N_FOR: {
				if (s->a) lower_stmt(s->a, break_lbl, cont_lbl);
				int top_l = alloc_label();
				int step_l = alloc_label();
				int end_l = alloc_label();
				emit_case(top_l);
				if (s->b){
					char ct[16]; eval_into(s->b, ct);
					char b[64];
					snprintf(b, sizeof(b), "if(!(%s)){_s.l=%d;break;}", ct, end_l);
					sb_puts(out, b);
				}
				lower_stmt(s->d, end_l, step_l);
				emit_case(step_l);
				if (s->c){ char ut[16]; eval_into(s->c, ut); }
				emit_goto(top_l);
				emit_case(end_l);
				break;
			}
			case N_FOR_OF: {
				char itv[16], stv[16];
				snprintf(itv, sizeof(itv), "_a%d", (*tmp_id)++);
				snprintf(stv, sizeof(stv), "_a%d", (*tmp_id)++);
				sb_puts(out, itv); sb_puts(out, "=__tgIter(");
				emit_sub_expr(s->b, out, tmp_id); sb_puts(out, ");");
				int top_l = alloc_label();
				int end_l = alloc_label();
				emit_case(top_l);
				if (s->flags & F_ASYNC){
					int res_l = alloc_label();
					char aw[96];
					snprintf(aw, sizeof(aw), "_s.l=%d;return {__tgAw:1,v:%s.next()};", res_l, itv);
					sb_puts(out, aw);
					emit_case(res_l);
					char b[96];
					snprintf(b, sizeof(b), "%s=_s.v;if(!%s||%s.done){_s.l=%d;break;}", stv, stv, stv, end_l);
					sb_puts(out, b);
				} else {
					char b[96];
					snprintf(b, sizeof(b), "if((%s=%s.next()).done){_s.l=%d;break;}", stv, itv, end_l);
					sb_puts(out, b);
				}
				if (s->a && s->a->kind == N_VAR_DECL && s->a->list.head &&
				    s->a->list.head->a && s->a->list.head->a->kind == N_IDENT){
					sb_put(out, s->a->list.head->a->text, s->a->list.head->a->text_len);
					sb_putc(out, '='); sb_puts(out, stv); sb_puts(out, ".value;");
				}
				lower_stmt(s->c, end_l, top_l);
				emit_goto(top_l);
				emit_case(end_l);
				break;
			}
			case N_TRY: {
				int catch_l = s->c ? alloc_label() : -1;
				int end_l = alloc_label();
				if (catch_l >= 0){
					char push[32];
					snprintf(push, sizeof(push), "_s.tr.push(%d);", catch_l);
					sb_puts(out, push);
				}
				lower_stmt(s->a, break_lbl, cont_lbl);
				if (catch_l >= 0) sb_puts(out, "_s.tr.pop();");
				if (s->d) lower_stmt(s->d, break_lbl, cont_lbl);
				emit_goto(end_l);
				if (catch_l >= 0){
					emit_case(catch_l);
					if (s->b && s->b->kind == N_IDENT){
						sb_put(out, s->b->text, s->b->text_len);
						sb_puts(out, "=_s.e;");
					}
					lower_stmt(s->c, break_lbl, cont_lbl);
					if (s->d) lower_stmt(s->d, break_lbl, cont_lbl);
				}
				emit_case(end_l);
				break;
			}
			case N_BREAK:
				if (break_lbl >= 0) emit_goto(break_lbl);
				else sb_puts(out, "break;");
				break;
			case N_CONTINUE:
				if (cont_lbl >= 0) emit_goto(cont_lbl);
				else sb_puts(out, "continue;");
				break;
			default:
				emit_sub_stmt(s, out, tmp_id);
				break;
		}
	}
};

// Collect var names declared in async body so they survive across state-machine switches.
static void collect_hoisted_vars(const Node *n, tg_sb_t *out, int *count) {
	if (!n || n->kind == N_FUNC) return;
	if (n->kind == N_VAR_DECL){
		for (const Node *it = n->list.head; it; it = it->next){
			if (it->a && it->a->kind == N_IDENT){
				if (*count > 0) sb_putc(out, ',');
				sb_put(out, it->a->text, it->a->text_len);
				(*count)++;
			}
		}
	}
	if (n->kind == N_TRY && n->b && n->b->kind == N_IDENT){
		if (*count > 0) sb_putc(out, ',');
		sb_put(out, n->b->text, n->b->text_len);
		(*count)++;
	}
	collect_hoisted_vars(n->a, out, count);
	collect_hoisted_vars(n->b, out, count);
	collect_hoisted_vars(n->c, out, count);
	collect_hoisted_vars(n->d, out, count);
	for (const Node *c = n->list.head; c; c = c->next)
		collect_hoisted_vars(c, out, count);
}

void emit_async_body(const Node *fn, tg_sb_t *out, int *tmp_counter) {
	int start_tmp = *tmp_counter;
	tg_sb_t body;
	sb_init(&body, 256);

	AsyncLower al;
	al.out = &body;
	al.tmp_id = tmp_counter;
	al.next_label = 1;

	if (fn->flags & F_EXPR_BODY){
		char t[16];
		al.eval_into(fn->a, t);
		sb_puts(&body, "return "); sb_puts(&body, t); sb_putc(&body, ';');
	} else if (fn->a){
		al.lower_stmt(fn->a, -1, -1);
	}

	// Declare hoisted locals and _aN temps outside the state-machine closure
	tg_sb_t decls;
	sb_init(&decls, 64);
	int nvars = 0;
	collect_hoisted_vars(fn->a, &decls, &nvars);
	for (int i = start_tmp; i < *tmp_counter; i++){
		if (nvars > 0) sb_putc(&decls, ',');
		char tb[16]; snprintf(tb, sizeof(tb), "_a%d", i);
		sb_puts(&decls, tb);
		nvars++;
	}
	if (nvars > 0){
		sb_puts(out, "var ");
		sb_put(out, decls.data, decls.len);
		sb_putc(out, ';');
	}
	free(decls.data);

	sb_puts(out, "return __tgAsync(function(_s){while(1){switch(_s.l){case 0:");
	sb_put(out, body.data, body.len);
	sb_puts(out, "return;}}});");
	free(body.data);
}

} // namespace tgjs

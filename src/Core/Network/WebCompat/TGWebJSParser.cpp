//
// TGWebJSParser.cpp - Arena-allocated ES2023 recursive-descent + Pratt parser.
// No exceptions, no RTTI, bounded recursion depth (256).
//
#include "TGWebJSAST.h"
#include <stdlib.h>
#include <string.h>

namespace tgjs {

static constexpr int kMaxDepth = 256;
// How deep the finished tree may be: emission recurses per level and has to fit
// the 2 MB stack TGWebCompatJS.cpp gives it.
static constexpr int kMaxTreeDepth = 1000;

struct Parser {
	tg_arena_t *arena;
	Lexer lex;
	Token cur;
	bool had_error;
	bool is_module;
	int depth;

	struct State {
		Lexer lex;
		Token cur;
		bool had_error;
	};

	State save() const { return State{ lex, cur, had_error }; }
	void restore(const State &s) { lex = s.lex; cur = s.cur; had_error = s.had_error; }

	Node *alloc(NodeKind k) {
		Node *n = (Node *)tg_arena_calloc(arena, sizeof(Node));
		if (!n){ had_error = true; return nullptr; }
		n->kind = k;
		return n;
	}

	Token advance() {
		Token prev = cur;
		cur = lex.next();
		return prev;
	}

	bool is_word(const char *w) const {
		size_t n = strlen(w);
		return cur.len == n && memcmp(cur.ptr, w, n) == 0;
	}

	bool is_ident_like() const {
		return cur.kind == T_IDENT || cur.kind == T_ASYNC || cur.kind == T_AWAIT ||
		       cur.kind == T_YIELD || cur.kind == T_LET;
	}

	bool is_prop_name_tok() const {
		return (cur.kind >= T_IDENT && cur.kind <= T_DEBUGGER) && cur.kind != T_REGEX &&
		       cur.kind != T_TMPL_NO_SUB && cur.kind != T_TMPL_HEAD &&
		       cur.kind != T_TMPL_MID && cur.kind != T_TMPL_TAIL;
	}

	bool expect(TokKind k) {
		if (cur.kind == k){ advance(); return true; }
		had_error = true;
		return false;
	}

	// An operator that recurses into its operand without passing parse_assign
	// or parse_primary first has to count its own level.
	template <typename F> Node *nested(F parse) {
		if (had_error || ++depth > kMaxDepth){ had_error = true; return nullptr; }
		Node *res = parse();
		depth--;
		return res;
	}

	void consume_semi() {
		if (cur.kind == T_SEMI) advance();
	}

	bool can_end_stmt() const {
		return cur.kind == T_SEMI || cur.kind == T_RBRACE || cur.kind == T_EOF || cur.newline_before;
	}

	// Forward declarations
	Node *parse_stmt();
	Node *parse_block();
	Node *parse_var_decl(bool allow_in);
	Node *parse_func(bool is_decl, bool is_async);
	Node *parse_class(bool is_decl);
	Node *parse_import();
	Node *parse_export();
	Node *parse_pattern();
	Node *parse_expr();
	Node *parse_assign(bool allow_in = true);
	Node *parse_cond(bool allow_in);
	Node *parse_binary(int min_prec, bool allow_in);
	Node *parse_unary();
	Node *parse_update();
	Node *parse_lhs(bool allow_call);
	Node *parse_primary();
	Node *parse_object();
	Node *parse_array();
	Node *parse_template(Node *tag);
	bool try_parse_arrow_params(NodeList &params);
	Node *finish_arrow(NodeList &params, bool is_async);
};

static bool is_assign_op(TokKind k) {
	return k >= T_ASSIGN && k <= T_NULLISH_EQ;
}

static int binary_prec(TokKind k, bool allow_in) {
	switch (k){
		case T_QQUESTION: return 1;
		case T_LOR: return 2;
		case T_LAND: return 3;
		case T_BITOR: return 4;
		case T_BITXOR: return 5;
		case T_BITAND: return 6;
		case T_EQ: case T_NEQ: case T_SEQ: case T_SNEQ: return 7;
		case T_LT: case T_LE: case T_GT: case T_GE: case T_INSTANCEOF: return 8;
		case T_IN: return allow_in ? 8 : 0;
		case T_SHL: case T_SHR: case T_USHR: return 9;
		case T_PLUS: case T_MINUS: return 10;
		case T_STAR: case T_SLASH: case T_PCT: return 11;
		case T_EXP: return 12;
		default: return 0;
	}
}

Node *Parser::parse_pattern() {
	if (had_error || ++depth > kMaxDepth){ had_error = true; return nullptr; }
	Node *res = nullptr;
	if (cur.kind == T_LBRACK){
		advance();
		res = alloc(N_ARRAY_PAT);
		while (cur.kind != T_RBRACK && cur.kind != T_EOF && !had_error){
			if (cur.kind == T_COMMA){
				Node *hole = alloc(N_EMPTY);
				res->list.push(hole);
				advance();
				continue;
			}
			if (cur.kind == T_ELLIPSIS){
				advance();
				Node *r = alloc(N_REST);
				r->a = parse_pattern();
				res->list.push(r);
				if (cur.kind == T_COMMA) advance();
				break;
			}
			Node *el = parse_pattern();
			if (cur.kind == T_ASSIGN){
				advance();
				Node *ap = alloc(N_ASSIGN_PAT);
				ap->a = el;
				ap->b = parse_assign();
				el = ap;
			}
			res->list.push(el);
			if (cur.kind == T_COMMA) advance();
			else break;
		}
		expect(T_RBRACK);
	} else if (cur.kind == T_LBRACE){
		advance();
		res = alloc(N_OBJ_PAT);
		while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
			if (cur.kind == T_ELLIPSIS){
				advance();
				Node *r = alloc(N_REST);
				r->a = parse_pattern();
				res->list.push(r);
				if (cur.kind == T_COMMA) advance();
				break;
			}
			Node *pp = alloc(N_PROP_PAT);
			if (cur.kind == T_LBRACK){
				advance();
				pp->flags |= F_COMPUTED;
				pp->a = parse_assign();
				expect(T_RBRACK);
				expect(T_COLON);
				pp->b = parse_pattern();
			} else if (is_prop_name_tok()){
				Token kt = advance();
				pp->text = kt.ptr;
				pp->text_len = kt.len;
				pp->op = kt.kind;
				if (cur.kind == T_COLON){
					advance();
					pp->b = parse_pattern();
				} else {
					pp->flags |= F_SHORTHAND;
					Node *id = alloc(N_IDENT);
					id->text = kt.ptr;
					id->text_len = kt.len;
					pp->b = id;
				}
			} else {
				had_error = true;
				break;
			}
			if (cur.kind == T_ASSIGN){
				advance();
				pp->c = parse_assign();
			}
			res->list.push(pp);
			if (cur.kind == T_COMMA) advance();
			else break;
		}
		expect(T_RBRACE);
	} else if (is_ident_like()){
		Token t = advance();
		res = alloc(N_IDENT);
		res->text = t.ptr;
		res->text_len = t.len;
	} else {
		had_error = true;
	}
	depth--;
	return res;
}

Node *Parser::parse_var_decl(bool allow_in) {
	Node *n = alloc(N_VAR_DECL);
	Token kw = advance();
	if (kw.kind == T_LET) n->flags |= F_LET;
	else if (kw.kind == T_CONST) n->flags |= F_CONST;
	do {
		Node *item = alloc(N_VAR_ITEM);
		item->a = parse_pattern();
		if (cur.kind == T_ASSIGN){
			advance();
			item->b = parse_assign(allow_in);
		}
		n->list.push(item);
		if (cur.kind == T_COMMA) advance();
		else break;
	} while (!had_error);
	return n;
}

bool Parser::try_parse_arrow_params(NodeList &params) {
	if (cur.kind != T_LPAREN) return false;
	advance();
	while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
		Node *p = alloc(N_PARAM);
		if (cur.kind == T_ELLIPSIS){
			advance();
			p->flags |= F_SPREAD;
			p->a = parse_pattern();
			params.push(p);
			if (cur.kind == T_COMMA) advance();
			break;
		}
		p->a = parse_pattern();
		if (cur.kind == T_ASSIGN){
			advance();
			p->b = parse_assign();
		}
		params.push(p);
		if (cur.kind == T_COMMA) advance();
		else break;
	}
	if (cur.kind != T_RPAREN || had_error) return false;
	advance();
	return cur.kind == T_ARROW && !cur.newline_before;
}

Node *Parser::finish_arrow(NodeList &params, bool is_async) {
	expect(T_ARROW);
	Node *fn = alloc(N_FUNC);
	fn->flags |= F_ARROW;
	if (is_async) fn->flags |= F_ASYNC;
	fn->list = params;
	if (cur.kind == T_LBRACE){
		fn->a = parse_block();
	} else {
		fn->flags |= F_EXPR_BODY;
		fn->a = parse_assign();
	}
	return fn;
}

Node *Parser::parse_func(bool is_decl, bool is_async) {
	(void)is_decl;
	expect(T_FUNCTION);
	Node *fn = alloc(N_FUNC);
	if (is_async) fn->flags |= F_ASYNC;
	if (cur.kind == T_STAR){
		advance();
		fn->flags |= F_GENERATOR;
	}
	if (is_ident_like()){
		Token id = advance();
		fn->text = id.ptr;
		fn->text_len = id.len;
	}
	expect(T_LPAREN);
	while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
		Node *p = alloc(N_PARAM);
		if (cur.kind == T_ELLIPSIS){
			advance();
			p->flags |= F_SPREAD;
			p->a = parse_pattern();
			fn->list.push(p);
			if (cur.kind == T_COMMA) advance();
			break;
		}
		p->a = parse_pattern();
		if (cur.kind == T_ASSIGN){
			advance();
			p->b = parse_assign();
		}
		fn->list.push(p);
		if (cur.kind == T_COMMA) advance();
		else break;
	}
	expect(T_RPAREN);
	fn->a = parse_block();
	return fn;
}

Node *Parser::parse_class(bool is_decl) {
	(void)is_decl;
	expect(T_CLASS);
	Node *cls = alloc(N_CLASS);
	if (is_ident_like() && cur.kind != T_EXTENDS){
		Token id = advance();
		cls->text = id.ptr;
		cls->text_len = id.len;
	}
	if (cur.kind == T_EXTENDS){
		advance();
		cls->a = parse_lhs(true);
	}
	expect(T_LBRACE);
	while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
		if (cur.kind == T_SEMI){ advance(); continue; }
		Node *m = alloc(N_CLASS_MEMBER);
		if (is_word("static")){
			State st = save();
			advance();
			if (cur.kind == T_LBRACE){
				// static { ... } initialization block
				m->flags |= F_STATIC;
				m->op = T_LBRACE;
				m->b = parse_block();
				cls->list.push(m);
				continue;
			}
			if (cur.kind != T_LPAREN && cur.kind != T_ASSIGN && cur.kind != T_SEMI && cur.kind != T_RBRACE){
				m->flags |= F_STATIC;
			} else {
				restore(st);
			}
		}
		if (cur.kind == T_ASYNC){
			State st = save();
			advance();
			if (!cur.newline_before && cur.kind != T_LPAREN && cur.kind != T_ASSIGN && cur.kind != T_SEMI){
				m->flags |= F_ASYNC;
			} else {
				restore(st);
			}
		}
		if (cur.kind == T_STAR){
			advance();
			m->flags |= F_GENERATOR;
		}
		if (!(m->flags & (F_ASYNC | F_GENERATOR)) && (is_word("get") || is_word("set"))){
			bool is_g = is_word("get");
			State st = save();
			advance();
			if (cur.kind != T_LPAREN && cur.kind != T_ASSIGN && cur.kind != T_SEMI && cur.kind != T_RBRACE){
				m->flags |= is_g ? F_GETTER : F_SETTER;
			} else {
				restore(st);
			}
		}
		if (cur.kind == T_LBRACK){
			advance();
			m->flags |= F_COMPUTED;
			m->a = parse_assign();
			expect(T_RBRACK);
		} else if (cur.kind == T_PRIV_IDENT){
			Token kt = advance();
			m->flags |= F_PRIVATE;
			m->text = kt.ptr + 1;
			m->text_len = kt.len > 0 ? kt.len - 1 : 0;
		} else if (is_prop_name_tok()){
			Token kt = advance();
			m->text = kt.ptr;
			m->text_len = kt.len;
			m->op = kt.kind;
		} else {
			had_error = true;
			break;
		}

		if (cur.kind == T_LPAREN){
			// Method
			Node *fn = alloc(N_FUNC);
			fn->flags |= (m->flags & (F_ASYNC | F_GENERATOR));
			advance();
			while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
				Node *p = alloc(N_PARAM);
				if (cur.kind == T_ELLIPSIS){
					advance();
					p->flags |= F_SPREAD;
					p->a = parse_pattern();
					fn->list.push(p);
					if (cur.kind == T_COMMA) advance();
					break;
				}
				p->a = parse_pattern();
				if (cur.kind == T_ASSIGN){ advance(); p->b = parse_assign(); }
				fn->list.push(p);
				if (cur.kind == T_COMMA) advance();
				else break;
			}
			expect(T_RPAREN);
			fn->a = parse_block();
			m->b = fn;
		} else {
			// Class field: x [= expr];
			m->op = T_ASSIGN;
			if (cur.kind == T_ASSIGN){
				advance();
				m->b = parse_assign();
			}
			consume_semi();
		}
		cls->list.push(m);
	}
	expect(T_RBRACE);
	return cls;
}

Node *Parser::parse_import() {
	is_module = true;
	expect(T_IMPORT);
	Node *n = alloc(N_IMPORT);
	if (cur.kind == T_STR){
		Token s = advance();
		n->text = s.ptr; n->text_len = s.len;
		consume_semi();
		return n;
	}
	if (is_ident_like()){
		Token def = advance();
		Node *sp = alloc(N_IMPORT_SPEC);
		sp->flags |= F_DEFAULT;
		sp->text = def.ptr; sp->text_len = def.len;
		n->list.push(sp);
		if (cur.kind == T_COMMA) advance();
	}
	if (cur.kind == T_STAR){
		advance();
		if (is_word("as")) advance();
		Token ns = advance();
		Node *sp = alloc(N_IMPORT_SPEC);
		sp->flags |= F_SPREAD;
		sp->text = ns.ptr; sp->text_len = ns.len;
		n->list.push(sp);
	} else if (cur.kind == T_LBRACE){
		advance();
		while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
			Token orig = advance();
			Node *sp = alloc(N_IMPORT_SPEC);
			sp->a = alloc(N_IDENT);
			sp->a->text = orig.ptr; sp->a->text_len = orig.len;
			if (is_word("as")){
				advance();
				Token loc = advance();
				sp->text = loc.ptr; sp->text_len = loc.len;
			} else {
				sp->text = orig.ptr; sp->text_len = orig.len;
			}
			n->list.push(sp);
			if (cur.kind == T_COMMA) advance();
			else break;
		}
		expect(T_RBRACE);
	}
	if (is_word("from")) advance();
	if (cur.kind == T_STR){
		Token s = advance();
		n->text = s.ptr; n->text_len = s.len;
	} else {
		had_error = true;
	}
	consume_semi();
	return n;
}

Node *Parser::parse_export() {
	is_module = true;
	expect(T_EXPORT);
	Node *n = alloc(N_EXPORT);
	if (cur.kind == T_DEFAULT){
		advance();
		n->flags |= F_DEFAULT;
		if (cur.kind == T_FUNCTION) n->a = parse_func(true, false);
		else if (cur.kind == T_ASYNC){
			State st = save();
			advance();
			if (cur.kind == T_FUNCTION && !cur.newline_before) n->a = parse_func(true, true);
			else { restore(st); n->a = parse_assign(); consume_semi(); }
		} else if (cur.kind == T_CLASS) n->a = parse_class(true);
		else { n->a = parse_assign(); consume_semi(); }
		return n;
	}
	if (cur.kind == T_STAR){
		advance();
		n->flags |= F_SPREAD;
		if (is_word("as")){
			advance();
			Token ns = advance();
			n->a = alloc(N_IDENT);
			n->a->text = ns.ptr; n->a->text_len = ns.len;
		}
		if (is_word("from")) advance();
		if (cur.kind == T_STR){
			Token s = advance();
			n->text = s.ptr; n->text_len = s.len;
		}
		consume_semi();
		return n;
	}
	if (cur.kind == T_LBRACE){
		advance();
		while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
			Token loc = advance();
			Node *sp = alloc(N_EXPORT_SPEC);
			sp->a = alloc(N_IDENT);
			sp->a->text = loc.ptr; sp->a->text_len = loc.len;
			if (is_word("as")){
				advance();
				Token exp = advance();
				sp->text = exp.ptr; sp->text_len = exp.len;
			} else {
				sp->text = loc.ptr; sp->text_len = loc.len;
			}
			n->list.push(sp);
			if (cur.kind == T_COMMA) advance();
			else break;
		}
		expect(T_RBRACE);
		if (is_word("from")){
			advance();
			if (cur.kind == T_STR){
				Token s = advance();
				n->text = s.ptr; n->text_len = s.len;
			}
		}
		consume_semi();
		return n;
	}
	if (cur.kind == T_VAR || cur.kind == T_LET || cur.kind == T_CONST){
		n->a = parse_var_decl(true);
		consume_semi();
	} else if (cur.kind == T_FUNCTION){
		n->a = parse_func(true, false);
	} else if (cur.kind == T_ASYNC){
		advance();
		n->a = parse_func(true, true);
	} else if (cur.kind == T_CLASS){
		n->a = parse_class(true);
	} else {
		had_error = true;
	}
	return n;
}

Node *Parser::parse_block() {
	Node *b = alloc(N_BLOCK);
	expect(T_LBRACE);
	while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
		Node *s = parse_stmt();
		if (s) b->list.push(s);
	}
	expect(T_RBRACE);
	return b;
}

Node *Parser::parse_stmt() {
	if (had_error || ++depth > kMaxDepth){ had_error = true; return nullptr; }
	Node *res = nullptr;
	switch (cur.kind){
		case T_SEMI:
			advance();
			res = alloc(N_EMPTY);
			break;
		case T_LBRACE:
			res = parse_block();
			break;
		case T_VAR: case T_CONST:
			res = parse_var_decl(true);
			consume_semi();
			break;
		case T_LET: {
			// `let` can be an identifier in sloppy ES5 if followed by `=`, `.`, `(`, `;`
			State st = save();
			advance();
			if (cur.kind == T_LBRACK || cur.kind == T_LBRACE || is_ident_like()){
				restore(st);
				res = parse_var_decl(true);
				consume_semi();
			} else {
				restore(st);
				res = alloc(N_EXPR_STMT);
				res->a = parse_expr();
				consume_semi();
			}
			break;
		}
		case T_FUNCTION:
			res = parse_func(true, false);
			break;
		case T_ASYNC: {
			State st = save();
			advance();
			if (cur.kind == T_FUNCTION && !cur.newline_before){
				res = parse_func(true, true);
			} else {
				restore(st);
				res = alloc(N_EXPR_STMT);
				res->a = parse_expr();
				consume_semi();
			}
			break;
		}
		case T_CLASS:
			res = parse_class(true);
			break;
		case T_IMPORT: {
			State st = save();
			advance();
			if (cur.kind == T_LPAREN || cur.kind == T_DOT){
				restore(st);
				res = alloc(N_EXPR_STMT);
				res->a = parse_expr();
				consume_semi();
			} else {
				restore(st);
				res = parse_import();
			}
			break;
		}
		case T_EXPORT:
			res = parse_export();
			break;
		case T_IF:
			advance();
			res = alloc(N_IF);
			expect(T_LPAREN);
			res->a = parse_expr();
			expect(T_RPAREN);
			res->b = parse_stmt();
			if (cur.kind == T_ELSE){
				advance();
				res->c = parse_stmt();
			}
			break;
		case T_WHILE:
			advance();
			res = alloc(N_WHILE);
			expect(T_LPAREN);
			res->a = parse_expr();
			expect(T_RPAREN);
			res->b = parse_stmt();
			break;
		case T_DO:
			advance();
			res = alloc(N_DO_WHILE);
			res->a = parse_stmt();
			expect(T_WHILE);
			expect(T_LPAREN);
			res->b = parse_expr();
			expect(T_RPAREN);
			consume_semi();
			break;
		case T_FOR: {
			advance();
			bool is_await = false;
			if (cur.kind == T_AWAIT){ is_await = true; advance(); }
			expect(T_LPAREN);
			Node *init = nullptr;
			if (cur.kind == T_VAR || cur.kind == T_LET || cur.kind == T_CONST){
				init = parse_var_decl(false);
			} else if (cur.kind != T_SEMI){
				init = parse_expr();
				// If `for (x in y)` parsed as binary `x in y`? No, parse_expr with allow_in=true would eat `in`!
				// Wait: check if init is N_BINARY with T_IN
			}
			if (cur.kind == T_IN){
				advance();
				res = alloc(N_FOR_IN);
				res->a = init;
				res->b = parse_expr();
				expect(T_RPAREN);
				res->c = parse_stmt();
			} else if (is_word("of")){
				advance();
				res = alloc(N_FOR_OF);
				if (is_await) res->flags |= F_ASYNC;
				res->a = init;
				res->b = parse_assign();
				expect(T_RPAREN);
				res->c = parse_stmt();
			} else if (init && init->kind == N_BINARY && init->op == T_IN && cur.kind == T_RPAREN){
				// `for (k in obj)` where k was bare expr
				res = alloc(N_FOR_IN);
				res->a = init->a;
				res->b = init->b;
				expect(T_RPAREN);
				res->c = parse_stmt();
			} else {
				res = alloc(N_FOR);
				res->a = init;
				expect(T_SEMI);
				if (cur.kind != T_SEMI) res->b = parse_expr();
				expect(T_SEMI);
				if (cur.kind != T_RPAREN) res->c = parse_expr();
				expect(T_RPAREN);
				res->d = parse_stmt();
			}
			break;
		}
		case T_SWITCH:
			advance();
			res = alloc(N_SWITCH);
			expect(T_LPAREN);
			res->a = parse_expr();
			expect(T_RPAREN);
			expect(T_LBRACE);
			while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
				Node *cs = alloc(N_CASE);
				if (cur.kind == T_CASE){
					advance();
					cs->a = parse_expr();
				} else if (cur.kind == T_DEFAULT){
					advance();
					cs->flags |= F_DEFAULT;
				} else {
					had_error = true;
					break;
				}
				expect(T_COLON);
				while (cur.kind != T_CASE && cur.kind != T_DEFAULT &&
				       cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
					cs->list.push(parse_stmt());
				}
				res->list.push(cs);
			}
			expect(T_RBRACE);
			break;
		case T_TRY:
			advance();
			res = alloc(N_TRY);
			res->a = parse_block();
			if (cur.kind == T_CATCH){
				advance();
				if (cur.kind == T_LPAREN){
					advance();
					res->b = parse_pattern();
					expect(T_RPAREN);
				} else {
					// ES2019 optional catch binding
					res->flags |= F_OPTIONAL;
				}
				res->c = parse_block();
			}
			if (cur.kind == T_FINALLY){
				advance();
				res->d = parse_block();
			}
			break;
		case T_RETURN:
			advance();
			res = alloc(N_RETURN);
			if (!can_end_stmt()) res->a = parse_expr();
			consume_semi();
			break;
		case T_THROW:
			advance();
			res = alloc(N_THROW);
			res->a = parse_expr();
			consume_semi();
			break;
		case T_BREAK:
		case T_CONTINUE: {
			bool is_br = (cur.kind == T_BREAK);
			advance();
			res = alloc(is_br ? N_BREAK : N_CONTINUE);
			if (!can_end_stmt() && is_ident_like()){
				Token lbl = advance();
				res->text = lbl.ptr; res->text_len = lbl.len;
			}
			consume_semi();
			break;
		}
		case T_WITH:
			advance();
			res = alloc(N_WITH);
			expect(T_LPAREN);
			res->a = parse_expr();
			expect(T_RPAREN);
			res->b = parse_stmt();
			break;
		case T_DEBUGGER:
			advance();
			res = alloc(N_DEBUGGER);
			consume_semi();
			break;
		default: {
			// Labeled statement: ident ':' stmt
			if (is_ident_like()){
				State st = save();
				Token lbl = advance();
				if (cur.kind == T_COLON){
					advance();
					res = alloc(N_LABELED);
					res->text = lbl.ptr; res->text_len = lbl.len;
					res->a = parse_stmt();
					break;
				}
				restore(st);
			}
			res = alloc(N_EXPR_STMT);
			res->a = parse_expr();
			consume_semi();
			break;
		}
	}
	depth--;
	return res;
}

Node *Parser::parse_expr() {
	Node *first = parse_assign(true);
	if (cur.kind != T_COMMA) return first;
	Node *seq = alloc(N_SEQ);
	seq->list.push(first);
	while (cur.kind == T_COMMA && !had_error){
		advance();
		seq->list.push(parse_assign(true));
	}
	return seq;
}

Node *Parser::parse_assign(bool allow_in) {
	if (had_error || ++depth > kMaxDepth){ had_error = true; return nullptr; }
	Node *res = nullptr;

	// Check arrow function: `async x => ...`, `async (...) => ...`, `x => ...`, `(...) => ...`
	if (cur.kind == T_ASYNC){
		State st = save();
		advance();
		if (!cur.newline_before){
			if (cur.kind == T_LPAREN){
				NodeList params = {};
				if (try_parse_arrow_params(params)){
					res = finish_arrow(params, true);
					depth--; return res;
				}
			} else if (is_ident_like()){
				Token id = advance();
				if (cur.kind == T_ARROW && !cur.newline_before){
					NodeList params = {};
					Node *p = alloc(N_PARAM);
					p->a = alloc(N_IDENT);
					p->a->text = id.ptr; p->a->text_len = id.len;
					params.push(p);
					res = finish_arrow(params, true);
					depth--; return res;
				}
			}
		}
		restore(st);
	}
	if (cur.kind == T_LPAREN){
		State st = save();
		NodeList params = {};
		if (try_parse_arrow_params(params)){
			res = finish_arrow(params, false);
			depth--; return res;
		}
		restore(st);
	}
	if (is_ident_like()){
		State st = save();
		Token id = advance();
		if (cur.kind == T_ARROW && !cur.newline_before){
			NodeList params = {};
			Node *p = alloc(N_PARAM);
			p->a = alloc(N_IDENT);
			p->a->text = id.ptr; p->a->text_len = id.len;
			params.push(p);
			res = finish_arrow(params, false);
			depth--; return res;
		}
		restore(st);
	}

	if (cur.kind == T_YIELD){
		advance();
		res = alloc(N_YIELD);
		if (cur.kind == T_STAR){ advance(); res->flags |= F_SPREAD; }
		if (!can_end_stmt() && cur.kind != T_RPAREN && cur.kind != T_RBRACK &&
		    cur.kind != T_COMMA && cur.kind != T_COLON){
			res->a = parse_assign(allow_in);
		}
		depth--;
		return res;
	}

	Node *lhs = parse_cond(allow_in);
	if (is_assign_op(cur.kind)){
		TokKind op = advance().kind;
		Node *as = alloc(N_ASSIGN);
		as->op = op;
		as->a = lhs;
		as->b = parse_assign(allow_in);
		res = as;
	} else {
		res = lhs;
	}
	depth--;
	return res;
}

Node *Parser::parse_cond(bool allow_in) {
	Node *test = parse_binary(1, allow_in);
	if (cur.kind == T_QUESTION){
		advance();
		Node *n = alloc(N_COND);
		n->a = test;
		n->b = parse_assign(true);
		expect(T_COLON);
		n->c = parse_assign(allow_in);
		return n;
	}
	return test;
}

Node *Parser::parse_binary(int min_prec, bool allow_in) {
	Node *lhs = parse_unary();
	while (!had_error){
		int prec = binary_prec(cur.kind, allow_in);
		if (prec < min_prec) break;
		TokKind op = advance().kind;
		int next_min = (op == T_EXP) ? prec : (prec + 1);
		// Only ** climbs at its own precedence; the rest end after 12 levels.
		Node *rhs = (op == T_EXP)
				? nested([&]{ return parse_binary(next_min, allow_in); })
				: parse_binary(next_min, allow_in);
		Node *bin = alloc(N_BINARY);
		bin->op = op;
		bin->a = lhs;
		bin->b = rhs;
		lhs = bin;
	}
	return lhs;
}

Node *Parser::parse_unary() {
	if (cur.kind == T_AWAIT){
		advance();
		Node *n = alloc(N_AWAIT);
		n->a = nested([&]{ return parse_unary(); });
		return n;
	}
	if (cur.kind == T_BANG || cur.kind == T_TILDE || cur.kind == T_PLUS ||
	    cur.kind == T_MINUS || cur.kind == T_TYPEOF || cur.kind == T_VOID ||
	    cur.kind == T_DELETE){
		TokKind op = advance().kind;
		Node *n = alloc(N_UNARY);
		n->op = op;
		n->a = nested([&]{ return parse_unary(); });
		return n;
	}
	if (cur.kind == T_INC || cur.kind == T_DEC){
		TokKind op = advance().kind;
		Node *n = alloc(N_UPDATE);
		n->op = op;
		n->flags |= F_PREFIX;
		n->a = nested([&]{ return parse_unary(); });
		return n;
	}
	return parse_update();
}

Node *Parser::parse_update() {
	Node *lhs = parse_lhs(true);
	if ((cur.kind == T_INC || cur.kind == T_DEC) && !cur.newline_before){
		TokKind op = advance().kind;
		Node *n = alloc(N_UPDATE);
		n->op = op;
		n->a = lhs;
		return n;
	}
	return lhs;
}

Node *Parser::parse_lhs(bool allow_call) {
	Node *expr = nullptr;
	if (cur.kind == T_NEW){
		advance();
		if (cur.kind == T_DOT){
			// new.target
			advance();
			Token prop = advance();
			expr = alloc(N_LITERAL);
			expr->op = T_IDENT;
			expr->text = "void 0";
			expr->text_len = 6;
			(void)prop;
		} else {
			Node *nw = alloc(N_NEW);
			nw->a = nested([&]{ return parse_lhs(false); });
			if (cur.kind == T_LPAREN){
				advance();
				while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
					if (cur.kind == T_ELLIPSIS){
						advance();
						Node *sp = alloc(N_SPREAD);
						sp->a = parse_assign();
						nw->list.push(sp);
					} else {
						nw->list.push(parse_assign());
					}
					if (cur.kind == T_COMMA) advance();
					else break;
				}
				expect(T_RPAREN);
			}
			expr = nw;
		}
	} else {
		expr = parse_primary();
	}

	while (!had_error){
		if (cur.kind == T_DOT || cur.kind == T_QDOT){
			bool opt = (cur.kind == T_QDOT);
			advance();
			if (opt && cur.kind == T_LPAREN && allow_call){
				// foo?.(args)
				advance();
				Node *call = alloc(N_CALL);
				call->flags |= F_OPTIONAL;
				call->a = expr;
				while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
					if (cur.kind == T_ELLIPSIS){
						advance();
						Node *sp = alloc(N_SPREAD);
						sp->a = parse_assign();
						call->list.push(sp);
					} else {
						call->list.push(parse_assign());
					}
					if (cur.kind == T_COMMA) advance();
					else break;
				}
				expect(T_RPAREN);
				expr = call;
				continue;
			}
			if (opt && cur.kind == T_LBRACK){
				// foo?.[idx]
				advance();
				Node *mem = alloc(N_MEMBER);
				mem->flags |= F_OPTIONAL | F_COMPUTED;
				mem->a = expr;
				mem->b = parse_expr();
				expect(T_RBRACK);
				expr = mem;
				continue;
			}
			Node *mem = alloc(N_MEMBER);
			if (opt) mem->flags |= F_OPTIONAL;
			mem->a = expr;
			if (cur.kind == T_PRIV_IDENT){
				Token t = advance();
				mem->flags |= F_PRIVATE;
				mem->text = t.ptr + 1;
				mem->text_len = t.len > 0 ? t.len - 1 : 0;
			} else if (is_prop_name_tok()){
				Token t = advance();
				mem->text = t.ptr;
				mem->text_len = t.len;
			} else {
				had_error = true;
				break;
			}
			expr = mem;
		} else if (cur.kind == T_LBRACK){
			advance();
			Node *mem = alloc(N_MEMBER);
			mem->flags |= F_COMPUTED;
			mem->a = expr;
			mem->b = parse_expr();
			expect(T_RBRACK);
			expr = mem;
		} else if (cur.kind == T_LPAREN && allow_call){
			advance();
			Node *call = alloc(N_CALL);
			call->a = expr;
			while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
				if (cur.kind == T_ELLIPSIS){
					advance();
					Node *sp = alloc(N_SPREAD);
					sp->a = parse_assign();
					call->list.push(sp);
				} else {
					call->list.push(parse_assign());
				}
				if (cur.kind == T_COMMA) advance();
				else break;
			}
			expect(T_RPAREN);
			expr = call;
		} else if ((cur.kind == T_TMPL_NO_SUB || cur.kind == T_TMPL_HEAD) && allow_call){
			expr = parse_template(expr);
		} else {
			break;
		}
	}
	return expr;
}

Node *Parser::parse_template(Node *tag) {
	Node *n = alloc(tag ? N_TAGGED_TMPL : N_TEMPLATE);
	n->a = tag;
	while (!had_error){
		Token q = advance();
		Node *lit = alloc(N_LITERAL);
		lit->op = q.kind;
		lit->text = q.ptr;
		lit->text_len = q.len;
		n->list.push(lit);
		if (q.kind == T_TMPL_NO_SUB || q.kind == T_TMPL_TAIL)
			break;
		n->list2.push(parse_expr());
		if (cur.kind != T_TMPL_MID && cur.kind != T_TMPL_TAIL){
			had_error = true;
			break;
		}
	}
	return n;
}

Node *Parser::parse_array() {
	expect(T_LBRACK);
	Node *arr = alloc(N_ARRAY);
	while (cur.kind != T_RBRACK && cur.kind != T_EOF && !had_error){
		if (cur.kind == T_COMMA){
			arr->list.push(alloc(N_EMPTY));
			advance();
			continue;
		}
		if (cur.kind == T_ELLIPSIS){
			advance();
			Node *sp = alloc(N_SPREAD);
			sp->a = parse_assign();
			arr->list.push(sp);
		} else {
			arr->list.push(parse_assign());
		}
		if (cur.kind == T_COMMA) advance();
		else break;
	}
	expect(T_RBRACK);
	return arr;
}

Node *Parser::parse_object() {
	expect(T_LBRACE);
	Node *obj = alloc(N_OBJECT);
	while (cur.kind != T_RBRACE && cur.kind != T_EOF && !had_error){
		if (cur.kind == T_ELLIPSIS){
			advance();
			Node *p = alloc(N_PROP);
			p->flags |= F_SPREAD;
			p->b = parse_assign();
			obj->list.push(p);
		} else {
			Node *p = alloc(N_PROP);
			if (cur.kind == T_ASYNC){
				State st = save();
				advance();
				if (!cur.newline_before && cur.kind != T_COLON && cur.kind != T_COMMA &&
				    cur.kind != T_RBRACE && cur.kind != T_LPAREN){
					p->flags |= F_ASYNC;
				} else {
					restore(st);
				}
			}
			if (cur.kind == T_STAR){ advance(); p->flags |= F_GENERATOR; }
			if (!(p->flags & (F_ASYNC | F_GENERATOR)) && (is_word("get") || is_word("set"))){
				bool is_g = is_word("get");
				State st = save();
				advance();
				if (cur.kind != T_COLON && cur.kind != T_COMMA && cur.kind != T_RBRACE && cur.kind != T_LPAREN){
					p->flags |= is_g ? F_GETTER : F_SETTER;
				} else {
					restore(st);
				}
			}
			if (cur.kind == T_LBRACK){
				advance();
				p->flags |= F_COMPUTED;
				p->a = parse_assign();
				expect(T_RBRACK);
			} else if (is_prop_name_tok()){
				Token kt = advance();
				p->text = kt.ptr;
				p->text_len = kt.len;
				p->op = kt.kind;
			} else {
				had_error = true;
				break;
			}
			if (cur.kind == T_LPAREN){
				// Method shorthand / getter / setter
				Node *fn = alloc(N_FUNC);
				fn->flags |= (p->flags & (F_ASYNC | F_GENERATOR));
				advance();
				while (cur.kind != T_RPAREN && cur.kind != T_EOF && !had_error){
					Node *pm = alloc(N_PARAM);
					if (cur.kind == T_ELLIPSIS){
						advance(); pm->flags |= F_SPREAD; pm->a = parse_pattern();
						fn->list.push(pm);
						if (cur.kind == T_COMMA) advance();
						break;
					}
					pm->a = parse_pattern();
					if (cur.kind == T_ASSIGN){ advance(); pm->b = parse_assign(); }
					fn->list.push(pm);
					if (cur.kind == T_COMMA) advance();
					else break;
				}
				expect(T_RPAREN);
				fn->a = parse_block();
				p->b = fn;
			} else if (cur.kind == T_COLON){
				advance();
				p->b = parse_assign();
			} else {
				// Shorthand property { a } or destructuring default { a = 1 }
				p->flags |= F_SHORTHAND;
				Node *id = alloc(N_IDENT);
				id->text = p->text; id->text_len = p->text_len;
				if (cur.kind == T_ASSIGN){
					advance();
					Node *ap = alloc(N_ASSIGN_PAT);
					ap->a = id;
					ap->b = parse_assign();
					p->b = ap;
				} else {
					p->b = id;
				}
			}
			obj->list.push(p);
		}
		if (cur.kind == T_COMMA) advance();
		else break;
	}
	expect(T_RBRACE);
	return obj;
}

Node *Parser::parse_primary() {
	if (had_error || ++depth > kMaxDepth){ had_error = true; return nullptr; }
	Node *res = nullptr;
	switch (cur.kind){
		case T_NUM: case T_STR: case T_REGEX:
		case T_TRUE: case T_FALSE: case T_NULL:
		case T_THIS: case T_SUPER: {
			Token t = advance();
			res = alloc(N_LITERAL);
			res->op = t.kind;
			res->text = t.ptr;
			res->text_len = t.len;
			break;
		}
		case T_TMPL_NO_SUB: case T_TMPL_HEAD:
			res = parse_template(nullptr);
			break;
		case T_LBRACK:
			res = parse_array();
			break;
		case T_LBRACE:
			res = parse_object();
			break;
		case T_LPAREN:
			advance();
			res = parse_expr();
			expect(T_RPAREN);
			break;
		case T_FUNCTION:
			res = parse_func(false, false);
			break;
		case T_ASYNC: {
			State st = save();
			advance();
			if (cur.kind == T_FUNCTION && !cur.newline_before){
				res = parse_func(false, true);
			} else {
				restore(st);
				Token t = advance();
				res = alloc(N_IDENT);
				res->text = t.ptr; res->text_len = t.len;
			}
			break;
		}
		case T_CLASS:
			res = parse_class(false);
			break;
		case T_IMPORT: {
			advance();
			if (cur.kind == T_DOT){
				advance();
				advance(); // meta
				res = alloc(N_IMPORT_META);
			} else if (cur.kind == T_LPAREN){
				advance();
				res = alloc(N_IMPORT_CALL);
				res->a = parse_assign();
				if (cur.kind == T_COMMA){ advance(); parse_assign(); }
				expect(T_RPAREN);
			} else {
				had_error = true;
			}
			break;
		}
		default:
			if (is_ident_like()){
				Token t = advance();
				res = alloc(N_IDENT);
				res->text = t.ptr; res->text_len = t.len;
			} else {
				had_error = true;
			}
			break;
	}
	depth--;
	return res;
}

/// `1+q+q...`, `q()()` and `q.a.a` nest the tree in a loop, where the
/// parser's recursion limit does not see them. Walked with its own stack: each
/// level leaves at most 7 nodes waiting, so its size is known up front.
static bool tree_too_deep(Node *root) {
	struct Step { Node *node; int depth; };
	const size_t cap = 7 * (size_t)(kMaxTreeDepth + 2);
	Step *stack = (Step *)malloc(cap * sizeof(Step));
	if (!stack) return true;
	size_t n = 0;
	bool deep = false;
	stack[n++] = Step{ root, 1 };
	while (n > 0){
		Step s = stack[--n];
		if (s.depth > kMaxTreeDepth || n + 7 > cap){ deep = true; break; }
		if (s.node->next) stack[n++] = Step{ s.node->next, s.depth };
		Node *kids[] = { s.node->a, s.node->b, s.node->c, s.node->d,
		                 s.node->list.head, s.node->list2.head };
		for (Node *kid : kids)
			if (kid) stack[n++] = Step{ kid, s.depth + 1 };
	}
	free(stack);
	return deep;
}

ParseResult parse_js(tg_arena_t *arena, const char *src, size_t len) {
	Parser p;
	p.arena = arena;
	p.lex.init(src, len);
	p.cur = p.lex.next();
	p.had_error = false;
	p.is_module = false;
	p.depth = 0;

	Node *prog = p.alloc(N_PROGRAM);
	while (p.cur.kind != T_EOF && !p.had_error){
		Node *s = p.parse_stmt();
		if (s) prog->list.push(s);
	}
	bool failed = p.had_error || arena->oom != 0 || tree_too_deep(prog);
	return ParseResult{ prog, failed, p.is_module };
}

} // namespace tgjs

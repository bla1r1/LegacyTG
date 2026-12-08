//
// TGWebJSAST.h - Arena-allocated AST types, lexer, parser, and ES5 emitter
// interfaces for LegacyTG's C++17 (no-exceptions, no-RTTI) JS transpiler.
//
#ifndef TG_WEB_JS_AST_H
#define TG_WEB_JS_AST_H

#include "TGWebCompatBuf.h"
#include <stddef.h>
#include <stdint.h>

namespace tgjs {

enum TokKind : uint8_t {
	T_EOF = 0,
	T_IDENT,
	T_PRIV_IDENT,   // #foo
	T_NUM,
	T_STR,
	T_REGEX,
	T_TMPL_NO_SUB,  // `abc`
	T_TMPL_HEAD,    // `abc${
	T_TMPL_MID,     // }abc${
	T_TMPL_TAIL,    // }abc`
	// Keywords
	T_VAR, T_LET, T_CONST, T_FUNCTION, T_CLASS, T_EXTENDS,
	T_RETURN, T_IF, T_ELSE, T_FOR, T_WHILE, T_DO, T_SWITCH, T_CASE, T_DEFAULT,
	T_BREAK, T_CONTINUE, T_TRY, T_CATCH, T_FINALLY, T_THROW,
	T_NEW, T_THIS, T_SUPER, T_TRUE, T_FALSE, T_NULL,
	T_TYPEOF, T_VOID, T_DELETE, T_IN, T_INSTANCEOF,
	T_IMPORT, T_EXPORT, T_ASYNC, T_AWAIT, T_YIELD,
	T_WITH, T_DEBUGGER,
	// Punctuation & operators
	T_LPAREN, T_RPAREN, T_LBRACE, T_RBRACE, T_LBRACK, T_RBRACK,
	T_SEMI, T_COMMA, T_DOT, T_ELLIPSIS, T_COLON, T_QUESTION,
	T_QDOT,         // ?.
	T_QQUESTION,    // ??
	T_ARROW,        // =>
	T_ASSIGN,       // =
	T_PLUS_EQ, T_MINUS_EQ, T_STAR_EQ, T_SLASH_EQ, T_PCT_EQ, T_EXP_EQ,
	T_SHL_EQ, T_SHR_EQ, T_USHR_EQ, T_AND_EQ, T_OR_EQ, T_XOR_EQ,
	T_LAND_EQ, T_LOR_EQ, T_NULLISH_EQ,
	T_PLUS, T_MINUS, T_STAR, T_SLASH, T_PCT, T_EXP,
	T_INC, T_DEC,
	T_BANG, T_TILDE,
	T_EQ, T_NEQ, T_SEQ, T_SNEQ,
	T_LT, T_LE, T_GT, T_GE,
	T_SHL, T_SHR, T_USHR,
	T_BITAND, T_BITOR, T_BITXOR,
	T_LAND, T_LOR,
};

struct Token {
	TokKind kind;
	const char *ptr;
	uint32_t len;
	bool newline_before;
};

struct Lexer {
	const char *src;
	size_t len;
	size_t pos;
	bool allow_regex;
	int tmpl_depth;
	int tmpl_braces[32];

	void init(const char *s, size_t n);
	Token next();
	Token next_template_cont();
};

enum NodeKind : uint8_t {
	N_PROGRAM = 0,
	N_BLOCK,
	N_EMPTY,
	N_EXPR_STMT,
	N_VAR_DECL,
	N_VAR_ITEM,
	N_FUNC,         // decl, expr, or arrow (flags distinguish)
	N_PARAM,        // pattern + optional default + rest flag
	N_CLASS,        // decl or expr
	N_CLASS_MEMBER, // method, get, set, field, static_block
	N_IF,
	N_WHILE,
	N_DO_WHILE,
	N_FOR,          // C-style for
	N_FOR_IN,
	N_FOR_OF,
	N_SWITCH,
	N_CASE,
	N_TRY,
	N_RETURN,
	N_THROW,
	N_BREAK,
	N_CONTINUE,
	N_LABELED,
	N_WITH,
	N_DEBUGGER,
	N_IMPORT,
	N_IMPORT_SPEC,
	N_EXPORT,
	N_EXPORT_SPEC,
	// Patterns
	N_ARRAY_PAT,
	N_OBJ_PAT,
	N_PROP_PAT,
	N_ASSIGN_PAT,   // pat = default
	N_REST,
	// Expressions
	N_IDENT,
	N_LITERAL,      // num, str, regex, bool, null, this, super
	N_ARRAY,
	N_OBJECT,
	N_PROP,         // key: val, method, get, set, spread
	N_TEMPLATE,
	N_TAGGED_TMPL,
	N_MEMBER,       // obj.prop or obj[prop] (optional flag)
	N_CALL,         // callee(args) (optional flag)
	N_NEW,
	N_UNARY,
	N_UPDATE,
	N_BINARY,
	N_ASSIGN,
	N_COND,
	N_SEQ,
	N_SPREAD,
	N_AWAIT,
	N_YIELD,
	N_IMPORT_CALL,
	N_IMPORT_META,
};

enum NodeFlags : uint16_t {
	F_NONE        = 0,
	F_LET         = 1 << 0,
	F_CONST       = 1 << 1,
	F_ASYNC       = 1 << 2,
	F_GENERATOR   = 1 << 3,
	F_ARROW       = 1 << 4,
	F_EXPR_BODY   = 1 << 5,
	F_COMPUTED    = 1 << 6,
	F_OPTIONAL    = 1 << 7,
	F_STATIC      = 1 << 8,
	F_GETTER      = 1 << 9,
	F_SETTER      = 1 << 10,
	F_PREFIX      = 1 << 11,
	F_SPREAD      = 1 << 12,
	F_SHORTHAND   = 1 << 13,
	F_DEFAULT     = 1 << 14,
	F_PRIVATE     = 1 << 15,
};

struct Node;

struct NodeList {
	Node *head;
	Node *tail;
	uint32_t count;

	void push(Node *n);
};

struct Node {
	NodeKind kind;
	TokKind op;
	uint16_t flags;
	const char *text;
	uint32_t text_len;
	Node *a;
	Node *b;
	Node *c;
	Node *d;
	NodeList list;
	NodeList list2;
	Node *next;
};

inline void NodeList::push(Node *n) {
	if (!n) return;
	n->next = nullptr;
	if (!head){ head = tail = n; }
	else { tail->next = n; tail = n; }
	count++;
}

struct ParseResult {
	Node *root;
	bool had_error;
	bool is_module;
};

ParseResult parse_js(tg_arena_t *arena, const char *src, size_t len);
bool emit_es5(const Node *root, bool is_module, int wrap_module_mode, tg_sb_t *out);
void emit_async_body(const Node *fn, tg_sb_t *out, int *tmp_counter);

} // namespace tgjs

#endif /* TG_WEB_JS_AST_H */

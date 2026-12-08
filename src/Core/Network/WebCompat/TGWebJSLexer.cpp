//
// TGWebJSLexer.cpp - ES2023 lexer with regex/division disambiguation and
// nested template literal tracking. No exceptions, no RTTI.
//
#include "TGWebJSAST.h"
#include <ctype.h>
#include <string.h>

namespace tgjs {

static inline bool is_id_start(unsigned char c) {
	return isalpha(c) || c == '_' || c == '$' || c >= 0x80;
}

static inline bool is_id_cont(unsigned char c) {
	return isalnum(c) || c == '_' || c == '$' || c >= 0x80;
}

static TokKind match_keyword(const char *s, size_t n) {
	switch (n){
		case 2:
			if (memcmp(s, "if", 2) == 0) return T_IF;
			if (memcmp(s, "in", 2) == 0) return T_IN;
			if (memcmp(s, "do", 2) == 0) return T_DO;
			break;
		case 3:
			if (memcmp(s, "var", 3) == 0) return T_VAR;
			if (memcmp(s, "let", 3) == 0) return T_LET;
			if (memcmp(s, "for", 3) == 0) return T_FOR;
			if (memcmp(s, "new", 3) == 0) return T_NEW;
			if (memcmp(s, "try", 3) == 0) return T_TRY;
			break;
		case 4:
			if (memcmp(s, "else", 4) == 0) return T_ELSE;
			if (memcmp(s, "this", 4) == 0) return T_THIS;
			if (memcmp(s, "true", 4) == 0) return T_TRUE;
			if (memcmp(s, "null", 4) == 0) return T_NULL;
			if (memcmp(s, "void", 4) == 0) return T_VOID;
			if (memcmp(s, "case", 4) == 0) return T_CASE;
			if (memcmp(s, "with", 4) == 0) return T_WITH;
			break;
		case 5:
			if (memcmp(s, "const", 5) == 0) return T_CONST;
			if (memcmp(s, "class", 5) == 0) return T_CLASS;
			if (memcmp(s, "while", 5) == 0) return T_WHILE;
			if (memcmp(s, "false", 5) == 0) return T_FALSE;
			if (memcmp(s, "super", 5) == 0) return T_SUPER;
			if (memcmp(s, "break", 5) == 0) return T_BREAK;
			if (memcmp(s, "catch", 5) == 0) return T_CATCH;
			if (memcmp(s, "throw", 5) == 0) return T_THROW;
			if (memcmp(s, "async", 5) == 0) return T_ASYNC;
			if (memcmp(s, "await", 5) == 0) return T_AWAIT;
			if (memcmp(s, "yield", 5) == 0) return T_YIELD;
			break;
		case 6:
			if (memcmp(s, "return", 6) == 0) return T_RETURN;
			if (memcmp(s, "switch", 6) == 0) return T_SWITCH;
			if (memcmp(s, "typeof", 6) == 0) return T_TYPEOF;
			if (memcmp(s, "delete", 6) == 0) return T_DELETE;
			if (memcmp(s, "import", 6) == 0) return T_IMPORT;
			if (memcmp(s, "export", 6) == 0) return T_EXPORT;
			break;
		case 7:
			if (memcmp(s, "extends", 7) == 0) return T_EXTENDS;
			if (memcmp(s, "default", 7) == 0) return T_DEFAULT;
			if (memcmp(s, "finally", 7) == 0) return T_FINALLY;
			break;
		case 8:
			if (memcmp(s, "function", 8) == 0) return T_FUNCTION;
			if (memcmp(s, "continue", 8) == 0) return T_CONTINUE;
			if (memcmp(s, "debugger", 8) == 0) return T_DEBUGGER;
			break;
		case 10:
			if (memcmp(s, "instanceof", 10) == 0) return T_INSTANCEOF;
			break;
		default:
			break;
	}
	return T_IDENT;
}

static bool kind_allows_regex_after(TokKind k) {
	switch (k){
		case T_IDENT: case T_PRIV_IDENT: case T_NUM: case T_STR: case T_REGEX:
		case T_TMPL_NO_SUB: case T_TMPL_TAIL:
		case T_THIS: case T_SUPER: case T_TRUE: case T_FALSE: case T_NULL:
		case T_RPAREN: case T_RBRACK: case T_RBRACE:
		case T_INC: case T_DEC:
			return false;
		default:
			return true;
	}
}

void Lexer::init(const char *s, size_t n) {
	src = s;
	len = n;
	pos = 0;
	allow_regex = true;
	tmpl_depth = 0;
}

static Token scan_template(Lexer *L, size_t start, bool is_head) {
	while (L->pos < L->len){
		char c = L->src[L->pos];
		if (c == '\\' && L->pos + 1 < L->len){
			L->pos += 2;
		} else if (c == '`'){
			L->pos++;
			TokKind k = is_head ? T_TMPL_NO_SUB : T_TMPL_TAIL;
			L->allow_regex = false;
			return Token{ k, L->src + start, (uint32_t)(L->pos - start), false };
		} else if (c == '$' && L->pos + 1 < L->len && L->src[L->pos + 1] == '{'){
			L->pos += 2;
			if (L->tmpl_depth < 32)
				L->tmpl_braces[L->tmpl_depth++] = 0;
			TokKind k = is_head ? T_TMPL_HEAD : T_TMPL_MID;
			L->allow_regex = true;
			return Token{ k, L->src + start, (uint32_t)(L->pos - start), false };
		} else {
			L->pos++;
		}
	}
	L->allow_regex = false;
	return Token{ is_head ? T_TMPL_NO_SUB : T_TMPL_TAIL,
	              L->src + start, (uint32_t)(L->pos - start), false };
}

Token Lexer::next_template_cont() {
	size_t start = pos;
	return scan_template(this, start, false);
}

Token Lexer::next() {
	bool nl = false;
	while (pos < len){
		unsigned char c = (unsigned char)src[pos];
		if (c == '\n' || c == '\r'){
			nl = true;
			pos++;
		} else if (c == ' ' || c == '\t' || c == '\v' || c == '\f'){
			pos++;
		} else if (c == '/' && pos + 1 < len && src[pos + 1] == '/'){
			pos += 2;
			while (pos < len && src[pos] != '\n' && src[pos] != '\r') pos++;
		} else if (c == '/' && pos + 1 < len && src[pos + 1] == '*'){
			pos += 2;
			while (pos + 1 < len && !(src[pos] == '*' && src[pos + 1] == '/')){
				if (src[pos] == '\n' || src[pos] == '\r') nl = true;
				pos++;
			}
			if (pos + 1 < len) pos += 2;
		} else if (c == '<' && pos + 3 < len && memcmp(src + pos, "<!--", 4) == 0){
			pos += 4;
			while (pos < len && src[pos] != '\n' && src[pos] != '\r') pos++;
		} else if (nl && c == '-' && pos + 2 < len && memcmp(src + pos, "-->", 3) == 0){
			pos += 3;
			while (pos < len && src[pos] != '\n' && src[pos] != '\r') pos++;
		} else if (pos == 0 && c == '#' && pos + 1 < len && src[pos + 1] == '!'){
			pos += 2;
			while (pos < len && src[pos] != '\n' && src[pos] != '\r') pos++;
		} else {
			break;
		}
	}

	if (pos >= len)
		return Token{ T_EOF, src + len, 0, nl };

	size_t start = pos;
	unsigned char c = (unsigned char)src[pos];

	// String literal
	if (c == '"' || c == '\''){
		char q = (char)c;
		pos++;
		while (pos < len){
			if (src[pos] == '\\' && pos + 1 < len) pos += 2;
			else if (src[pos] == q){ pos++; break; }
			else pos++;
		}
		allow_regex = false;
		return Token{ T_STR, src + start, (uint32_t)(pos - start), nl };
	}

	// Template literal
	if (c == '`'){
		pos++;
		Token t = scan_template(this, start, true);
		t.newline_before = nl;
		return t;
	}

	// Closing brace of ${...} inside template literal
	if (c == '}' && tmpl_depth > 0){
		if (tmpl_braces[tmpl_depth - 1] == 0){
			tmpl_depth--;
			pos++;
			Token t = scan_template(this, start, false);
			t.newline_before = nl;
			return t;
		}
		tmpl_braces[tmpl_depth - 1]--;
		pos++;
		allow_regex = false;
		return Token{ T_RBRACE, src + start, 1, nl };
	}

	// Regex literal
	if (c == '/' && allow_regex && !(pos + 1 < len && (src[pos + 1] == '/' || src[pos + 1] == '*'))){
		pos++;
		bool in_class = false;
		while (pos < len){
			char rc = src[pos];
			if (rc == '\\' && pos + 1 < len){ pos += 2; }
			else if (rc == '['){ in_class = true; pos++; }
			else if (rc == ']'){ in_class = false; pos++; }
			else if (rc == '/' && !in_class){ pos++; break; }
			else if (rc == '\n' || rc == '\r'){ break; }
			else { pos++; }
		}
		while (pos < len && isalpha((unsigned char)src[pos])) pos++;
		allow_regex = false;
		return Token{ T_REGEX, src + start, (uint32_t)(pos - start), nl };
	}

	// Private identifier #name
	if (c == '#' && pos + 1 < len && is_id_start((unsigned char)src[pos + 1])){
		pos += 2;
		while (pos < len && is_id_cont((unsigned char)src[pos])) pos++;
		allow_regex = false;
		return Token{ T_PRIV_IDENT, src + start, (uint32_t)(pos - start), nl };
	}

	// Identifier / keyword
	if (is_id_start(c)){
		pos++;
		while (pos < len && is_id_cont((unsigned char)src[pos])) pos++;
		TokKind k = match_keyword(src + start, pos - start);
		allow_regex = kind_allows_regex_after(k);
		return Token{ k, src + start, (uint32_t)(pos - start), nl };
	}

	// Number literal (decimal, hex, binary, octal, scientific, numeric separators, BigInt)
	if (isdigit(c) || (c == '.' && pos + 1 < len && isdigit((unsigned char)src[pos + 1]))){
		if (c == '0' && pos + 1 < len &&
		    (src[pos + 1] == 'x' || src[pos + 1] == 'X' ||
		     src[pos + 1] == 'b' || src[pos + 1] == 'B' ||
		     src[pos + 1] == 'o' || src[pos + 1] == 'O')){
			pos += 2;
			while (pos < len && (isxdigit((unsigned char)src[pos]) || src[pos] == '_')) pos++;
		} else {
			while (pos < len && (isdigit((unsigned char)src[pos]) || src[pos] == '_')) pos++;
			if (pos < len && src[pos] == '.'){
				pos++;
				while (pos < len && (isdigit((unsigned char)src[pos]) || src[pos] == '_')) pos++;
			}
			if (pos < len && (src[pos] == 'e' || src[pos] == 'E')){
				pos++;
				if (pos < len && (src[pos] == '+' || src[pos] == '-')) pos++;
				while (pos < len && (isdigit((unsigned char)src[pos]) || src[pos] == '_')) pos++;
			}
		}
		if (pos < len && src[pos] == 'n') pos++; // BigInt suffix
		allow_regex = false;
		return Token{ T_NUM, src + start, (uint32_t)(pos - start), nl };
	}

	// Punctuation & multi-char operators
	TokKind k = T_EOF;
	size_t n1 = (pos + 1 < len) ? (unsigned char)src[pos + 1] : 0;
	size_t n2 = (pos + 2 < len) ? (unsigned char)src[pos + 2] : 0;
	size_t n3 = (pos + 3 < len) ? (unsigned char)src[pos + 3] : 0;

	switch (c){
		case '(': pos++; k = T_LPAREN; break;
		case ')': pos++; k = T_RPAREN; break;
		case '{':
			pos++;
			if (tmpl_depth > 0) tmpl_braces[tmpl_depth - 1]++;
			k = T_LBRACE;
			break;
		case '}': pos++; k = T_RBRACE; break;
		case '[': pos++; k = T_LBRACK; break;
		case ']': pos++; k = T_RBRACK; break;
		case ';': pos++; k = T_SEMI; break;
		case ',': pos++; k = T_COMMA; break;
		case ':': pos++; k = T_COLON; break;
		case '~': pos++; k = T_TILDE; break;
		case '.':
			if (n1 == '.' && n2 == '.'){ pos += 3; k = T_ELLIPSIS; }
			else { pos++; k = T_DOT; }
			break;
		case '?':
			if (n1 == '.' && !(n2 >= '0' && n2 <= '9')){ pos += 2; k = T_QDOT; }
			else if (n1 == '?' && n2 == '='){ pos += 3; k = T_NULLISH_EQ; }
			else if (n1 == '?'){ pos += 2; k = T_QQUESTION; }
			else { pos++; k = T_QUESTION; }
			break;
		case '=':
			if (n1 == '>'){ pos += 2; k = T_ARROW; }
			else if (n1 == '=' && n2 == '='){ pos += 3; k = T_SEQ; }
			else if (n1 == '='){ pos += 2; k = T_EQ; }
			else { pos++; k = T_ASSIGN; }
			break;
		case '!':
			if (n1 == '=' && n2 == '='){ pos += 3; k = T_SNEQ; }
			else if (n1 == '='){ pos += 2; k = T_NEQ; }
			else { pos++; k = T_BANG; }
			break;
		case '+':
			if (n1 == '+'){ pos += 2; k = T_INC; }
			else if (n1 == '='){ pos += 2; k = T_PLUS_EQ; }
			else { pos++; k = T_PLUS; }
			break;
		case '-':
			if (n1 == '-'){ pos += 2; k = T_DEC; }
			else if (n1 == '='){ pos += 2; k = T_MINUS_EQ; }
			else { pos++; k = T_MINUS; }
			break;
		case '*':
			if (n1 == '*' && n2 == '='){ pos += 3; k = T_EXP_EQ; }
			else if (n1 == '*'){ pos += 2; k = T_EXP; }
			else if (n1 == '='){ pos += 2; k = T_STAR_EQ; }
			else { pos++; k = T_STAR; }
			break;
		case '/':
			if (n1 == '='){ pos += 2; k = T_SLASH_EQ; }
			else { pos++; k = T_SLASH; }
			break;
		case '%':
			if (n1 == '='){ pos += 2; k = T_PCT_EQ; }
			else { pos++; k = T_PCT; }
			break;
		case '&':
			if (n1 == '&' && n2 == '='){ pos += 3; k = T_LAND_EQ; }
			else if (n1 == '&'){ pos += 2; k = T_LAND; }
			else if (n1 == '='){ pos += 2; k = T_AND_EQ; }
			else { pos++; k = T_BITAND; }
			break;
		case '|':
			if (n1 == '|' && n2 == '='){ pos += 3; k = T_LOR_EQ; }
			else if (n1 == '|'){ pos += 2; k = T_LOR; }
			else if (n1 == '='){ pos += 2; k = T_OR_EQ; }
			else { pos++; k = T_BITOR; }
			break;
		case '^':
			if (n1 == '='){ pos += 2; k = T_XOR_EQ; }
			else { pos++; k = T_BITXOR; }
			break;
		case '<':
			if (n1 == '<' && n2 == '='){ pos += 3; k = T_SHL_EQ; }
			else if (n1 == '<'){ pos += 2; k = T_SHL; }
			else if (n1 == '='){ pos += 2; k = T_LE; }
			else { pos++; k = T_LT; }
			break;
		case '>':
			if (n1 == '>' && n2 == '>' && n3 == '='){ pos += 4; k = T_USHR_EQ; }
			else if (n1 == '>' && n2 == '>'){ pos += 3; k = T_USHR; }
			else if (n1 == '>' && n2 == '='){ pos += 3; k = T_SHR_EQ; }
			else if (n1 == '>'){ pos += 2; k = T_SHR; }
			else if (n1 == '='){ pos += 2; k = T_GE; }
			else { pos++; k = T_GT; }
			break;
		default:
			pos++;
			k = T_EOF;
			break;
	}

	allow_regex = kind_allows_regex_after(k);
	return Token{ k, src + start, (uint32_t)(pos - start), nl };
}

} // namespace tgjs

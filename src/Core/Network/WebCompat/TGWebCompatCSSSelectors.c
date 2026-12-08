//
// TGWebCompatCSSSelectors.c - CSS selector list splitting, Nesting (&) combiner,
// and :is() / :where() / :not(a, b) / :has() expansion for legacy WebKit.
//
#include "TGWebCompatCSSInternal.h"

#define TG_MAX_SEL_BRANCHES 64

typedef struct {
	const char *ptr;
	size_t len;
} tg_slice_t;

static void trim_slice(tg_slice_t *s) {
	while (s->len > 0 && isspace((unsigned char)s->ptr[0])){ s->ptr++; s->len--; }
	while (s->len > 0 && isspace((unsigned char)s->ptr[s->len - 1])) s->len--;
}

/// Split a selector list on top-level commas (outside (), [], and quotes).
static int split_selector_list(const char *sel, size_t len, tg_slice_t *out, int max_out) {
	int count = 0;
	int pd = 0, bd = 0;
	size_t start = 0;
	for (size_t i = 0; i <= len; i++){
		if (i < len && (sel[i] == '"' || sel[i] == '\'')){
			char q = sel[i++];
			while (i < len){
				if (sel[i] == '\\' && i + 1 < len) i += 2;
				else if (sel[i] == q) break;
				else i++;
			}
			continue;
		}
		if (i < len){
			if (sel[i] == '(') pd++;
			else if (sel[i] == ')' && pd > 0) pd--;
			else if (sel[i] == '[') bd++;
			else if (sel[i] == ']' && bd > 0) bd--;
		}
		if (i == len || (pd == 0 && bd == 0 && sel[i] == ',')){
			if (count < max_out){
				tg_slice_t s = { sel + start, i - start };
				trim_slice(&s);
				if (s.len > 0)
					out[count++] = s;
			}
			start = i + 1;
		}
	}
	return count;
}

static int slice_contains_ci(const char *s, size_t len, const char *needle) {
	size_t nlen = strlen(needle);
	if (len < nlen) return 0;
	for (size_t i = 0; i + nlen <= len; i++){
		if (tg_ci_prefix(s + i, len - i, needle))
			return 1;
	}
	return 0;
}

/// Combine parent selector list and nested child selector list (CSS Nesting).
void tg_css_combine_selectors(const char *parent, size_t plen,
                              const char *child, size_t clen,
                              tg_sb_t *out) {
	tg_slice_t ps[TG_MAX_SEL_BRANCHES];
	tg_slice_t cs[TG_MAX_SEL_BRANCHES];
	int np = split_selector_list(parent, plen, ps, TG_MAX_SEL_BRANCHES);
	int nc = split_selector_list(child, clen, cs, TG_MAX_SEL_BRANCHES);
	if (np == 0){
		sb_put(out, child, clen);
		return;
	}
	if (nc == 0){
		sb_put(out, parent, plen);
		return;
	}

	int emitted = 0;
	for (int pi = 0; pi < np && emitted < TG_MAX_SEL_BRANCHES; pi++){
		for (int ci = 0; ci < nc && emitted < TG_MAX_SEL_BRANCHES; ci++){
			if (emitted > 0)
				sb_putc(out, ',');
			emitted++;
			const char *c = cs[ci].ptr;
			size_t cl = cs[ci].len;
			int has_amp = (memchr(c, '&', cl) != NULL);
			if (!has_amp){
				sb_put(out, ps[pi].ptr, ps[pi].len);
				// Combinator at start of child (e.g. "> .x", "+ .x", "~ .x") needs a space either way.
				sb_putc(out, ' ');
				sb_put(out, c, cl);
			} else {
				for (size_t k = 0; k < cl; k++){
					if (c[k] == '&')
						sb_put(out, ps[pi].ptr, ps[pi].len);
					else
						sb_putc(out, c[k]);
				}
			}
		}
	}
}

/// Expand :not(a, b, c) -> :not(a):not(b):not(c) within a single selector branch.
static void expand_not_lists(const char *sel, size_t len, tg_sb_t *out) {
	size_t i = 0;
	while (i < len){
		if (sel[i] == '"' || sel[i] == '\''){
			char q = sel[i];
			size_t start = i++;
			while (i < len){
				if (sel[i] == '\\' && i + 1 < len) i += 2;
				else if (sel[i] == q){ i++; break; }
				else i++;
			}
			sb_put(out, sel + start, i - start);
			continue;
		}
		if (tg_ci_prefix(sel + i, len - i, ":not(")){
			size_t open = i + 4;
			size_t close = tg_find_matching_paren(sel, len, open);
			if (close < len){
				tg_slice_t args[32];
				int nargs = split_selector_list(sel + open + 1, close - open - 1, args, 32);
				if (nargs > 1){
					for (int a = 0; a < nargs; a++){
						sb_puts(out, ":not(");
						sb_put(out, args[a].ptr, args[a].len);
						sb_putc(out, ')');
					}
					i = close + 1;
					continue;
				}
			}
		}
		sb_putc(out, sel[i++]);
	}
}

/// Recursively expand one single selector branch containing :is(...) / :where(...).
static void expand_single_branch(const char *sel, size_t len, tg_sb_t *out,
                                 int *emitted, int depth) {
	if (*emitted >= TG_MAX_SEL_BRANCHES)
		return;
	if (depth > 6){
		if (*emitted > 0) sb_putc(out, ',');
		(*emitted)++;
		expand_not_lists(sel, len, out);
		return;
	}

	// Find first :is( or :where( outside quotes
	size_t fn_pos = len;
	size_t open_pos = len;
	for (size_t i = 0; i < len; i++){
		if (sel[i] == '"' || sel[i] == '\''){
			char q = sel[i++];
			while (i < len){
				if (sel[i] == '\\' && i + 1 < len) i += 2;
				else if (sel[i] == q) break;
				else i++;
			}
			continue;
		}
		if (tg_ci_prefix(sel + i, len - i, ":where(")){
			fn_pos = i;
			open_pos = i + 6;
			break;
		}
		if (tg_ci_prefix(sel + i, len - i, ":is(")){
			fn_pos = i;
			open_pos = i + 3;
			break;
		}
	}

	if (fn_pos == len){
		if (*emitted > 0) sb_putc(out, ',');
		(*emitted)++;
		expand_not_lists(sel, len, out);
		return;
	}

	size_t close_pos = tg_find_matching_paren(sel, len, open_pos);
	if (close_pos >= len){
		if (*emitted > 0) sb_putc(out, ',');
		(*emitted)++;
		expand_not_lists(sel, len, out);
		return;
	}

	tg_slice_t alts[TG_MAX_SEL_BRANCHES];
	int nalts = split_selector_list(sel + open_pos + 1, close_pos - open_pos - 1,
	                                alts, TG_MAX_SEL_BRANCHES);
	if (nalts == 0){
		if (*emitted > 0) sb_putc(out, ',');
		(*emitted)++;
		sb_put(out, sel, fn_pos);
		sb_put(out, sel + close_pos + 1, len - (close_pos + 1));
		return;
	}

	size_t suffix_start = close_pos + 1;
	size_t suffix_len = len - suffix_start;
	for (int a = 0; a < nalts && *emitted < TG_MAX_SEL_BRANCHES; a++){
		tg_sb_t tmp;
		sb_init(&tmp, fn_pos + alts[a].len + suffix_len + 8);
		sb_put(&tmp, sel, fn_pos);
		sb_put(&tmp, alts[a].ptr, alts[a].len);
		sb_put(&tmp, sel + suffix_start, suffix_len);
		if (!tmp.oom)
			expand_single_branch(tmp.data, tmp.len, out, emitted, depth + 1);
		free(tmp.data);
	}
}

/// Expand a full comma-separated selector header:
/// - drops branches containing :has(...) so legacy WebKit keeps valid siblings
/// - expands :is(...) / :where(...) across all comma branches (capped at 64)
/// - expands :not(a, b) -> :not(a):not(b)
void tg_css_expand_selector(const char *sel, size_t len, tg_sb_t *out) {
	tg_slice_t branches[TG_MAX_SEL_BRANCHES];
	int n = split_selector_list(sel, len, branches, TG_MAX_SEL_BRANCHES);
	if (n == 0){
		sb_put(out, sel, len);
		return;
	}

	int emitted = 0;
	for (int i = 0; i < n && emitted < TG_MAX_SEL_BRANCHES; i++){
		// Isolate :has(...) so iOS 6-12 WebKit doesn't invalidate the whole rule.
		if (slice_contains_ci(branches[i].ptr, branches[i].len, ":has("))
			continue;
		expand_single_branch(branches[i].ptr, branches[i].len, out, &emitted, 0);
	}
}

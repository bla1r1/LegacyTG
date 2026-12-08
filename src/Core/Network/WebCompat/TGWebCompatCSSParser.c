//
// TGWebCompatCSSParser.c - Pure-C arena-based CSS Rule-Tree parser,
// @layer/@supports evaluator, and CSS Nesting flattener.
//
#include "../TGWebCompat.h"
#include "TGWebCompatCSSInternal.h"

#define TG_CSS_MAX_DEPTH 64

static char *strip_css_comments(const char *in, size_t len, size_t *out_len) {
	tg_sb_t out;
	sb_init(&out, len + 32);
	size_t i = 0;
	while (i < len){
		if (in[i] == '"' || in[i] == '\''){
			char q = in[i];
			size_t st = i++;
			while (i < len){
				if (in[i] == '\\' && i + 1 < len) i += 2;
				else if (in[i] == q){ i++; break; }
				else i++;
			}
			sb_put(&out, in + st, i - st);
			continue;
		}
		if (in[i] == '/' && i + 1 < len && in[i + 1] == '*'){
			i += 2;
			while (i + 1 < len && !(in[i] == '*' && in[i + 1] == '/')) i++;
			if (i + 1 < len) i += 2;
			sb_putc(&out, ' ');
			continue;
		}
		sb_putc(&out, in[i++]);
	}
	if (out.oom){
		free(out.data);
		return NULL;
	}
	*out_len = out.len;
	return out.data;
}

static tg_css_node_t *node_new(tg_arena_t *arena, tg_css_node_kind_t kind,
                               const char *head, size_t head_len) {
	tg_css_node_t *n = (tg_css_node_t *)tg_arena_calloc(arena, sizeof(tg_css_node_t));
	if (!n) return NULL;
	n->kind = kind;
	n->head = head;
	n->head_len = head_len;
	return n;
}

static void node_append(tg_css_node_t *parent, tg_css_node_t *child) {
	if (!parent || !child) return;
	if (!parent->first_child){
		parent->first_child = child;
		parent->last_child = child;
	} else {
		parent->last_child->next = child;
		parent->last_child = child;
	}
}

static tg_css_node_kind_t classify_at_rule(const char *s, size_t len) {
	if (tg_ci_prefix(s, len, "@layer") && (len == 6 || !isalnum((unsigned char)s[6])))
		return TG_CSS_AT_LAYER;
	if (tg_ci_prefix(s, len, "@media") && (len == 6 || !isalnum((unsigned char)s[6])))
		return TG_CSS_AT_MEDIA;
	if (tg_ci_prefix(s, len, "@container") && (len == 10 || !isalnum((unsigned char)s[10])))
		return TG_CSS_AT_MEDIA;
	if (tg_ci_prefix(s, len, "@supports") && (len == 9 || !isalnum((unsigned char)s[9])))
		return TG_CSS_AT_SUPPORTS;
	if (tg_ci_prefix(s, len, "@font-face") && (len == 10 || !isalnum((unsigned char)s[10])))
		return TG_CSS_AT_FONT_FACE;
	if (tg_ci_prefix(s, len, "@keyframes") || tg_ci_prefix(s, len, "@-webkit-keyframes"))
		return TG_CSS_AT_KEYFRAMES;
	return TG_CSS_AT_OTHER;
}

/// Parse a CSS block body (either top-level sheet, at-rule group, or style rule with nesting).
static size_t parse_block(tg_arena_t *arena, tg_css_node_t *parent,
                          const char *s, size_t len, size_t pos,
                          int allow_decls, int depth) {
	size_t i = pos;
	while (i < len){
		while (i < len && (isspace((unsigned char)s[i]) || s[i] == ';'))
			i++;
		if (i >= len) break;
		if (s[i] == '}'){
			return i + 1;
		}

		size_t start = i;
		size_t colon = len;
		int pd = 0, bd = 0;
		while (i < len){
			if (s[i] == '"' || s[i] == '\''){
				char q = s[i++];
				while (i < len){
					if (s[i] == '\\' && i + 1 < len) i += 2;
					else if (s[i] == q){ i++; break; }
					else i++;
				}
				continue;
			}
			if (s[i] == '(') pd++;
			else if (s[i] == ')' && pd > 0) pd--;
			else if (s[i] == '[') bd++;
			else if (s[i] == ']' && bd > 0) bd--;
			else if (pd == 0 && bd == 0){
				if (s[i] == ':' && colon == len)
					colon = i;
				else if (s[i] == '{' || s[i] == ';' || s[i] == '}')
					break;
			}
			i++;
		}

		if (i < len && s[i] == '{'){
			size_t hend = i;
			while (hend > start && isspace((unsigned char)s[hend - 1])) hend--;
			size_t hlen = hend - start;
			tg_css_node_kind_t kind = (hlen > 0 && s[start] == '@')
				? classify_at_rule(s + start, hlen)
				: TG_CSS_STYLE;
			tg_css_node_t *child = node_new(arena, kind, s + start, hlen);
			node_append(parent, child);
			int child_decls = (kind == TG_CSS_STYLE || kind == TG_CSS_AT_FONT_FACE || kind == TG_CSS_AT_OTHER ||
			                   (allow_decls && (kind == TG_CSS_AT_MEDIA || kind == TG_CSS_AT_SUPPORTS || kind == TG_CSS_AT_LAYER)));
			if (depth < TG_CSS_MAX_DEPTH && child){
				i = parse_block(arena, child, s, len, i + 1, child_decls, depth + 1);
			} else {
				// Skip overly deep block safely
				int d = 1;
				i++;
				while (i < len && d > 0){
					if (s[i] == '{') d++;
					else if (s[i] == '}') d--;
					i++;
				}
			}
			continue;
		}

		// Statement or declaration terminated by ';' or '}' or EOF
		size_t end = i;
		while (end > start && isspace((unsigned char)s[end - 1])) end--;
		if (end > start){
			if (s[start] == '@'){
				// Drop "@layer a, b;" statement; preserve @import/@charset/@namespace
				if (!tg_ci_prefix(s + start, end - start, "@layer")){
					tg_css_node_t *stmt = node_new(arena, TG_CSS_AT_STMT, s + start, end - start);
					node_append(parent, stmt);
				}
			} else if (allow_decls && colon < end){
				size_t pend = colon;
				while (pend > start && isspace((unsigned char)s[pend - 1])) pend--;
				size_t vstart = colon + 1;
				while (vstart < end && isspace((unsigned char)s[vstart])) vstart++;
				if (pend > start && end > vstart){
					tg_css_node_t *decl = node_new(arena, TG_CSS_DECL, s + start, pend - start);
					if (decl){
						decl->val = s + vstart;
						decl->val_len = end - vstart;
						node_append(parent, decl);
					}
				}
			}
		}
		if (i < len && s[i] == ';')
			i++;
	}
	return i;
}

#pragma mark - Variable Collection from Rule-Tree

static int media_prefers_scheme(const char *hdr, size_t len) {
	// Returns: 0 = neutral, 1 = prefers dark, 2 = prefers light
	for (size_t k = 0; k + 20 < len; k++){
		if (tg_ci_prefix(hdr + k, len - k, "prefers-color-scheme")){
			for (size_t m = k + 20; m + 4 <= len; m++){
				if (tg_ci_prefix(hdr + m, len - m, "dark")) return 1;
				if (m + 5 <= len && tg_ci_prefix(hdr + m, len - m, "light")) return 2;
			}
		}
	}
	return 0;
}

static void collect_vars_tree(const tg_css_node_t *node, tg_css_vars_t *vt,
                              int dark, int in_dark_media) {
	for (const tg_css_node_t *c = node->first_child; c; c = c->next){
		if (c->kind == TG_CSS_AT_MEDIA){
			int scheme = media_prefers_scheme(c->head, c->head_len);
			if ((dark && scheme == 2) || (!dark && scheme == 1))
				continue;
			collect_vars_tree(c, vt, dark, in_dark_media || (scheme == 1));
		} else if (c->kind == TG_CSS_AT_SUPPORTS){
			if (tg_css_eval_supports(c->head, c->head_len))
				collect_vars_tree(c, vt, dark, in_dark_media);
		} else if (c->kind == TG_CSS_AT_LAYER || c->kind == TG_CSS_STYLE){
			collect_vars_tree(c, vt, dark, in_dark_media);
		} else if (c->kind == TG_CSS_DECL && c->head_len >= 3 &&
		           c->head[0] == '-' && c->head[1] == '-'){
			size_t vlen = c->val_len;
			// Strip trailing !important from stored variable value
			if (vlen >= 10 && tg_ci_prefix(c->val + vlen - 10, 10, "!important")){
				vlen -= 10;
				while (vlen > 0 && isspace((unsigned char)c->val[vlen - 1])) vlen--;
			}
			tg_css_vars_add(vt, c->head, c->head_len, c->val, vlen, dark && in_dark_media);
		}
	}
}

#pragma mark - Rule-Tree Flattening & Emission

static void emit_node_children(const tg_css_node_t *parent,
                               const char *parent_sel, size_t parent_sel_len,
                               const tg_css_vars_t *vt, int dark,
                               tg_sb_t *out, int depth);

static void emit_style_rule(const tg_css_node_t *rule,
                            const char *parent_sel, size_t parent_sel_len,
                            const tg_css_vars_t *vt, int dark,
                            tg_sb_t *out, int depth) {
	if (depth > TG_CSS_MAX_DEPTH)
		return;

	// Combine with parent selector if nested, then expand :is/:where/:not/:has
	tg_sb_t combined;
	sb_init(&combined, parent_sel_len + rule->head_len + 16);
	if (parent_sel && parent_sel_len > 0)
		tg_css_combine_selectors(parent_sel, parent_sel_len, rule->head, rule->head_len, &combined);
	else
		sb_put(&combined, rule->head, rule->head_len);

	tg_sb_t expanded;
	sb_init(&expanded, combined.len + 32);
	if (!combined.oom)
		tg_css_expand_selector(combined.data, combined.len, &expanded);
	free(combined.data);

	if (expanded.oom || expanded.len == 0){
		free(expanded.data);
		return;
	}

	// Emit this rule's own declarations (plus gap/grid companions)
	tg_css_emit_rule_block(rule, expanded.data, expanded.len, vt, 0, out);

	// Flatten nested rules and bubble nested @media/@supports/@layer
	emit_node_children(rule, expanded.data, expanded.len, vt, dark, out, depth + 1);
	free(expanded.data);
}

static void emit_keyframes_rule(const tg_css_node_t *kf, const tg_css_vars_t *vt, tg_sb_t *out) {
	sb_put(out, kf->head, kf->head_len);
	sb_putc(out, '{');
	for (const tg_css_node_t *frame = kf->first_child; frame; frame = frame->next){
		if (frame->kind == TG_CSS_STYLE)
			tg_css_emit_rule_block(frame, frame->head, frame->head_len, vt, 0, out);
	}
	sb_putc(out, '}');
}

static void emit_node_children(const tg_css_node_t *parent,
                               const char *parent_sel, size_t parent_sel_len,
                               const tg_css_vars_t *vt, int dark,
                               tg_sb_t *out, int depth) {
	if (depth > TG_CSS_MAX_DEPTH)
		return;
	for (const tg_css_node_t *c = parent->first_child; c; c = c->next){
		switch (c->kind){
			case TG_CSS_DECL:
				break; // handled by emit_style_rule
			case TG_CSS_AT_STMT:
				sb_put(out, c->head, c->head_len);
				sb_putc(out, ';');
				break;
			case TG_CSS_AT_LAYER:
				emit_node_children(c, parent_sel, parent_sel_len, vt, dark, out, depth + 1);
				break;
			case TG_CSS_AT_SUPPORTS:
				if (tg_css_eval_supports(c->head, c->head_len)){
					if (parent_sel && parent_sel_len > 0){
						// Nested @supports inside a style rule: emit decls under parent_sel
						tg_css_emit_rule_block(c, parent_sel, parent_sel_len, vt, 0, out);
					}
					emit_node_children(c, parent_sel, parent_sel_len, vt, dark, out, depth + 1);
				}
				break;
			case TG_CSS_AT_MEDIA: {
				tg_css_emit_media_header(c->head, c->head_len, dark, out);
				sb_putc(out, '{');
				if (parent_sel && parent_sel_len > 0){
					// Nested @media inside a style rule: bubble out with parent_sel
					tg_css_emit_rule_block(c, parent_sel, parent_sel_len, vt, 0, out);
				}
				emit_node_children(c, parent_sel, parent_sel_len, vt, dark, out, depth + 1);
				sb_putc(out, '}');
				break;
			}
			case TG_CSS_AT_KEYFRAMES:
				emit_keyframes_rule(c, vt, out);
				break;
			case TG_CSS_AT_FONT_FACE:
				tg_css_emit_rule_block(c, "@font-face", 10, vt, 1, out);
				break;
			case TG_CSS_STYLE:
				emit_style_rule(c, parent_sel, parent_sel_len, vt, dark, out, depth + 1);
				break;
			case TG_CSS_AT_OTHER:
				// Unwrap @container / pass through unknown block at-rules safely
				if (tg_ci_prefix(c->head, c->head_len, "@container")){
					emit_node_children(c, parent_sel, parent_sel_len, vt, dark, out, depth + 1);
				} else {
					tg_css_emit_rule_block(c, c->head, c->head_len, vt, 0, out);
				}
				break;
			case TG_CSS_SHEET:
				break;
		}
	}
}

char *tg_web_rewrite_css(const char *css, size_t len, size_t *out_len) {
	if (!css || !out_len)
		return NULL;
	if (len > TG_WEB_COMPAT_MAX_CSS_BYTES){
		char *copy = (char *)malloc(len + 1);
		if (!copy) return NULL;
		memcpy(copy, css, len);
		copy[len] = '\0';
		*out_len = len;
		return copy;
	}

	size_t clean_len = 0;
	char *clean = strip_css_comments(css, len, &clean_len);
	if (!clean)
		return NULL;

	tg_arena_t arena;
	tg_arena_init(&arena);
	tg_css_node_t *root = node_new(&arena, TG_CSS_SHEET, NULL, 0);
	if (!root){
		tg_arena_destroy(&arena);
		free(clean);
		return NULL;
	}
	parse_block(&arena, root, clean, clean_len, 0, 0, 0);

	tg_css_vars_t *vt = (tg_css_vars_t *)calloc(1, sizeof(*vt));
	if (!vt || arena.oom){
		free(vt);
		tg_arena_destroy(&arena);
		free(clean);
		return NULL;
	}

	int dark = tg_web_compat_is_dark_mode();
	collect_vars_tree(root, vt, dark, 0);

	// Publish theme variables into cross-stylesheet cache (matches GitHub light/dark sheets).
	if (vt->count > 0 &&
	    strstr(clean, "high_contrast") == NULL &&
	    strstr(clean, "colorblind") == NULL &&
	    strstr(clean, "dark_dimmed") == NULL &&
	    strstr(clean, "tritanopia") == NULL){
		int is_dark_sheet = (strstr(clean, "data-color-mode=dark") != NULL ||
		                     strstr(clean, "data-dark-theme") != NULL);
		int is_light_sheet = (strstr(clean, "data-color-mode=light") != NULL ||
		                      strstr(clean, "data-light-theme") != NULL);
		if (!dark){
			if (!is_dark_sheet)
				tg_css_shared_vars_publish(vt, 0);
		} else {
			if (!is_light_sheet || is_dark_sheet)
				tg_css_shared_vars_publish(vt, is_dark_sheet);
		}
	}

	tg_sb_t out;
	sb_init(&out, clean_len + clean_len / 4 + 256);
	emit_node_children(root, NULL, 0, vt, dark, &out, 0);

	free(vt);
	tg_arena_destroy(&arena);
	free(clean);
	if (out.oom){
		free(out.data);
		return NULL;
	}
	*out_len = out.len;
	return out.data;
}

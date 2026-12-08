//
// TGWebCompatCSSInternal.h - Internal types and module entry points for the
// pure-C CSS Rule-Tree rewriter.
//
#ifndef TG_WEB_COMPAT_CSS_INTERNAL_H
#define TG_WEB_COMPAT_CSS_INTERNAL_H

#include "TGWebCompatBuf.h"

#define TG_MAX_CSS_VARS 2048
#define TG_SHARED_CSS_VARS 4096

typedef struct {
	const char *name;
	size_t name_len;
	const char *val;
	size_t val_len;
} tg_css_var_t;

typedef struct {
	tg_css_var_t items[TG_MAX_CSS_VARS];
	size_t count;
} tg_css_vars_t;

typedef enum {
	TG_CSS_SHEET = 0,
	TG_CSS_STYLE,
	TG_CSS_AT_MEDIA,
	TG_CSS_AT_SUPPORTS,
	TG_CSS_AT_LAYER,
	TG_CSS_AT_KEYFRAMES,
	TG_CSS_AT_FONT_FACE,
	TG_CSS_AT_STMT,    // @import, @charset, @namespace, etc. (terminated by ';')
	TG_CSS_AT_OTHER,   // unknown at-rule with '{...}'
	TG_CSS_DECL,       // property: value
} tg_css_node_kind_t;

typedef struct tg_css_node_s {
	tg_css_node_kind_t kind;
	const char *head;   // selector, at-rule header, or property name
	size_t head_len;
	const char *val;    // declaration value (for TG_CSS_DECL)
	size_t val_len;
	struct tg_css_node_s *first_child;
	struct tg_css_node_s *last_child;
	struct tg_css_node_s *next;
} tg_css_node_t;

// TGWebCompatCSSSelectors.c
void tg_css_expand_selector(const char *sel, size_t len, tg_sb_t *out);
void tg_css_combine_selectors(const char *parent, size_t plen,
                              const char *child, size_t clen,
                              tg_sb_t *out);

// TGWebCompatCSSValues.c
void tg_css_vars_add(tg_css_vars_t *vt, const char *name, size_t nlen,
                     const char *val, size_t vlen, int overwrite);
void tg_css_shared_vars_publish(const tg_css_vars_t *vt, int overwrite);
int tg_css_eval_supports(const char *cond, size_t len);
void tg_css_emit_media_header(const char *hdr, size_t len, int dark, tg_sb_t *out);
void tg_css_emit_rule_block(const tg_css_node_t *rule,
                            const char *resolved_sel, size_t sel_len,
                            const tg_css_vars_t *vt,
                            int is_font_face,
                            tg_sb_t *out);

#endif /* TG_WEB_COMPAT_CSS_INTERNAL_H */

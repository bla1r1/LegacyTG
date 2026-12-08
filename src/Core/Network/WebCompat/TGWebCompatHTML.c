//
// TGWebCompatHTML.c - HTML compatibility rewriter for legacy WebKit (iOS 6-12).
// Injects polyfills + base style in <head>, fixes viewport initial-scale,
// strips SRI integrity attributes, propagates dark mode, and rewrites inline
// <style> and <script> blocks.
//
#include "../TGWebCompat.h"
#include "TGWebCompatBuf.h"

/// Copy an opening tag `<...>` while stripping `integrity="..."` attributes.
static void emit_tag_without_integrity(const char *tag, size_t len, tg_sb_t *out) {
	size_t i = 0;
	while (i < len){
		if (i > 0 && isspace((unsigned char)tag[i - 1]) &&
		    tg_ci_prefix(tag + i, len - i, "integrity")){
			size_t j = i + 9;
			while (j < len && isspace((unsigned char)tag[j])) j++;
			if (j < len && tag[j] == '='){
				j++;
				while (j < len && isspace((unsigned char)tag[j])) j++;
				if (j < len && (tag[j] == '"' || tag[j] == '\'')){
					char q = tag[j++];
					while (j < len && tag[j] != q) j++;
					if (j < len) j++;
				} else {
					while (j < len && !isspace((unsigned char)tag[j]) && tag[j] != '>') j++;
				}
				i = j;
				continue;
			}
		}
		sb_putc(out, tag[i++]);
	}
}

/// Extract an attribute's value from `<tag ... attr="val">`. Returns 1 if found.
static int tag_get_attr(const char *tag, size_t len, const char *attr,
                        const char **val_out, size_t *vlen_out) {
	size_t alen = strlen(attr);
	for (size_t i = 1; i + alen < len; i++){
		if (isspace((unsigned char)tag[i - 1]) && tg_ci_prefix(tag + i, len - i, attr)){
			size_t j = i + alen;
			while (j < len && isspace((unsigned char)tag[j])) j++;
			if (j < len && tag[j] == '='){
				j++;
				while (j < len && isspace((unsigned char)tag[j])) j++;
				if (j < len && (tag[j] == '"' || tag[j] == '\'')){
					char q = tag[j++];
					size_t st = j;
					while (j < len && tag[j] != q) j++;
					*val_out = tag + st;
					*vlen_out = j - st;
					return 1;
				}
				size_t st = j;
				while (j < len && !isspace((unsigned char)tag[j]) && tag[j] != '>') j++;
				*val_out = tag + st;
				*vlen_out = j - st;
				return 1;
			}
		}
	}
	return 0;
}

static int tag_has_attr(const char *tag, size_t len, const char *attr) {
	const char *v = NULL;
	size_t vl = 0;
	return tag_get_attr(tag, len, attr, &v, &vl);
}

static int script_tag_is_js(const char *tag, size_t len) {
	if (tag_has_attr(tag, len, "src"))
		return 0;
	if (!tag_has_attr(tag, len, "type"))
		return 1;
	for (size_t i = 0; i < len; i++){
		if (tg_ci_prefix(tag + i, len - i, "javascript") ||
		    tg_ci_prefix(tag + i, len - i, "ecmascript"))
			return 1;
	}
	return 0;
}

static void emit_head_injection(tg_sb_t *out, int dark) {
	sb_puts(out, "<style data-tgcompat=\"1\">html,body{font-family:\"Helvetica Neue\",Helvetica,Arial,sans-serif;max-width:100%!important;overflow-x:hidden!important}button,input[type=button],input[type=submit]{-webkit-appearance:none;background-image:none}button svg,a svg{vertical-align:middle}.sr-only,.visually-hidden,[class*=VisuallyHidden]{position:absolute!important;width:1px!important;height:1px!important;padding:0!important;margin:-1px!important;overflow:hidden!important;clip:rect(0,0,0,0)!important;white-space:nowrap!important;border:0!important}[data-component=buttonContent]{display:-webkit-inline-box!important;-webkit-box-align:center!important;-webkit-box-pack:center!important;-webkit-box-orient:horizontal!important}[data-component=buttonContent]>*{display:inline-block!important;vertical-align:middle}[data-component=buttonContent]>*+*{margin-left:4px}[data-component=Button][data-size=small]{min-width:28px}[data-component=leadingVisual]{display:-webkit-inline-box!important;-webkit-box-align:center!important;-webkit-box-pack:center!important;margin:0!important}nav[data-overflow-mode=wrap] [data-content]:before{display:none!important}[data-component=Breadcrumbs] a{color:inherit!important}header[data-color-mode=dark]{background:#0d1117!important;color:#fff!important}header[data-color-mode=dark] a,header[data-color-mode=dark] button{color:#fff!important}header,nav,[role=toolbar],.pagehead-actions{max-width:100%;overflow-x:auto;-webkit-overflow-scrolling:touch}[data-direction=vertical]{-webkit-box-orient:vertical!important;-webkit-flex-direction:column!important;flex-direction:column!important}[data-justify=start]{-webkit-box-pack:start!important;-webkit-justify-content:flex-start!important;justify-content:flex-start!important}nav[data-overflow-mode=wrap]>ul{display:-webkit-box!important;-webkit-box-orient:horizontal!important;-webkit-box-align:center!important;overflow-x:auto!important;list-style:none!important}nav[data-overflow-mode=wrap]>ul>li{display:inline-block!important;margin-right:4px}.pagehead-actions{display:-webkit-box!important;-webkit-box-orient:horizontal!important;-webkit-box-align:center!important}.pagehead-actions>li{display:inline-block!important;margin-right:6px!important}ul.flex-wrap,ol.flex-wrap{display:block!important}ul.flex-wrap>li,ol.flex-wrap>li{display:inline-block!important;vertical-align:middle;margin-right:6px;margin-bottom:4px}pre,table{max-width:100%;overflow-x:auto}svg{max-width:100%}img{max-width:100%;height:auto}</style>");
	sb_puts(out, "<script data-tgcompat=\"1\">window.__tgDark=");
	sb_putc(out, dark ? '1' : '0');
	sb_putc(out, ';');
	sb_puts(out, tg_web_compat_polyfill_js());
	sb_puts(out, "</script>");
}

/// Ensure `<meta name="viewport" content="width=device-width">` includes `initial-scale=1`.
static void emit_meta_tag(const char *tag, size_t len, tg_sb_t *out) {
	int is_vp = 0, has_scale = 0;
	for (size_t i = 0; i < len; i++){
		if (tg_ci_prefix(tag + i, len - i, "viewport")) is_vp = 1;
		if (tg_ci_prefix(tag + i, len - i, "initial-scale")) has_scale = 1;
	}
	if (!is_vp || has_scale){
		sb_put(out, tag, len);
		return;
	}
	for (size_t i = 0; i < len; i++){
		if (tg_ci_prefix(tag + i, len - i, "width=device-width")){
			sb_put(out, tag, i + 18);
			sb_puts(out, ",initial-scale=1");
			sb_put(out, tag + i + 18, len - (i + 18));
			return;
		}
	}
	sb_put(out, tag, len);
}

/// Rewrite `<html ... data-color-mode="auto" ...>` to `"dark"` when LegacyTG is in dark mode.
static void emit_html_tag(const char *tag, size_t len, int dark, tg_sb_t *out) {
	if (!dark){
		sb_put(out, tag, len);
		return;
	}
	size_t i = 0;
	while (i < len){
		if (i > 0 && isspace((unsigned char)tag[i - 1]) &&
		    tg_ci_prefix(tag + i, len - i, "data-color-mode=")){
			size_t v = i + 16;
			if (v + 6 <= len && (tag[v] == '"' || tag[v] == '\'') &&
			    tg_ci_prefix(tag + v + 1, len - (v + 1), "auto") &&
			    tag[v + 5] == tag[v]){
				sb_puts(out, "data-color-mode=");
				sb_putc(out, tag[v]);
				sb_puts(out, "dark");
				sb_putc(out, tag[v]);
				i = v + 6;
				continue;
			}
		}
		sb_putc(out, tag[i++]);
	}
}

char *tg_web_rewrite_html(const char *html, size_t len, size_t *out_len) {
	if (!html || !out_len)
		return NULL;
	if (len > TG_WEB_COMPAT_MAX_HTML_BYTES){
		char *copy = (char *)malloc(len + 1);
		if (!copy) return NULL;
		memcpy(copy, html, len);
		copy[len] = '\0';
		*out_len = len;
		return copy;
	}

	int dark = tg_web_compat_is_dark_mode();
	tg_sb_t out;
	sb_init(&out, len + 8192);
	int injected = 0;

	size_t i = 0;
	while (i < len){
		if (html[i] != '<'){
			sb_putc(&out, html[i++]);
			continue;
		}

		// <html ...> -> switch data-color-mode="auto" to "dark" when in dark theme
		if (tg_ci_prefix(html + i, len - i, "<html") &&
		    (i + 5 < len && (html[i + 5] == '>' || isspace((unsigned char)html[i + 5])))){
			const char *gt = (const char *)memchr(html + i, '>', len - i);
			if (gt){
				size_t tlen = (size_t)(gt - (html + i)) + 1;
				emit_html_tag(html + i, tlen, dark, &out);
				i += tlen;
				continue;
			}
		}

		// <head ...> -> inject polyfills + base style right after it
		if (!injected && tg_ci_prefix(html + i, len - i, "<head") &&
		    (i + 5 < len && (html[i + 5] == '>' || isspace((unsigned char)html[i + 5])))){
			const char *gt = (const char *)memchr(html + i, '>', len - i);
			if (gt){
				size_t tlen = (size_t)(gt - (html + i)) + 1;
				sb_put(&out, html + i, tlen);
				emit_head_injection(&out, dark);
				injected = 1;
				i += tlen;
				continue;
			}
		}

		// <meta ...> -> add initial-scale=1 to viewport=width=device-width
		if (tg_ci_prefix(html + i, len - i, "<meta") &&
		    (i + 5 < len && isspace((unsigned char)html[i + 5]))){
			const char *gt = (const char *)memchr(html + i, '>', len - i);
			if (gt){
				size_t tlen = (size_t)(gt - (html + i)) + 1;
				emit_meta_tag(html + i, tlen, &out);
				i += tlen;
				continue;
			}
		}

		// <link ...> -> strip integrity attribute
		if (tg_ci_prefix(html + i, len - i, "<link") &&
		    (i + 5 < len && isspace((unsigned char)html[i + 5]))){
			const char *gt = (const char *)memchr(html + i, '>', len - i);
			if (gt){
				size_t tlen = (size_t)(gt - (html + i)) + 1;
				emit_tag_without_integrity(html + i, tlen, &out);
				i += tlen;
				continue;
			}
		}

		// <style ...>...</style> -> rewrite CSS
		if (tg_ci_prefix(html + i, len - i, "<style") &&
		    (i + 6 < len && (html[i + 6] == '>' || isspace((unsigned char)html[i + 6])))){
			const char *gt = (const char *)memchr(html + i, '>', len - i);
			if (gt){
				size_t open_len = (size_t)(gt - (html + i)) + 1;
				size_t body_start = i + open_len;
				size_t close_pos = len;
				for (size_t k = body_start; k + 8 <= len; k++){
					if (tg_ci_prefix(html + k, len - k, "</style>")){
						close_pos = k;
						break;
					}
				}
				if (close_pos < len){
					sb_put(&out, html + i, open_len);
					size_t rlen = 0;
					char *rcss = tg_web_rewrite_css(html + body_start, close_pos - body_start, &rlen);
					if (rcss){
						sb_put(&out, rcss, rlen);
						free(rcss);
					} else {
						sb_put(&out, html + body_start, close_pos - body_start);
					}
					sb_puts(&out, "</style>");
					i = close_pos + 8;
					continue;
				}
			}
		}

		// <script ...>...</script> -> strip integrity, rewrite inline JS
		if (tg_ci_prefix(html + i, len - i, "<script") &&
		    (i + 7 < len && (html[i + 7] == '>' || isspace((unsigned char)html[i + 7])))){
			const char *gt = (const char *)memchr(html + i, '>', len - i);
			if (gt){
				size_t open_len = (size_t)(gt - (html + i)) + 1;
				size_t body_start = i + open_len;
				size_t close_pos = len;
				for (size_t k = body_start; k + 9 <= len; k++){
					if (tg_ci_prefix(html + k, len - k, "</script>")){
						close_pos = k;
						break;
					}
				}
				if (close_pos < len){
					const char *type_val = NULL, *src_val = NULL;
					size_t type_len = 0, src_len = 0;
					int has_type = tag_get_attr(html + i, open_len, "type", &type_val, &type_len);
					int has_src = tag_get_attr(html + i, open_len, "src", &src_val, &src_len);
					size_t blen = close_pos - body_start;

					// <script type="importmap"> -> register with __tgMod.map(...)
					if (has_type && tg_ci_eq(type_val, type_len, "importmap") && !has_src){
						sb_puts(&out, "<script>try{__tgMod.map(");
						sb_put(&out, html + body_start, blen);
						sb_puts(&out, ");}catch(e){}</script>");
						i = close_pos + 9;
						continue;
					}

					// <script type="module" [src="..."]> -> __tgMod.entry / __tgMod.inline
					if (has_type && tg_ci_eq(type_val, type_len, "module")){
						if (has_src && src_len > 0){
							sb_puts(&out, "<script>__tgMod.entry(\"");
							sb_put(&out, src_val, src_len);
							sb_puts(&out, "\");</script>");
						} else if (blen > 0 && blen <= TG_WEB_COMPAT_MAX_JS_BYTES){
							sb_puts(&out, "<script>");
							size_t rlen = 0;
							char *rjs = tg_web_rewrite_js_ex(html + body_start, blen, 2, &rlen);
							if (rjs){
								sb_put(&out, rjs, rlen);
								free(rjs);
							} else {
								sb_put(&out, html + body_start, blen);
							}
							sb_puts(&out, "</script>");
						}
						i = close_pos + 9;
						continue;
					}

					emit_tag_without_integrity(html + i, open_len, &out);
					if (blen > 0 && blen <= TG_WEB_COMPAT_MAX_JS_BYTES &&
					    script_tag_is_js(html + i, open_len)){
						size_t rlen = 0;
						char *rjs = tg_web_rewrite_js(html + body_start, blen, &rlen);
						if (rjs){
							sb_put(&out, rjs, rlen);
							free(rjs);
						} else {
							sb_put(&out, html + body_start, blen);
						}
					} else {
						sb_put(&out, html + body_start, blen);
					}
					sb_puts(&out, "</script>");
					i = close_pos + 9;
					continue;
				}
			}
		}

		sb_putc(&out, html[i++]);
	}

	if (out.oom){
		free(out.data);
		return NULL;
	}
	*out_len = out.len;
	return out.data;
}

//
// TGWebCompat.h - Pure-C CSS, HTML, and JS compatibility rewriter for legacy
// WebKit (iOS 6-12). Runs inside TGWebTLSProtocol off the main thread.
//
// - CSS: unwraps @layer, resolves CSS custom properties var(--x, fallback),
//   rewrites clamp()/inset/space-separated rgb(), adds -webkit- flexbox &
//   transform prefixes, and provides a flex fallback for display:grid.
// - HTML: injects ES6+ Web API polyfills in <head>, strips SRI integrity
//   attributes on rewritten assets, and rewrites inline <style>/<script>.
// - JS: lexer-aware downleveler for const/let, numeric separators, template
//   literals, arrow functions, trailing commas, and nullish coalescing.
//
#ifndef TG_WEB_COMPAT_H
#define TG_WEB_COMPAT_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Max asset sizes rewritten in memory (keeps 32-bit RAM well under 16 MB).
#define TG_WEB_COMPAT_MAX_HTML_BYTES     (1536 * 1024)
#define TG_WEB_COMPAT_MAX_CSS_BYTES      (1024 * 1024)
#define TG_WEB_COMPAT_MAX_JS_BYTES       (512 * 1024)
#define TG_WEB_COMPAT_MAX_WOFF2_IN_BYTES (512 * 1024)
#define TG_WEB_COMPAT_MAX_TTF_OUT_BYTES  (2048 * 1024)

/// Rewrite a CSS stylesheet for iOS 6-12 WebKit.
/// Returns a newly malloc()'d NUL-terminated buffer (caller frees) and sets
/// *out_len, or NULL on error/OOM.
char *tg_web_rewrite_css(const char *css, size_t len, size_t *out_len);

/// Clear the cross-stylesheet CSS custom property cache (e.g. on memory warning).
void tg_web_compat_clear_css_vars(void);

/// Propagate LegacyTG's dark theme to websites (unwraps prefers-color-scheme:dark,
/// publishes dark CSS tokens, and exposes prefers-color-scheme:dark via matchMedia).
/// Clears the cross-stylesheet CSS variable cache whenever the mode changes.
void tg_web_compat_set_dark_mode(int dark);
int tg_web_compat_is_dark_mode(void);

/// Rewrite `@font-face` `format("woff2")` -> `format("truetype")` so iOS 6-9
/// WebKit requests `.woff2` URLs for on-the-fly transcoding. Enabled by default.
void tg_web_compat_set_woff2_rewrite(int enable);
int tg_web_compat_woff2_rewrite(void);

/// Set target iOS version (e.g. 601 for 6.1, 1003 for 10.3, 1205 for 12.5).
/// Controls feature gating: iOS 10+ preserves native var(--x), WOFF2, Proxy,
/// "use strict"; iOS 10.3+ preserves native display:grid; iOS 11+ preserves
/// native <script type="module"> when no importmap is present. Default: 601.
void tg_web_compat_set_ios_version(int version_x100);
int tg_web_compat_ios_version(void);

/// Rewrite an HTML document: inject ES6+ polyfills into <head>, strip SRI
/// integrity attributes, and rewrite inline <style> and <script> blocks.
char *tg_web_rewrite_html(const char *html, size_t len, size_t *out_len);

/// Downlevel ES6-ES2023 syntax to ES5 via C++17 AST transpiler.
char *tg_web_rewrite_js(const char *js, size_t len, size_t *out_len);

/// Downlevel JS with explicit module mode: 0=auto, 1=force __tgMod.def, 2=force __tgMod.inline.
char *tg_web_rewrite_js_ex(const char *js, size_t len, int force_module, size_t *out_len);

/// The compact ES5 polyfill script injected into <head> (for tests/inspection).
const char *tg_web_compat_polyfill_js(void);

/// Decode a WOFF2 font to TTF/OTF in memory (returns 1 on success; caller frees *out).
int tg_web_woff2_to_ttf(const uint8_t *in, size_t in_len,
                        uint8_t **out, size_t *out_len);

#ifdef __cplusplus
}
#endif

#endif /* TG_WEB_COMPAT_H */

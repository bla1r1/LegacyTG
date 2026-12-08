//
// TGWebCompatCSSValues.c - CSS custom property cache, modern color conversion
// (oklch/oklab/lch/lab/color-mix/rgb/hsl), static calc(), @supports evaluator,
// declaration rewriting, gap/grid companion rules, and @font-face WOFF2 rewrite.
//
#include "../TGWebCompat.h"
#include "TGWebCompatCSSInternal.h"

#include <math.h>
#include <pthread.h>
#include <stdio.h>

#ifndef M_PI
#define M_PI 3.14159265358979323846
#endif

#pragma mark - Shared CSS Variable Cache & Mode Flags

typedef struct {
	char *name;
	size_t name_len;
	char *val;
	size_t val_len;
} tg_shared_var_t;

static pthread_mutex_t gSharedVarsLock = PTHREAD_MUTEX_INITIALIZER;
static tg_shared_var_t gSharedVars[TG_SHARED_CSS_VARS];
static size_t gSharedVarsCount = 0;
static volatile int gWebCompatDarkMode = 0;
static volatile int gWebCompatWoff2Rewrite = 1;
static volatile int gWebCompatIOSVersion = 601; // default: iOS 6.1 (full compat)

void tg_web_compat_clear_css_vars(void) {
	pthread_mutex_lock(&gSharedVarsLock);
	for (size_t i = 0; i < gSharedVarsCount; i++){
		free(gSharedVars[i].name);
		free(gSharedVars[i].val);
	}
	gSharedVarsCount = 0;
	pthread_mutex_unlock(&gSharedVarsLock);
}

void tg_web_compat_set_dark_mode(int dark) {
	int val = dark ? 1 : 0;
	pthread_mutex_lock(&gSharedVarsLock);
	int changed = (gWebCompatDarkMode != val);
	gWebCompatDarkMode = val;
	if (changed){
		for (size_t i = 0; i < gSharedVarsCount; i++){
			free(gSharedVars[i].name);
			free(gSharedVars[i].val);
		}
		gSharedVarsCount = 0;
	}
	pthread_mutex_unlock(&gSharedVarsLock);
}

int tg_web_compat_is_dark_mode(void) {
	return gWebCompatDarkMode;
}

void tg_web_compat_set_woff2_rewrite(int enable) {
	gWebCompatWoff2Rewrite = enable ? 1 : 0;
}

int tg_web_compat_woff2_rewrite(void) {
	return gWebCompatWoff2Rewrite;
}

void tg_web_compat_set_ios_version(int version_x100) {
	if (version_x100 < 600) version_x100 = 600;
	gWebCompatIOSVersion = version_x100;
}

int tg_web_compat_ios_version(void) {
	return gWebCompatIOSVersion;
}

void tg_css_shared_vars_publish(const tg_css_vars_t *vt, int overwrite) {
	pthread_mutex_lock(&gSharedVarsLock);
	for (size_t i = 0; i < vt->count; i++){
		const tg_css_var_t *it = &vt->items[i];
		if (it->name_len < 3 || it->val_len == 0 || it->val_len > 256)
			continue;
		size_t found_idx = gSharedVarsCount;
		for (size_t j = 0; j < gSharedVarsCount; j++){
			if (gSharedVars[j].name_len == it->name_len &&
			    memcmp(gSharedVars[j].name, it->name, it->name_len) == 0){
				found_idx = j;
				break;
			}
		}
		if (found_idx < gSharedVarsCount){
			if (overwrite){
				char *vc = (char *)malloc(it->val_len + 1);
				if (vc){
					memcpy(vc, it->val, it->val_len);
					vc[it->val_len] = '\0';
					free(gSharedVars[found_idx].val);
					gSharedVars[found_idx].val = vc;
					gSharedVars[found_idx].val_len = it->val_len;
				}
			}
			continue;
		}
		if (gSharedVarsCount >= TG_SHARED_CSS_VARS)
			break;
		char *nc = (char *)malloc(it->name_len + 1);
		char *vc = (char *)malloc(it->val_len + 1);
		if (!nc || !vc){
			free(nc);
			free(vc);
			break;
		}
		memcpy(nc, it->name, it->name_len); nc[it->name_len] = '\0';
		memcpy(vc, it->val, it->val_len); vc[it->val_len] = '\0';
		gSharedVars[gSharedVarsCount].name = nc;
		gSharedVars[gSharedVarsCount].name_len = it->name_len;
		gSharedVars[gSharedVarsCount].val = vc;
		gSharedVars[gSharedVarsCount].val_len = it->val_len;
		gSharedVarsCount++;
	}
	pthread_mutex_unlock(&gSharedVarsLock);
}

static int shared_vars_lookup(const char *name, size_t nlen, char *out_buf, size_t cap, size_t *out_len) {
	pthread_mutex_lock(&gSharedVarsLock);
	for (size_t i = 0; i < gSharedVarsCount; i++){
		if (gSharedVars[i].name_len == nlen &&
		    memcmp(gSharedVars[i].name, name, nlen) == 0){
			size_t cp = gSharedVars[i].val_len < cap ? gSharedVars[i].val_len : cap;
			memcpy(out_buf, gSharedVars[i].val, cp);
			*out_len = cp;
			pthread_mutex_unlock(&gSharedVarsLock);
			return 1;
		}
	}
	pthread_mutex_unlock(&gSharedVarsLock);
	return 0;
}

static const tg_css_var_t *vars_find(const tg_css_vars_t *vt, const char *name, size_t nlen) {
	for (size_t i = 0; i < vt->count; i++){
		if (vt->items[i].name_len == nlen &&
		    memcmp(vt->items[i].name, name, nlen) == 0)
			return &vt->items[i];
	}
	return NULL;
}

void tg_css_vars_add(tg_css_vars_t *vt, const char *name, size_t nlen,
                     const char *val, size_t vlen, int overwrite) {
	if (nlen < 3 || vlen == 0)
		return;
	for (size_t i = 0; i < vt->count; i++){
		if (vt->items[i].name_len == nlen &&
		    memcmp(vt->items[i].name, name, nlen) == 0){
			if (overwrite){
				vt->items[i].val = val;
				vt->items[i].val_len = vlen;
			}
			return;
		}
	}
	if (vt->count >= TG_MAX_CSS_VARS)
		return;
	tg_css_var_t *it = &vt->items[vt->count++];
	it->name = name;
	it->name_len = nlen;
	it->val = val;
	it->val_len = vlen;
}

#pragma mark - Modern Color Conversion (oklch / oklab / lch / lab / color-mix)

typedef struct {
	double r, g, b, a; // gamma-encoded sRGB in [0, 1]
} tg_rgba_t;

static double clamp01(double v) {
	return v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);
}

static double lin_to_srgb(double c) {
	c = clamp01(c);
	return (c <= 0.0031308) ? (12.92 * c) : (1.055 * pow(c, 1.0 / 2.4) - 0.055);
}

static double srgb_to_lin(double c) {
	c = clamp01(c);
	return (c <= 0.04045) ? (c / 12.92) : pow((c + 0.055) / 1.055, 2.4);
}

static tg_rgba_t oklab_to_srgb(double L, double a, double b, double alpha) {
	double l_ = L + 0.3963377774 * a + 0.2158037573 * b;
	double m_ = L - 0.1055613458 * a - 0.0638541728 * b;
	double s_ = L - 0.0894841775 * a - 1.2914855480 * b;
	double l = l_ * l_ * l_;
	double m = m_ * m_ * m_;
	double s = s_ * s_ * s_;
	tg_rgba_t out;
	out.r = lin_to_srgb(+4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s);
	out.g = lin_to_srgb(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s);
	out.b = lin_to_srgb(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s);
	out.a = clamp01(alpha);
	return out;
}

static void srgb_to_oklab(tg_rgba_t c, double *L, double *a, double *b) {
	double r = srgb_to_lin(c.r), g = srgb_to_lin(c.g), bl = srgb_to_lin(c.b);
	double l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * bl);
	double m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * bl);
	double s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * bl);
	*L = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
	*a = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
	*b = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
}

static tg_rgba_t cielab_to_srgb(double L, double a, double b, double alpha) {
	// CIE Lab (D50) -> XYZ (D50) -> Bradford D50->D65 -> linear sRGB
	double fy = (L + 16.0) / 116.0;
	double fx = a / 500.0 + fy;
	double fz = fy - b / 200.0;
	const double eps = 216.0 / 24389.0;
	const double kap = 24389.0 / 27.0;
	double xr = (fx * fx * fx > eps) ? (fx * fx * fx) : ((116.0 * fx - 16.0) / kap);
	double yr = (L > kap * eps) ? pow((L + 16.0) / 116.0, 3.0) : (L / kap);
	double zr = (fz * fz * fz > eps) ? (fz * fz * fz) : ((116.0 * fz - 16.0) / kap);
	double X50 = xr * 0.96422;
	double Y50 = yr * 1.00000;
	double Z50 = zr * 0.82521;
	double X =  0.9555766 * X50 - 0.0230393 * Y50 + 0.0631636 * Z50;
	double Y = -0.0282895 * X50 + 1.0099416 * Y50 + 0.0210077 * Z50;
	double Z =  0.0122982 * X50 - 0.0204830 * Y50 + 1.3299098 * Z50;
	tg_rgba_t out;
	out.r = lin_to_srgb( 3.2404542 * X - 1.5371385 * Y - 0.4985314 * Z);
	out.g = lin_to_srgb(-0.9692660 * X + 1.8760108 * Y + 0.0415560 * Z);
	out.b = lin_to_srgb( 0.0556434 * X - 0.2040259 * Y + 1.0572252 * Z);
	out.a = clamp01(alpha);
	return out;
}

static void emit_rgba_color(tg_rgba_t c, tg_sb_t *out) {
	int r = (int)floor(clamp01(c.r) * 255.0 + 0.5);
	int g = (int)floor(clamp01(c.g) * 255.0 + 0.5);
	int b = (int)floor(clamp01(c.b) * 255.0 + 0.5);
	char buf[64];
	if (c.a >= 0.999)
		snprintf(buf, sizeof(buf), "rgb(%d,%d,%d)", r, g, b);
	else
		snprintf(buf, sizeof(buf), "rgba(%d,%d,%d,%.3g)", r, g, b, clamp01(c.a));
	sb_puts(out, buf);
}

static int parse_num_unit(const char *s, size_t len, double *val, double pct_scale) {
	if (len == 0) return 0;
	if (tg_ci_eq(s, len, "none")){ *val = 0.0; return 1; }
	char tmp[64];
	size_t cp = len < sizeof(tmp) - 1 ? len : sizeof(tmp) - 1;
	memcpy(tmp, s, cp);
	tmp[cp] = '\0';
	char *ep = NULL;
	double v = strtod(tmp, &ep);
	if (ep == tmp) return 0;
	if (*ep == '%') v = (v / 100.0) * pct_scale;
	*val = v;
	return 1;
}

static int parse_angle_rad(const char *s, size_t len, double *rad) {
	if (len == 0) return 0;
	if (tg_ci_eq(s, len, "none")){ *rad = 0.0; return 1; }
	char tmp[64];
	size_t cp = len < sizeof(tmp) - 1 ? len : sizeof(tmp) - 1;
	memcpy(tmp, s, cp);
	tmp[cp] = '\0';
	char *ep = NULL;
	double v = strtod(tmp, &ep);
	if (ep == tmp) return 0;
	if (tg_ci_prefix(ep, strlen(ep), "rad")) *rad = v;
	else if (tg_ci_prefix(ep, strlen(ep), "grad")) *rad = v * (M_PI / 200.0);
	else if (tg_ci_prefix(ep, strlen(ep), "turn")) *rad = v * (2.0 * M_PI);
	else *rad = v * (M_PI / 180.0);
	return 1;
}

/// Tokenize space-separated color components with optional `/ alpha`.
static int tokenize_color_args(const char *inner, size_t ilen,
                               const char *toks[5], size_t tlens[5], int *slash_idx) {
	int ntoks = 0;
	*slash_idx = -1;
	size_t i = 0;
	while (i < ilen && ntoks < 5){
		while (i < ilen && isspace((unsigned char)inner[i])) i++;
		if (i >= ilen) break;
		if (inner[i] == '/'){
			*slash_idx = ntoks;
			i++;
			continue;
		}
		size_t start = i;
		while (i < ilen && !isspace((unsigned char)inner[i]) && inner[i] != '/')
			i++;
		toks[ntoks] = inner + start;
		tlens[ntoks] = i - start;
		ntoks++;
	}
	return ntoks;
}

static int parse_perceptual_color(int kind, const char *inner, size_t ilen, tg_rgba_t *out) {
	// kind: 0=oklch, 1=oklab, 2=lch, 3=lab
	const char *toks[5];
	size_t tlens[5];
	int slash_idx = -1;
	int n = tokenize_color_args(inner, ilen, toks, tlens, &slash_idx);
	if (n < 3) return 0;
	double alpha = 1.0;
	if (slash_idx == 3 && n == 4){
		if (!parse_num_unit(toks[3], tlens[3], &alpha, 1.0)) return 0;
	} else if (slash_idx >= 0 || n != 3){
		return 0;
	}
	double c0 = 0, c1 = 0, c2 = 0;
	if (kind == 0){ // oklch(L C H)
		if (!parse_num_unit(toks[0], tlens[0], &c0, 1.0)) return 0;
		if (!parse_num_unit(toks[1], tlens[1], &c1, 0.4)) return 0;
		if (!parse_angle_rad(toks[2], tlens[2], &c2)) return 0;
		*out = oklab_to_srgb(c0, c1 * cos(c2), c1 * sin(c2), alpha);
		return 1;
	}
	if (kind == 1){ // oklab(L a b)
		if (!parse_num_unit(toks[0], tlens[0], &c0, 1.0)) return 0;
		if (!parse_num_unit(toks[1], tlens[1], &c1, 0.4)) return 0;
		if (!parse_num_unit(toks[2], tlens[2], &c2, 0.4)) return 0;
		*out = oklab_to_srgb(c0, c1, c2, alpha);
		return 1;
	}
	if (kind == 2){ // lch(L C H)
		if (!parse_num_unit(toks[0], tlens[0], &c0, 100.0)) return 0;
		if (!parse_num_unit(toks[1], tlens[1], &c1, 150.0)) return 0;
		if (!parse_angle_rad(toks[2], tlens[2], &c2)) return 0;
		*out = cielab_to_srgb(c0, c1 * cos(c2), c1 * sin(c2), alpha);
		return 1;
	}
	// lab(L a b)
	if (!parse_num_unit(toks[0], tlens[0], &c0, 100.0)) return 0;
	if (!parse_num_unit(toks[1], tlens[1], &c1, 125.0)) return 0;
	if (!parse_num_unit(toks[2], tlens[2], &c2, 125.0)) return 0;
	*out = cielab_to_srgb(c0, c1, c2, alpha);
	return 1;
}

static int hex_nibble(char c) {
	if (c >= '0' && c <= '9') return c - '0';
	if (c >= 'a' && c <= 'f') return c - 'a' + 10;
	if (c >= 'A' && c <= 'F') return c - 'A' + 10;
	return -1;
}

static int parse_css_color(const char *s, size_t len, tg_rgba_t *out) {
	while (len > 0 && isspace((unsigned char)*s)){ s++; len--; }
	while (len > 0 && isspace((unsigned char)s[len - 1])) len--;
	if (len == 0) return 0;

	if (s[0] == '#'){
		if (len == 4 || len == 5){
			int r = hex_nibble(s[1]), g = hex_nibble(s[2]), b = hex_nibble(s[3]);
			int a = (len == 5) ? hex_nibble(s[4]) : 15;
			if (r < 0 || g < 0 || b < 0 || a < 0) return 0;
			out->r = (r * 17) / 255.0; out->g = (g * 17) / 255.0;
			out->b = (b * 17) / 255.0; out->a = (a * 17) / 255.0;
			return 1;
		}
		if (len == 7 || len == 9){
			int r1 = hex_nibble(s[1]), r2 = hex_nibble(s[2]);
			int g1 = hex_nibble(s[3]), g2 = hex_nibble(s[4]);
			int b1 = hex_nibble(s[5]), b2 = hex_nibble(s[6]);
			int a1 = (len == 9) ? hex_nibble(s[7]) : 15;
			int a2 = (len == 9) ? hex_nibble(s[8]) : 15;
			if (r1<0||r2<0||g1<0||g2<0||b1<0||b2<0||a1<0||a2<0) return 0;
			out->r = (r1 * 16 + r2) / 255.0; out->g = (g1 * 16 + g2) / 255.0;
			out->b = (b1 * 16 + b2) / 255.0; out->a = (a1 * 16 + a2) / 255.0;
			return 1;
		}
		return 0;
	}
	if (tg_ci_eq(s, len, "transparent")){ *out = (tg_rgba_t){0, 0, 0, 0}; return 1; }
	if (tg_ci_eq(s, len, "black")){ *out = (tg_rgba_t){0, 0, 0, 1}; return 1; }
	if (tg_ci_eq(s, len, "white")){ *out = (tg_rgba_t){1, 1, 1, 1}; return 1; }
	if (tg_ci_eq(s, len, "red")){ *out = (tg_rgba_t){1, 0, 0, 1}; return 1; }
	if (tg_ci_eq(s, len, "green")){ *out = (tg_rgba_t){0, 128.0/255.0, 0, 1}; return 1; }
	if (tg_ci_eq(s, len, "blue")){ *out = (tg_rgba_t){0, 0, 1, 1}; return 1; }
	if (tg_ci_eq(s, len, "gray") || tg_ci_eq(s, len, "grey")){
		*out = (tg_rgba_t){128.0/255.0, 128.0/255.0, 128.0/255.0, 1}; return 1;
	}

	// rgb(...) / rgba(...)
	if ((tg_ci_prefix(s, len, "rgb(") || tg_ci_prefix(s, len, "rgba(")) && s[len - 1] == ')'){
		size_t open = (s[3] == '(') ? 3 : 4;
		const char *in = s + open + 1;
		size_t ilen = len - open - 2;
		double vals[4] = {0, 0, 0, 1};
		int cnt = 0;
		size_t i = 0;
		while (i < ilen && cnt < 4){
			while (i < ilen && (isspace((unsigned char)in[i]) || in[i] == ',' || in[i] == '/')) i++;
			if (i >= ilen) break;
			size_t st = i;
			while (i < ilen && !isspace((unsigned char)in[i]) && in[i] != ',' && in[i] != '/') i++;
			double scale = (cnt < 3) ? 255.0 : 1.0;
			if (!parse_num_unit(in + st, i - st, &vals[cnt], scale)) return 0;
			cnt++;
		}
		if (cnt < 3) return 0;
		out->r = clamp01(vals[0] / 255.0);
		out->g = clamp01(vals[1] / 255.0);
		out->b = clamp01(vals[2] / 255.0);
		out->a = clamp01(vals[3]);
		return 1;
	}
	if (tg_ci_prefix(s, len, "oklch(") && s[len - 1] == ')')
		return parse_perceptual_color(0, s + 6, len - 7, out);
	if (tg_ci_prefix(s, len, "oklab(") && s[len - 1] == ')')
		return parse_perceptual_color(1, s + 6, len - 7, out);
	if (tg_ci_prefix(s, len, "lch(") && s[len - 1] == ')')
		return parse_perceptual_color(2, s + 4, len - 5, out);
	if (tg_ci_prefix(s, len, "lab(") && s[len - 1] == ')')
		return parse_perceptual_color(3, s + 4, len - 5, out);
	return 0;
}

static int parse_mix_part(const char *s, size_t len, tg_rgba_t *col, double *pct, int *has_pct) {
	while (len > 0 && isspace((unsigned char)*s)){ s++; len--; }
	while (len > 0 && isspace((unsigned char)s[len - 1])) len--;
	*has_pct = 0;
	*pct = 0.0;
	// Split trailing percentage (e.g. "#fff 20%" or "20% #fff")
	// Find top-level space outside (...)
	int pd = 0;
	size_t sp = len;
	for (size_t i = 0; i < len; i++){
		if (s[i] == '(') pd++;
		else if (s[i] == ')' && pd > 0) pd--;
		else if (pd == 0 && isspace((unsigned char)s[i])){ sp = i; break; }
	}
	if (sp < len){
		const char *a = s; size_t al = sp;
		const char *b = s + sp; size_t bl = len - sp;
		while (bl > 0 && isspace((unsigned char)*b)){ b++; bl--; }
		if (bl > 1 && b[bl - 1] == '%' && parse_num_unit(b, bl, pct, 100.0)){
			*has_pct = 1;
			return parse_css_color(a, al, col);
		}
		if (al > 1 && a[al - 1] == '%' && parse_num_unit(a, al, pct, 100.0)){
			*has_pct = 1;
			return parse_css_color(b, bl, col);
		}
	}
	return parse_css_color(s, len, col);
}

static int try_eval_color_mix(const char *inner, size_t ilen, tg_sb_t *out) {
	// Split 3 top-level comma arguments: in <space>, <c1>, <c2>
	size_t c1 = ilen, c2 = ilen;
	int pd = 0;
	for (size_t i = 0; i < ilen; i++){
		if (inner[i] == '(') pd++;
		else if (inner[i] == ')' && pd > 0) pd--;
		else if (pd == 0 && inner[i] == ','){
			if (c1 == ilen) c1 = i;
			else { c2 = i; break; }
		}
	}
	if (c1 >= ilen || c2 >= ilen) return 0;

	int use_oklab = 0;
	for (size_t i = 0; i + 5 <= c1; i++){
		if (tg_ci_prefix(inner + i, c1 - i, "oklab") || tg_ci_prefix(inner + i, c1 - i, "oklch")){
			use_oklab = 1;
			break;
		}
	}

	tg_rgba_t col1, col2;
	double p1 = 50.0, p2 = 50.0;
	int h1 = 0, h2 = 0;
	if (!parse_mix_part(inner + c1 + 1, c2 - (c1 + 1), &col1, &p1, &h1)) return 0;
	if (!parse_mix_part(inner + c2 + 1, ilen - (c2 + 1), &col2, &p2, &h2)) return 0;

	if (!h1 && !h2){ p1 = 50.0; p2 = 50.0; }
	else if (h1 && !h2){ p2 = 100.0 - p1; }
	else if (!h1 && h2){ p1 = 100.0 - p2; }
	if (p1 < 0) p1 = 0;
	if (p2 < 0) p2 = 0;
	double sum = p1 + p2;
	if (sum <= 0.0) return 0;
	double alpha_mult = (sum < 100.0) ? (sum / 100.0) : 1.0;
	double w1 = p1 / sum, w2 = p2 / sum;

	tg_rgba_t res;
	double a = (col1.a * w1 + col2.a * w2);
	if (a <= 1e-6){
		res = (tg_rgba_t){0, 0, 0, 0};
	} else if (use_oklab){
		double L1, a1, b1, L2, a2, b2;
		srgb_to_oklab(col1, &L1, &a1, &b1);
		srgb_to_oklab(col2, &L2, &a2, &b2);
		double L = (L1 * col1.a * w1 + L2 * col2.a * w2) / a;
		double oa = (a1 * col1.a * w1 + a2 * col2.a * w2) / a;
		double ob = (b1 * col1.a * w1 + b2 * col2.a * w2) / a;
		res = oklab_to_srgb(L, oa, ob, a * alpha_mult);
	} else {
		res.r = (col1.r * col1.a * w1 + col2.r * col2.a * w2) / a;
		res.g = (col1.g * col1.a * w1 + col2.g * col2.a * w2) / a;
		res.b = (col1.b * col1.a * w1 + col2.b * col2.a * w2) / a;
		res.a = a * alpha_mult;
	}
	emit_rgba_color(res, out);
	return 1;
}

/// Rewrite modern space-separated rgb/hsl(A B C / alpha) -> rgba/hsla(A,B,C,alpha).
static int try_rewrite_modern_color(const char *fn3, const char *inner, size_t ilen, tg_sb_t *out) {
	if (memchr(inner, ',', ilen) != NULL)
		return 0;
	const char *toks[5];
	size_t tlens[5];
	int slash_idx = -1;
	int ntoks = tokenize_color_args(inner, ilen, toks, tlens, &slash_idx);
	if (ntoks < 3)
		return 0;
	if (slash_idx == 3 && ntoks == 4){
		sb_puts(out, fn3); sb_puts(out, "a(");
		sb_put(out, toks[0], tlens[0]); sb_putc(out, ',');
		sb_put(out, toks[1], tlens[1]); sb_putc(out, ',');
		sb_put(out, toks[2], tlens[2]); sb_putc(out, ',');
		if (tlens[3] > 1 && toks[3][tlens[3] - 1] == '%'){
			double pct = 0;
			parse_num_unit(toks[3], tlens[3], &pct, 1.0);
			char abuf[32];
			snprintf(abuf, sizeof(abuf), "%.3g", pct);
			sb_puts(out, abuf);
		} else {
			sb_put(out, toks[3], tlens[3]);
		}
		sb_putc(out, ')');
		return 1;
	}
	if (slash_idx < 0 && ntoks == 3){
		sb_puts(out, fn3); sb_putc(out, '(');
		sb_put(out, toks[0], tlens[0]); sb_putc(out, ',');
		sb_put(out, toks[1], tlens[1]); sb_putc(out, ',');
		sb_put(out, toks[2], tlens[2]);
		sb_putc(out, ')');
		return 1;
	}
	return 0;
}

#pragma mark - Static calc() & Value Expansion

static int try_eval_static_calc(const char *inner, size_t ilen, tg_sb_t *out) {
	const char *p = inner, *end = inner + ilen;
	while (p < end && isspace((unsigned char)*p)) p++;
	if (p >= end) return 0;
	char tmp[128];
	size_t cp = (size_t)(end - p);
	if (cp >= sizeof(tmp)) return 0;
	memcpy(tmp, p, cp); tmp[cp] = '\0';

	char *ep1 = NULL;
	double a = strtod(tmp, &ep1);
	if (ep1 == tmp) return 0;
	const char *u1s = ep1;
	while (*ep1 && (isalpha((unsigned char)*ep1) || *ep1 == '%')) ep1++;
	size_t u1l = (size_t)(ep1 - u1s);
	while (*ep1 && isspace((unsigned char)*ep1)) ep1++;
	char op = *ep1;
	if (op != '*' && op != '/' && op != '+' && op != '-') return 0;
	ep1++;
	while (*ep1 && isspace((unsigned char)*ep1)) ep1++;

	char *ep2 = NULL;
	double b = strtod(ep1, &ep2);
	if (ep2 == ep1) return 0;
	const char *u2s = ep2;
	while (*ep2 && (isalpha((unsigned char)*ep2) || *ep2 == '%')) ep2++;
	size_t u2l = (size_t)(ep2 - u2s);
	while (*ep2 && isspace((unsigned char)*ep2)) ep2++;
	if (*ep2 != '\0') return 0;

	double res = 0;
	const char *us = "";
	size_t ul = 0;
	if (op == '*'){
		if (u1l > 0 && u2l > 0) return 0;
		res = a * b;
		us = (u1l > 0) ? u1s : u2s; ul = (u1l > 0) ? u1l : u2l;
	} else if (op == '/'){
		if (b == 0.0 || u2l > 0) return 0;
		res = a / b; us = u1s; ul = u1l;
	} else {
		if (u1l != u2l || memcmp(u1s, u2s, u1l) != 0) return 0;
		res = (op == '+') ? (a + b) : (a - b); us = u1s; ul = u1l;
	}
	char numbuf[48];
	snprintf(numbuf, sizeof(numbuf), "%.4g", res);
	sb_puts(out, numbuf);
	if (ul > 0) sb_put(out, us, ul);
	return 1;
}

static int slice_has_ci(const char *s, size_t len, const char *needle);

static void expand_value(const char *val, size_t vlen, const tg_css_vars_t *vt,
                         tg_sb_t *out, int depth) {
	if (depth > 8){
		sb_put(out, val, vlen);
		return;
	}
	size_t i = 0;
	while (i < vlen){
		if (val[i] == '"' || val[i] == '\''){
			char q = val[i];
			size_t start = i++;
			while (i < vlen){
				if (val[i] == '\\' && i + 1 < vlen) i += 2;
				else if (val[i] == q){ i++; break; }
				else i++;
			}
			sb_put(out, val + start, i - start);
			continue;
		}
		// 8-digit (#RRGGBBAA) and 4-digit (#RGBA) hex colors -> rgba(r,g,b,a) for iOS 6-9
		if (val[i] == '#' && (i == 0 || !isalnum((unsigned char)val[i - 1]))){
			size_t h = i + 1;
			while (h < vlen && isxdigit((unsigned char)val[h])) h++;
			size_t hlen = h - (i + 1);
			if ((hlen == 8 || hlen == 4) &&
			    (h >= vlen || (!isalnum((unsigned char)val[h]) && val[h] != '-' && val[h] != '_'))){
				tg_rgba_t c;
				if (parse_css_color(val + i, h - i, &c)){
					emit_rgba_color(c, out);
					i = h;
					continue;
				}
			}
		}
		int at_word_start = (i == 0 || (!isalnum((unsigned char)val[i - 1]) && val[i - 1] != '-'));
		// var(--name [, fallback])
		if (at_word_start && tg_ci_prefix(val + i, vlen - i, "var(")){
			size_t close = tg_find_matching_paren(val, vlen, i + 3);
			if (close < vlen){
				size_t inner_start = i + 4, inner_end = close, comma = inner_end;
				int pd = 0;
				for (size_t k = inner_start; k < inner_end; k++){
					if (val[k] == '(') pd++;
					else if (val[k] == ')' && pd > 0) pd--;
					else if (pd == 0 && val[k] == ','){ comma = k; break; }
				}
				size_t ns = inner_start, ne = comma;
				while (ns < ne && isspace((unsigned char)val[ns])) ns++;
				while (ne > ns && isspace((unsigned char)val[ne - 1])) ne--;
				const tg_css_var_t *found = vars_find(vt, val + ns, ne - ns);
				if (found){
					expand_value(found->val, found->val_len, vt, out, depth + 1);
				} else {
					char shared_buf[256];
					size_t shared_len = 0;
					if (shared_vars_lookup(val + ns, ne - ns, shared_buf, sizeof(shared_buf), &shared_len)){
						expand_value(shared_buf, shared_len, vt, out, depth + 1);
					} else if (comma < inner_end){
						size_t fs = comma + 1, fe = inner_end;
						while (fs < fe && isspace((unsigned char)val[fs])) fs++;
						while (fe > fs && isspace((unsigned char)val[fe - 1])) fe--;
						expand_value(val + fs, fe - fs, vt, out, depth + 1);
					} else if (slice_has_ci(val + ns, ne - ns, "borderColor") ||
					           slice_has_ci(val + ns, ne - ns, "border-color") ||
					           slice_has_ci(val + ns, ne - ns, "border-default") ||
					           slice_has_ci(val + ns, ne - ns, "border-muted") ||
					           slice_has_ci(val + ns, ne - ns, "divider-color")){
						// Avoid falling back to harsh currentColor (#000) if a component CSS
						// loads in parallel before the theme token sheet populates gSharedVars.
						sb_puts(out, tg_web_compat_is_dark_mode() ? "#30363d" : "#d1d9e0");
					} else if (slice_has_ci(val + ns, ne - ns, "borderWidth")){
						sb_puts(out, "1px");
					} else if (slice_has_ci(val + ns, ne - ns, "fgColor-default") ||
					           slice_has_ci(val + ns, ne - ns, "color-fg-default")){
						sb_puts(out, tg_web_compat_is_dark_mode() ? "#f0f6fc" : "#1f2328");
					} else if (slice_has_ci(val + ns, ne - ns, "fgColor-muted") ||
					           slice_has_ci(val + ns, ne - ns, "color-fg-muted")){
						sb_puts(out, tg_web_compat_is_dark_mode() ? "#9198a1" : "#59636e");
					}
				}
				i = close + 1;
				continue;
			}
		}
		// color-mix(...)
		if (at_word_start && tg_ci_prefix(val + i, vlen - i, "color-mix(")){
			size_t close = tg_find_matching_paren(val, vlen, i + 9);
			if (close < vlen){
				tg_sb_t ci;
				sb_init(&ci, close - i + 16);
				expand_value(val + i + 10, close - (i + 10), vt, &ci, depth + 1);
				if (!ci.oom && try_eval_color_mix(ci.data, ci.len, out)){
					free(ci.data);
					i = close + 1;
					continue;
				}
				free(ci.data);
			}
		}
		// oklch / oklab / lch / lab
		if (at_word_start &&
		    (tg_ci_prefix(val + i, vlen - i, "oklch(") || tg_ci_prefix(val + i, vlen - i, "oklab(") ||
		     tg_ci_prefix(val + i, vlen - i, "lch(") || tg_ci_prefix(val + i, vlen - i, "lab("))){
			int kind = tg_ci_prefix(val + i, vlen - i, "oklch(") ? 0 :
			           tg_ci_prefix(val + i, vlen - i, "oklab(") ? 1 :
			           tg_ci_prefix(val + i, vlen - i, "lch(") ? 2 : 3;
			size_t open = i + (kind < 2 ? 5 : 3);
			size_t close = tg_find_matching_paren(val, vlen, open);
			if (close < vlen){
				tg_sb_t ci;
				sb_init(&ci, close - open + 16);
				expand_value(val + open + 1, close - open - 1, vt, &ci, depth + 1);
				tg_rgba_t rgba;
				if (!ci.oom && parse_perceptual_color(kind, ci.data, ci.len, &rgba)){
					emit_rgba_color(rgba, out);
					free(ci.data);
					i = close + 1;
					continue;
				}
				free(ci.data);
			}
		}
		// calc(...)
		if (at_word_start && tg_ci_prefix(val + i, vlen - i, "calc(")){
			size_t close = tg_find_matching_paren(val, vlen, i + 4);
			if (close < vlen){
				tg_sb_t ci;
				sb_init(&ci, close - i + 16);
				expand_value(val + i + 5, close - (i + 5), vt, &ci, depth + 1);
				if (!ci.oom){
					if (!try_eval_static_calc(ci.data, ci.len, out)){
						sb_puts(out, "-webkit-calc(");
						sb_put(out, ci.data, ci.len);
						sb_putc(out, ')');
					}
					free(ci.data);
					i = close + 1;
					continue;
				}
				free(ci.data);
			}
		}
		// max(a, b) / min(a, b) -> first arg (e.g. GitHub Primer --borderWidth-thin: max(1px, 0.0625rem) -> 1px)
		if (at_word_start &&
		    (tg_ci_prefix(val + i, vlen - i, "max(") || tg_ci_prefix(val + i, vlen - i, "min("))){
			size_t close = tg_find_matching_paren(val, vlen, i + 3);
			if (close < vlen){
				size_t comma = close;
				int pd = 0;
				for (size_t k = i + 4; k < close; k++){
					if (val[k] == '(') pd++;
					else if (val[k] == ')' && pd > 0) pd--;
					else if (pd == 0 && val[k] == ','){ comma = k; break; }
				}
				size_t as = i + 4, ae = comma;
				while (as < ae && isspace((unsigned char)val[as])) as++;
				while (ae > as && isspace((unsigned char)val[ae - 1])) ae--;
				if (ae > as){
					expand_value(val + as, ae - as, vt, out, depth + 1);
					i = close + 1;
					continue;
				}
			}
		}
		// light-dark(lightVal, darkVal) -> pick active LegacyTG theme branch
		if (at_word_start && tg_ci_prefix(val + i, vlen - i, "light-dark(")){
			size_t close = tg_find_matching_paren(val, vlen, i + 10);
			if (close < vlen){
				size_t comma = close;
				int pd = 0;
				for (size_t k = i + 11; k < close; k++){
					if (val[k] == '(') pd++;
					else if (val[k] == ')' && pd > 0) pd--;
					else if (pd == 0 && val[k] == ','){ comma = k; break; }
				}
				if (comma < close){
					int dk = tg_web_compat_is_dark_mode();
					size_t bs = dk ? (comma + 1) : (i + 11);
					size_t be = dk ? close : comma;
					while (bs < be && isspace((unsigned char)val[bs])) bs++;
					while (be > bs && isspace((unsigned char)val[be - 1])) be--;
					expand_value(val + bs, be - bs, vt, out, depth + 1);
					i = close + 1;
					continue;
				}
			}
		}
		// clamp(min, preferred, max) -> preferred
		if (at_word_start && tg_ci_prefix(val + i, vlen - i, "clamp(")){
			size_t close = tg_find_matching_paren(val, vlen, i + 5);
			if (close < vlen){
				size_t c1 = close, c2 = close;
				int pd = 0;
				for (size_t k = i + 6; k < close; k++){
					if (val[k] == '(') pd++;
					else if (val[k] == ')' && pd > 0) pd--;
					else if (pd == 0 && val[k] == ','){
						if (c1 == close) c1 = k;
						else { c2 = k; break; }
					}
				}
				if (c1 < close && c2 < close){
					size_t ps = c1 + 1, pe = c2;
					while (ps < pe && isspace((unsigned char)val[ps])) ps++;
					while (pe > ps && isspace((unsigned char)val[pe - 1])) pe--;
					expand_value(val + ps, pe - ps, vt, out, depth + 1);
					i = close + 1;
					continue;
				}
			}
		}
		// Modern rgb/rgba/hsl/hsla(A B C / alpha)
		if (at_word_start &&
		    (tg_ci_prefix(val + i, vlen - i, "rgb(") || tg_ci_prefix(val + i, vlen - i, "rgba(") ||
		     tg_ci_prefix(val + i, vlen - i, "hsl(") || tg_ci_prefix(val + i, vlen - i, "hsla("))){
			int is_hsl = tg_ci_prefix(val + i, vlen - i, "hsl");
			int has_a = tg_ci_prefix(val + i, vlen - i, is_hsl ? "hsla(" : "rgba(");
			size_t open = i + (has_a ? 4 : 3);
			size_t close = tg_find_matching_paren(val, vlen, open);
			if (close < vlen){
				tg_sb_t ci;
				sb_init(&ci, close - open + 16);
				expand_value(val + open + 1, close - open - 1, vt, &ci, depth + 1);
				if (!ci.oom && try_rewrite_modern_color(is_hsl ? "hsl" : "rgb", ci.data, ci.len, out)){
					free(ci.data);
					i = close + 1;
					continue;
				}
				free(ci.data);
			}
		}
		sb_putc(out, val[i++]);
	}
}

#pragma mark - @supports Static Evaluator & @media Rewriter

static int eval_supports_atom(const char *s, size_t len) {
	while (len > 0 && isspace((unsigned char)*s)){ s++; len--; }
	while (len > 0 && isspace((unsigned char)s[len - 1])) len--;
	if (len == 0) return 0;

	if (tg_ci_prefix(s, len, "selector(")){
		// selector(:is(...)) / selector(:where(...)) are expanded by us; :has() is not.
		for (size_t i = 9; i + 5 <= len; i++){
			if (tg_ci_prefix(s + i, len - i, ":has(") ||
			    tg_ci_prefix(s + i, len - i, ":focus-visible"))
				return 0;
		}
		return 1;
	}

	const char *colon = (const char *)memchr(s, ':', len);
	if (!colon) return 0;
	const char *prop = s;
	size_t plen = (size_t)(colon - s);
	while (plen > 0 && isspace((unsigned char)prop[plen - 1])) plen--;
	const char *val = colon + 1;
	size_t vlen = len - (size_t)(val - s);
	while (vlen > 0 && isspace((unsigned char)*val)){ val++; vlen--; }
	while (vlen > 0 && isspace((unsigned char)val[vlen - 1])) vlen--;

	// Explicitly unsupported modern features on iOS 6-12
	static const char *const kUnsupported[] = {
		"container-type", "container-name", "container", "backdrop-filter",
		"aspect-ratio", "scroll-snap-type", "anchor-name", "animation-timeline",
		"accent-color", "overscroll-behavior", "content-visibility", "contain",
		"text-wrap", "overflow-anchor", "scrollbar-width", "scrollbar-color",
	};
	for (size_t i = 0; i < sizeof(kUnsupported) / sizeof(kUnsupported[0]); i++){
		if (tg_ci_eq(prop, plen, kUnsupported[i]))
			return 0;
	}
	if (tg_ci_eq(prop, plen, "display") && tg_ci_prefix(val, vlen, "subgrid"))
		return 0;
	// Properties supported natively or polyfilled by our rewriter
	if (plen >= 2 && prop[0] == '-' && prop[1] == '-')
		return 1;
	return 1;
}

static int eval_supports_expr(const char *s, size_t len, int depth) {
	if (depth > 12) return 0;
	while (len > 0 && isspace((unsigned char)*s)){ s++; len--; }
	while (len > 0 && isspace((unsigned char)s[len - 1])) len--;
	if (len == 0) return 0;

	// Strip outer matching parens if they wrap the entire expression
	if (s[0] == '(' && tg_find_matching_paren(s, len, 0) == len - 1){
		// If inside has top-level `and`/`or`/`not` or nested `(`, recurse; else atom
		const char *inner = s + 1;
		size_t ilen = len - 2;
		int has_paren = (memchr(inner, '(', ilen) != NULL);
		if (!has_paren || tg_ci_prefix(inner, ilen, "selector("))
			return eval_supports_atom(inner, ilen);
		return eval_supports_expr(inner, ilen, depth + 1);
	}

	// Scan for top-level ` or ` (lowest precedence) then ` and `
	for (int pass = 0; pass < 2; pass++){
		const char *op = (pass == 0) ? "or" : "and";
		size_t olen = (pass == 0) ? 2 : 3;
		int pd = 0;
		for (size_t i = 0; i + olen < len; i++){
			if (s[i] == '(') pd++;
			else if (s[i] == ')' && pd > 0) pd--;
			else if (pd == 0 && i > 0 &&
			         (isspace((unsigned char)s[i - 1]) || s[i - 1] == ')') &&
			         tg_ci_prefix(s + i, len - i, op) &&
			         (isspace((unsigned char)s[i + olen]) || s[i + olen] == '(')){
				int lhs = eval_supports_expr(s, i, depth + 1);
				int rhs = eval_supports_expr(s + i + olen, len - (i + olen), depth + 1);
				return (pass == 0) ? (lhs || rhs) : (lhs && rhs);
			}
		}
	}

	if (tg_ci_prefix(s, len, "not") && len > 3 &&
	    (isspace((unsigned char)s[3]) || s[3] == '(')){
		return !eval_supports_expr(s + 3, len - 3, depth + 1);
	}
	return eval_supports_atom(s, len);
}

int tg_css_eval_supports(const char *cond, size_t len) {
	// Skip leading "@supports" if present
	while (len > 0 && isspace((unsigned char)*cond)){ cond++; len--; }
	if (tg_ci_prefix(cond, len, "@supports")){
		cond += 9;
		len -= 9;
	}
	return eval_supports_expr(cond, len, 0);
}

static double parse_media_px_term(const char **pp, const char *end, int *ok) {
	const char *p = *pp;
	while (p < end && isspace((unsigned char)*p)) p++;
	char *e = NULL;
	char buf[48];
	size_t n = (size_t)(end - p);
	if (n >= sizeof(buf)) n = sizeof(buf) - 1;
	memcpy(buf, p, n);
	buf[n] = '\0';
	double v = strtod(buf, &e);
	if (e == buf){ *ok = 0; return 0.0; }
	p += (size_t)(e - buf);
	size_t rem = (size_t)(end - p);
	if (rem >= 3 && tg_ci_prefix(p, rem, "rem")){ v *= 16.0; p += 3; }
	else if (rem >= 2 && tg_ci_prefix(p, rem, "em")){ v *= 16.0; p += 2; }
	else if (rem >= 2 && tg_ci_prefix(p, rem, "px")){ p += 2; }
	else if (v != 0.0){ *ok = 0; return 0.0; }
	*pp = p;
	*ok = 1;
	return v;
}

static void format_px_num(double total, tg_sb_t *out) {
	char num[32];
	double rounded = (double)(long long)(total + (total >= 0 ? 0.5 : -0.5));
	if (fabs(total - rounded) < 0.005)
		snprintf(num, sizeof(num), "%lldpx", (long long)rounded);
	else
		snprintf(num, sizeof(num), "%.2fpx", total);
	sb_puts(out, num);
}

static void emit_media_length(const char *v, size_t vl, tg_sb_t *out) {
	while (vl > 0 && isspace((unsigned char)*v)){ v++; vl--; }
	while (vl > 0 && isspace((unsigned char)v[vl - 1])) vl--;
	if (vl > 6 && tg_ci_prefix(v, vl, "calc(") && v[vl - 1] == ')'){
		const char *p = v + 5;
		const char *end = v + vl - 1;
		int ok = 0;
		double total = parse_media_px_term(&p, end, &ok);
		if (ok){
			while (p < end){
				while (p < end && isspace((unsigned char)*p)) p++;
				if (p >= end) break;
				char op = *p++;
				if (op != '+' && op != '-'){ ok = 0; break; }
				int ok2 = 0;
				double rhs = parse_media_px_term(&p, end, &ok2);
				if (!ok2){ ok = 0; break; }
				total = (op == '+') ? (total + rhs) : (total - rhs);
			}
			if (ok){
				format_px_num(total, out);
				return;
			}
		}
	}
	// iOS 6 WebKit mis-evaluates rem/em inside @media queries (treats 63.25rem as 63.25px);
	// convert bare rem/em lengths to px using the standard 16px root font size.
	if (vl >= 3 && (tg_ci_prefix(v + vl - 3, 3, "rem") || tg_ci_prefix(v + vl - 2, 2, "em"))){
		const char *p = v;
		const char *end = v + vl;
		int ok = 0;
		double px = parse_media_px_term(&p, end, &ok);
		if (ok && p == end){
			format_px_num(px, out);
			return;
		}
	}
	sb_put(out, v, vl);
}

void tg_css_emit_media_header(const char *hdr, size_t len, int dark, tg_sb_t *out) {
	size_t pcs = len;
	int has_dim = 0;
	for (size_t k = 0; k < len; k++){
		if (pcs == len && tg_ci_prefix(hdr + k, len - k, "prefers-color-scheme"))
			pcs = k;
		if (tg_ci_prefix(hdr + k, len - k, "width") || tg_ci_prefix(hdr + k, len - k, "height"))
			has_dim = 1;
	}
	if (pcs < len && !has_dim){
		int is_dark_q = 0, is_light_q = 0;
		for (size_t m = pcs + 20; m < len; m++){
			if (tg_ci_prefix(hdr + m, len - m, "dark")){ is_dark_q = 1; break; }
			if (tg_ci_prefix(hdr + m, len - m, "light")){ is_light_q = 1; break; }
		}
		if (is_dark_q || is_light_q){
			int match = is_dark_q ? dark : !dark;
			sb_puts(out, match ? "@media all" : "@media not all");
			return;
		}
	}

	size_t i = 0;
	// Lower @container [name] (...) -> @media (...) for iOS 6-12 WebKit
	if (tg_ci_prefix(hdr, len, "@container")){
		size_t paren = 10;
		while (paren < len && hdr[paren] != '(') paren++;
		if (paren < len){
			sb_puts(out, "@media ");
			i = paren;
		}
	}
	while (i < len){
		if (hdr[i] == '('){
			size_t j = i + 1;
			while (j < len && isspace((unsigned char)hdr[j])) j++;
			int is_w = tg_ci_prefix(hdr + j, len - j, "width");
			int is_h = !is_w && tg_ci_prefix(hdr + j, len - j, "height");
			int is_mm = !is_w && !is_h &&
			            (tg_ci_prefix(hdr + j, len - j, "min-width") ||
			             tg_ci_prefix(hdr + j, len - j, "max-width") ||
			             tg_ci_prefix(hdr + j, len - j, "min-height") ||
			             tg_ci_prefix(hdr + j, len - j, "max-height"));
			if (is_mm){
				size_t close = tg_find_matching_paren(hdr, len, i);
				if (close < len){
					const char *col = (const char *)memchr(hdr + j, ':', close - j);
					if (col){
						size_t cpos = (size_t)(col - hdr);
						sb_put(out, hdr + i, cpos - i + 1);
						emit_media_length(hdr + cpos + 1, close - (cpos + 1), out);
						sb_putc(out, ')');
						i = close + 1;
						continue;
					}
				}
			}
			if (is_w || is_h){
				size_t k = j + (is_w ? 5 : 6);
				while (k < len && isspace((unsigned char)hdr[k])) k++;
				const char *prefix = NULL;
				size_t op_len = 0;
				if (k + 1 < len && hdr[k] == '>' && hdr[k + 1] == '='){ prefix = "min-"; op_len = 2; }
				else if (k + 1 < len && hdr[k] == '<' && hdr[k + 1] == '='){ prefix = "max-"; op_len = 2; }
				else if (k < len && hdr[k] == '>'){ prefix = "min-"; op_len = 1; }
				else if (k < len && hdr[k] == '<'){ prefix = "max-"; op_len = 1; }
				if (prefix){
					size_t close = tg_find_matching_paren(hdr, len, i);
					if (close < len){
						size_t vstart = k + op_len;
						while (vstart < close && isspace((unsigned char)hdr[vstart])) vstart++;
						size_t vend = close;
						while (vend > vstart && isspace((unsigned char)hdr[vend - 1])) vend--;
						sb_putc(out, '(');
						sb_puts(out, prefix);
						sb_puts(out, is_w ? "width:" : "height:");
						emit_media_length(hdr + vstart, vend - vstart, out);
						sb_putc(out, ')');
						i = close + 1;
						continue;
					}
				}
			}
		}
		sb_putc(out, hdr[i++]);
	}
}

#pragma mark - Declaration & Companion Rule Emission

static int needs_webkit_prefix(const char *prop, size_t plen) {
	static const char *const kProps[] = {
		"flex-direction", "flex-wrap", "justify-content", "align-items",
		"align-self", "align-content", "flex-grow", "flex-shrink", "flex-basis",
		"flex", "order", "transform", "transition", "animation",
		"box-sizing", "appearance", "user-select",
	};
	for (size_t i = 0; i < sizeof(kProps) / sizeof(kProps[0]); i++){
		if (tg_ci_eq(prop, plen, kProps[i]))
			return 1;
	}
	return 0;
}

typedef struct {
	int is_flex;
	int is_grid;
	int is_column;
	int grid_cols;
	char gap_row[32];
	char gap_col[32];
} tg_rule_meta_t;

static int is_simple_length(const char *s, size_t len) {
	if (len == 0 || len >= 30) return 0;
	if (!isdigit((unsigned char)s[0]) && s[0] != '.') return 0;
	for (size_t i = 0; i < len; i++){
		if (isspace((unsigned char)s[i]) || s[i] == '(' || s[i] == ')')
			return 0;
	}
	return 1;
}

static int parse_grid_col_count(const char *v, size_t vl) {
	// repeat(N, ...)
	if (tg_ci_prefix(v, vl, "repeat(")){
		int n = atoi(v + 7);
		if (n >= 2 && n <= 12) return n;
	}
	// Space-separated "1fr 1fr ..."
	int frs = 0;
	size_t i = 0;
	while (i < vl){
		while (i < vl && isspace((unsigned char)v[i])) i++;
		if (i >= vl) break;
		size_t st = i;
		while (i < vl && !isspace((unsigned char)v[i])) i++;
		if (i - st >= 2 && tg_ci_prefix(v + i - 2, 2, "fr"))
			frs++;
		else
			return 0;
	}
	return (frs >= 2 && frs <= 12) ? frs : 0;
}

static void rewrite_font_face_src(const char *v, size_t vl, tg_sb_t *out) {
	size_t i = 0;
	while (i < vl){
		if (tg_ci_prefix(v + i, vl - i, "format(")){
			size_t close = tg_find_matching_paren(v, vl, i + 6);
			if (close < vl){
				const char *in = v + i + 7;
				size_t il = close - (i + 7);
				while (il > 0 && (isspace((unsigned char)*in) || *in == '"' || *in == '\'')){ in++; il--; }
				while (il > 0 && (isspace((unsigned char)in[il - 1]) || in[il - 1] == '"' || in[il - 1] == '\'')) il--;
				if (tg_ci_eq(in, il, "woff2")){
					sb_puts(out, "format(\"truetype\")");
					i = close + 1;
					continue;
				}
			}
		}
		sb_putc(out, v[i++]);
	}
}

static int slice_has_ci(const char *s, size_t len, const char *needle) {
	size_t nlen = strlen(needle);
	if (len < nlen) return 0;
	for (size_t i = 0; i + nlen <= len; i++){
		if (tg_ci_prefix(s + i, len - i, needle)) return 1;
	}
	return 0;
}

static void emit_declaration(const char *prop, size_t plen,
                             const char *val, size_t vlen,
                             const tg_css_vars_t *vt,
                             int is_font_face,
                             tg_rule_meta_t *meta,
                             tg_sb_t *out) {
	// iOS 10+ supports CSS custom properties natively: preserve --var definitions
	// so live JS theme switches and animations continue to work.
	int ios_ver = tg_web_compat_ios_version();
	if (plen >= 2 && prop[0] == '-' && prop[1] == '-'){
		if (ios_ver >= 1000){
			sb_put(out, prop, plen);
			sb_putc(out, ':');
			sb_put(out, val, vlen);
			sb_putc(out, ';');
		}
		return;
	}

	tg_sb_t ev;
	sb_init(&ev, vlen + 32);
	if (ios_ver >= 1000 && !slice_has_ci(val, vlen, "oklch(") && !slice_has_ci(val, vlen, "oklab(") &&
	    !slice_has_ci(val, vlen, "color-mix(") && !slice_has_ci(val, vlen, "clamp(") &&
	    !slice_has_ci(val, vlen, "max(") && !slice_has_ci(val, vlen, "min(") &&
	    !slice_has_ci(val, vlen, "light-dark(") &&
	    !slice_has_ci(val, vlen, "lch(") && !slice_has_ci(val, vlen, "lab(") &&
	    !slice_has_ci(val, vlen, "rgb(") && !slice_has_ci(val, vlen, "hsl(")){
		// On iOS 10+, preserve native var(--x) expressions when they don't feed
		// into modern color functions or clamp() that iOS 10-12 lack.
		sb_put(&ev, val, vlen);
	} else {
		expand_value(val, vlen, vt, &ev, 0);
	}
	if (ev.oom){
		free(ev.data);
		return;
	}
	const char *v = ev.data;
	size_t vl = ev.len;
	while (vl > 0 && isspace((unsigned char)*v)){ v++; vl--; }
	while (vl > 0 && isspace((unsigned char)v[vl - 1])) vl--;
	if (vl == 0){
		free(ev.data);
		return;
	}

	// @font-face src: rewrite format("woff2") -> format("truetype") so iOS 6-9 requests it
	if (is_font_face && tg_web_compat_woff2_rewrite() && tg_ci_eq(prop, plen, "src")){
		sb_puts(out, "src:");
		rewrite_font_face_src(v, vl, out);
		sb_putc(out, ';');
		free(ev.data);
		return;
	}

	// display: flex / inline-flex / grid / inline-grid
	if (tg_ci_eq(prop, plen, "display")){
		if (tg_ci_eq(v, vl, "flex")){
			meta->is_flex = 1;
			sb_puts(out, "display:-webkit-box;display:-webkit-flex;display:flex;");
			free(ev.data); return;
		}
		if (tg_ci_eq(v, vl, "inline-flex")){
			meta->is_flex = 1;
			sb_puts(out, "display:-webkit-inline-box;display:-webkit-inline-flex;display:inline-flex;");
			free(ev.data); return;
		}
		if (tg_ci_eq(v, vl, "grid")){
			meta->is_grid = 1;
			if (ios_ver >= 1003)
				sb_puts(out, "display:grid;");
			else
				sb_puts(out, "display:block;display:-webkit-flex;-webkit-flex-wrap:wrap;display:flex;flex-wrap:wrap;");
			free(ev.data); return;
		}
		if (tg_ci_eq(v, vl, "inline-grid")){
			meta->is_grid = 1;
			if (ios_ver >= 1003)
				sb_puts(out, "display:inline-grid;");
			else
				sb_puts(out, "display:-webkit-inline-box;-webkit-box-orient:horizontal;-webkit-box-align:center;-webkit-box-pack:center;display:-webkit-inline-flex;-webkit-align-items:center;-webkit-justify-content:center;display:inline-flex;align-items:center;justify-content:center;");
			free(ev.data); return;
		}
	}

	// gap / row-gap / column-gap (emit grid-* aliases for iOS 10.3-11 + record for flex companion)
	if (tg_ci_eq(prop, plen, "gap")){
		const char *sp = (const char *)memchr(v, ' ', vl);
		if (!sp && is_simple_length(v, vl)){
			memcpy(meta->gap_row, v, vl); meta->gap_row[vl] = '\0';
			memcpy(meta->gap_col, v, vl); meta->gap_col[vl] = '\0';
		} else if (sp){
			size_t l1 = (size_t)(sp - v);
			const char *v2 = sp + 1;
			size_t l2 = vl - l1 - 1;
			while (l2 > 0 && isspace((unsigned char)*v2)){ v2++; l2--; }
			if (is_simple_length(v, l1)){ memcpy(meta->gap_row, v, l1); meta->gap_row[l1] = '\0'; }
			if (is_simple_length(v2, l2)){ memcpy(meta->gap_col, v2, l2); meta->gap_col[l2] = '\0'; }
		}
		sb_puts(out, "grid-gap:"); sb_put(out, v, vl);
		sb_puts(out, ";gap:"); sb_put(out, v, vl); sb_putc(out, ';');
		free(ev.data); return;
	}
	if (tg_ci_eq(prop, plen, "row-gap")){
		if (is_simple_length(v, vl)){ memcpy(meta->gap_row, v, vl); meta->gap_row[vl] = '\0'; }
		sb_puts(out, "grid-row-gap:"); sb_put(out, v, vl);
		sb_puts(out, ";row-gap:"); sb_put(out, v, vl); sb_putc(out, ';');
		free(ev.data); return;
	}
	if (tg_ci_eq(prop, plen, "column-gap")){
		if (is_simple_length(v, vl)){ memcpy(meta->gap_col, v, vl); meta->gap_col[vl] = '\0'; }
		sb_puts(out, "grid-column-gap:"); sb_put(out, v, vl);
		sb_puts(out, ";column-gap:"); sb_put(out, v, vl); sb_putc(out, ';');
		free(ev.data); return;
	}
	if (tg_ci_eq(prop, plen, "grid-template-columns")){
		meta->grid_cols = parse_grid_col_count(v, vl);
	}

	// 2009 iOS 6 flexbox properties
	if (tg_ci_eq(prop, plen, "flex-direction")){
		if (tg_ci_prefix(v, vl, "column")){ meta->is_column = 1; sb_puts(out, "-webkit-box-orient:vertical;"); }
		else if (tg_ci_prefix(v, vl, "row")) sb_puts(out, "-webkit-box-orient:horizontal;");
	} else if (tg_ci_eq(prop, plen, "justify-content")){
		if (tg_ci_prefix(v, vl, "space-between")) sb_puts(out, "-webkit-box-pack:justify;");
		else if (tg_ci_prefix(v, vl, "center")) sb_puts(out, "-webkit-box-pack:center;");
		else if (tg_ci_prefix(v, vl, "flex-end") || tg_ci_eq(v, vl, "end")) sb_puts(out, "-webkit-box-pack:end;");
		else if (tg_ci_prefix(v, vl, "flex-start") || tg_ci_eq(v, vl, "start")) sb_puts(out, "-webkit-box-pack:start;");
	} else if (tg_ci_eq(prop, plen, "align-items")){
		if (tg_ci_prefix(v, vl, "center")) sb_puts(out, "-webkit-box-align:center;");
		else if (tg_ci_prefix(v, vl, "flex-end") || tg_ci_eq(v, vl, "end")) sb_puts(out, "-webkit-box-align:end;");
		else if (tg_ci_prefix(v, vl, "flex-start") || tg_ci_eq(v, vl, "start")) sb_puts(out, "-webkit-box-align:start;");
		else if (tg_ci_prefix(v, vl, "stretch")) sb_puts(out, "-webkit-box-align:stretch;");
	} else if (tg_ci_eq(prop, plen, "place-items")){
		if (tg_ci_prefix(v, vl, "center"))
			sb_puts(out, "-webkit-box-align:center;-webkit-box-pack:center;-webkit-align-items:center;align-items:center;justify-items:center;");
	} else if (tg_ci_eq(prop, plen, "place-content")){
		if (tg_ci_prefix(v, vl, "center"))
			sb_puts(out, "-webkit-box-align:center;-webkit-box-pack:center;-webkit-align-content:center;align-content:center;-webkit-justify-content:center;justify-content:center;");
	} else if (tg_ci_eq(prop, plen, "flex-wrap")){
		if (tg_ci_prefix(v, vl, "wrap")){
			sb_puts(out, "-webkit-box-orient:vertical;-webkit-flex-wrap:wrap;flex-wrap:wrap;");
			free(ev.data); return;
		}
	} else if (tg_ci_eq(prop, plen, "appearance") || tg_ci_eq(prop, plen, "-webkit-appearance")){
		if (tg_ci_eq(v, vl, "button")){
			sb_puts(out, "-webkit-appearance:none;appearance:none;");
			free(ev.data); return;
		}
	} else if (tg_ci_eq(prop, plen, "flex-grow")){
		sb_puts(out, "-webkit-box-flex:"); sb_put(out, v, vl); sb_putc(out, ';');
	} else if (tg_ci_eq(prop, plen, "flex")){
		if (vl > 0 && isdigit((unsigned char)v[0])){
			size_t n = 0;
			while (n < vl && (isdigit((unsigned char)v[n]) || v[n] == '.')) n++;
			sb_puts(out, "-webkit-box-flex:"); sb_put(out, v, n); sb_putc(out, ';');
		}
	} else if (tg_ci_eq(prop, plen, "font-family")){
		if (strstr(v, "ui-sans-serif") || strstr(v, "system-ui")){
			sb_puts(out, "font-family:\"Helvetica Neue\",Helvetica,Arial,sans-serif;");
			free(ev.data); return;
		}
	}

	// clip-path: rect(0 0 0 0) / inset(50%) (.sr-only screen-reader hiding on iOS 6-12)
	if (tg_ci_eq(prop, plen, "clip-path") &&
	    (slice_has_ci(v, vl, "rect(0") || slice_has_ci(v, vl, "inset(50%") || slice_has_ci(v, vl, "inset(100%"))){
		sb_puts(out, "clip:rect(0,0,0,0);");
	}

	if (tg_ci_eq(prop, plen, "inset")){
		// Expand 1/2/3/4-value inset shorthand -> top/right/bottom/left
		const char *toks[4];
		size_t tlens[4];
		int nt = 0;
		size_t ti = 0;
		while (ti < vl && nt < 4){
			while (ti < vl && isspace((unsigned char)v[ti])) ti++;
			if (ti >= vl) break;
			size_t ts = ti;
			int pd = 0;
			while (ti < vl && (pd > 0 || !isspace((unsigned char)v[ti]))){
				if (v[ti] == '(') pd++;
				else if (v[ti] == ')' && pd > 0) pd--;
				ti++;
			}
			toks[nt] = v + ts;
			tlens[nt] = ti - ts;
			nt++;
		}
		if (nt >= 1 && nt <= 4){
			int t = 0, r = (nt >= 2 ? 1 : 0), b = (nt >= 3 ? 2 : 0), l = (nt == 4 ? 3 : r);
			sb_puts(out, "top:"); sb_put(out, toks[t], tlens[t]);
			sb_puts(out, ";right:"); sb_put(out, toks[r], tlens[r]);
			sb_puts(out, ";bottom:"); sb_put(out, toks[b], tlens[b]);
			sb_puts(out, ";left:"); sb_put(out, toks[l], tlens[l]);
			sb_putc(out, ';');
			free(ev.data); return;
		}
	}

	static const struct { const char *from; const char *a; const char *b; } kLogical[] = {
		{"margin-inline",       "margin-left",   "margin-right"},
		{"margin-block",        "margin-top",    "margin-bottom"},
		{"padding-inline",      "padding-left",  "padding-right"},
		{"padding-block",       "padding-top",   "padding-bottom"},
		{"inset-inline",        "left",          "right"},
		{"inset-block",         "top",           "bottom"},
		{"margin-inline-start", "margin-left",   NULL},
		{"margin-inline-end",   "margin-right",  NULL},
		{"margin-block-start",  "margin-top",    NULL},
		{"margin-block-end",    "margin-bottom", NULL},
		{"padding-inline-start","padding-left",  NULL},
		{"padding-inline-end",  "padding-right", NULL},
		{"padding-block-start", "padding-top",   NULL},
		{"padding-block-end",   "padding-bottom",NULL},
		{"inline-size",         "width",         NULL},
		{"block-size",          "height",        NULL},
		{"min-inline-size",     "min-width",     NULL},
		{"max-inline-size",     "max-width",     NULL},
		{"min-block-size",      "min-height",    NULL},
		{"max-block-size",      "max-height",    NULL},
		{"border-inline-start", "border-left",   NULL},
		{"border-inline-end",   "border-right",  NULL},
		{"border-block-start",  "border-top",    NULL},
		{"border-block-end",    "border-bottom", NULL},
	};
	for (size_t li = 0; li < sizeof(kLogical) / sizeof(kLogical[0]); li++){
		if (tg_ci_eq(prop, plen, kLogical[li].from)){
			if (!kLogical[li].b){
				sb_puts(out, kLogical[li].a); sb_putc(out, ':');
				sb_put(out, v, vl); sb_putc(out, ';');
				free(ev.data); return;
			}
			const char *sp = (const char *)memchr(v, ' ', vl);
			if (!sp){
				sb_puts(out, kLogical[li].a); sb_putc(out, ':'); sb_put(out, v, vl); sb_putc(out, ';');
				sb_puts(out, kLogical[li].b); sb_putc(out, ':'); sb_put(out, v, vl); sb_putc(out, ';');
			} else {
				size_t l1 = (size_t)(sp - v);
				const char *v2 = sp + 1;
				size_t l2 = vl - l1 - 1;
				while (l2 > 0 && isspace((unsigned char)*v2)){ v2++; l2--; }
				sb_puts(out, kLogical[li].a); sb_putc(out, ':'); sb_put(out, v, l1); sb_putc(out, ';');
				sb_puts(out, kLogical[li].b); sb_putc(out, ':'); sb_put(out, v2, l2); sb_putc(out, ';');
			}
			free(ev.data); return;
		}
	}

	if (needs_webkit_prefix(prop, plen)){
		sb_puts(out, "-webkit-");
		sb_put(out, prop, plen);
		sb_putc(out, ':');
		sb_put(out, v, vl);
		sb_putc(out, ';');
	}
	sb_put(out, prop, plen);
	sb_putc(out, ':');
	sb_put(out, v, vl);
	sb_putc(out, ';');
	free(ev.data);
}

static void emit_selector_with_suffix(const char *sel, size_t len, const char *suffix, tg_sb_t *out) {
	int pd = 0, bd = 0, first = 1;
	size_t st = 0;
	for (size_t i = 0; i <= len; i++){
		if (i < len){
			if (sel[i] == '(') pd++;
			else if (sel[i] == ')' && pd > 0) pd--;
			else if (sel[i] == '[') bd++;
			else if (sel[i] == ']' && bd > 0) bd--;
		}
		if (i == len || (pd == 0 && bd == 0 && sel[i] == ',')){
			size_t a = st, b = i;
			while (a < b && isspace((unsigned char)sel[a])) a++;
			while (b > a && isspace((unsigned char)sel[b - 1])) b--;
			if (b > a){
				if (!first) sb_putc(out, ',');
				first = 0;
				sb_put(out, sel + a, b - a);
				sb_puts(out, suffix);
			}
			st = i + 1;
		}
	}
}

void tg_css_emit_rule_block(const tg_css_node_t *rule,
                            const char *resolved_sel, size_t sel_len,
                            const tg_css_vars_t *vt,
                            int is_font_face,
                            tg_sb_t *out) {
	// Check if rule has any direct non-custom declarations
	int has_decl = 0;
	for (const tg_css_node_t *c = rule->first_child; c; c = c->next){
		if (c->kind == TG_CSS_DECL){
			has_decl = 1;
			break;
		}
	}
	if (!has_decl)
		return;

	tg_sb_t body;
	sb_init(&body, 128);
	tg_rule_meta_t meta;
	memset(&meta, 0, sizeof(meta));

	for (const tg_css_node_t *c = rule->first_child; c; c = c->next){
		if (c->kind == TG_CSS_DECL)
			emit_declaration(c->head, c->head_len, c->val, c->val_len, vt, is_font_face, &meta, &body);
	}
	if (!body.oom && body.len > 0){
		sb_put(out, resolved_sel, sel_len);
		sb_putc(out, '{');
		sb_put(out, body.data, body.len);
		sb_putc(out, '}');

		// Emit flex gap fallback companion rule (iOS 6-12 lack flex gap)
		if (!is_font_face && (meta.is_flex || meta.is_grid)){
			if (meta.is_column && meta.gap_row[0] != '\0'){
				emit_selector_with_suffix(resolved_sel, sel_len, ">*+*", out);
				sb_puts(out, "{margin-top:");
				sb_puts(out, meta.gap_row);
				sb_puts(out, ";}");
			} else if (!meta.is_column && meta.gap_col[0] != '\0'){
				emit_selector_with_suffix(resolved_sel, sel_len, ">*+*", out);
				sb_puts(out, "{margin-left:");
				sb_puts(out, meta.gap_col);
				sb_puts(out, ";}");
			}
			// Grid column fallback only needed on iOS < 10.3 (iOS 10.3+ has native CSS Grid)
			if (meta.is_grid && meta.grid_cols >= 2 && tg_web_compat_ios_version() < 1003){
				char pct[32];
				snprintf(pct, sizeof(pct), "%.2f%%", 100.0 / (double)meta.grid_cols);
				emit_selector_with_suffix(resolved_sel, sel_len, ">*", out);
				sb_puts(out, "{width:");
				sb_puts(out, pct);
				sb_puts(out, ";-webkit-box-sizing:border-box;box-sizing:border-box;}");
			}
		}
	}
	free(body.data);
}

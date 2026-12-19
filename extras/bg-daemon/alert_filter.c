//
// alert_filter.c - Minimal, allocation-free TDLib update classifier for tg-bgd.
//
// shortcut: substring scan instead of a real JSON parser - TDLib always emits
// "@type" as the first key and never nests updateNewMessage/updateCall, so a
// linear scan is enough; upgrade if updates ever arrive wrapped or pretty-printed
// with reordered keys.
//
#include "alert_filter.h"

#include <stdlib.h>
#include <string.h>

static const char *skip_ws(const char *p) {
	while (*p == ' ' || *p == '\t' || *p == '\n' || *p == '\r')
		p++;
	return p;
}

/* Finds `"key"` followed by optional whitespace and ':', then skips whitespace.
 * Returns the value start, or NULL when the key is absent. */
static const char *find_value(const char *json, const char *key) {
	size_t key_len = strlen(key);
	const char *p = json;
	while ((p = strstr(p, key)) != NULL) {
		const char *after = p + key_len;
		if (p == json || p[-1] != '"' || after[0] != '"') {
			p = after; /* not a quoted key or key was a substring of a longer key */
			continue;
		}
		const char *colon = skip_ws(after + 1);
		if (*colon == ':')
			return skip_ws(colon + 1);
		p = after + 1; /* not a key: value, keep scanning */
	}
	return NULL;
}

/* True when `"key":false` appears in the update (TDLib emits booleans lowercase). */
static int has_false(const char *json, const char *key) {
	const char *v = find_value(json, key);
	return v != NULL && strncmp(v, "false", 5) == 0;
}

/* Reads `"key":<integer>`; leaves *out_id untouched when absent or malformed. */
static void read_int(const char *json, const char *key, int64_t *out_id) {
	const char *v = find_value(json, key);
	if (!v)
		return;
	char *end = NULL;
	long long n = strtoll(v, &end, 10);
	if (end != v)
		*out_id = (int64_t)n;
}

TGAlertKind tg_alert_classify_json(const char *json, int64_t *out_id) {
	if (!json || !*json)
		return TGAlertNone;

	const char *type = find_value(json, "@type");
	if (!type || type[0] != '"')
		return TGAlertNone;
	type++;

	if (strncmp(type, "updateNewMessage\"", 17) == 0) {
		if (!has_false(json, "is_outgoing"))
			return TGAlertNone;
		if (out_id) {
			*out_id = 0;
			read_int(json, "chat_id", out_id);
		}
		return TGAlertMessage;
	}

	if (strncmp(type, "updateCall\"", 11) == 0) {
		const char *state = find_value(json, "state");
		if (!has_false(json, "is_outgoing") || !state)
			return TGAlertNone;
		const char *state_type = find_value(state, "@type");
		if (!state_type || strncmp(state_type, "\"callStatePending\"", 18) != 0)
			return TGAlertNone;
		if (out_id) {
			*out_id = 0;
			read_int(json, "id", out_id);
		}
		return TGAlertIncomingCall;
	}

	return TGAlertNone;
}

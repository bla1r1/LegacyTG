//
// td_backend.c - Dynamic loader for libtdjson.dylib used by tg-bgd.
//
// Pure C99. Everything is resolved through dlopen/dlsym so the daemon links
// without libtdjson and still runs (in "not attached" mode) on hosts that do
// not ship the library.
//
#include "td_backend.h"

#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define TG_TD_DEFAULT_DYLIB "libtdjson.dylib"
#define TG_TD_POLL_TIMEOUT  0.0 /* non-blocking drain */

typedef void * (*td_create_fn)(void);
typedef void (*td_send_fn)(const void *request);
typedef void * (*td_receive_fn)(double timeout);
typedef void * (*td_execute_fn)(const void *request);
typedef void (*td_destroy_fn)(void *client);

static void *g_handle;
static td_create_fn  g_create;
static td_send_fn    g_send;
static td_receive_fn g_receive;
static td_execute_fn g_execute;
static td_destroy_fn g_destroy;
static void *g_client;
static char g_status[256] = "TDLib backend not attached";

static void *sym(const char *name) {
	void *p = dlsym(g_handle, name);
	if (!p)
		fprintf(stderr, "[tg-bgd] libtdjson missing symbol %s\n", name);
	return p;
}

int tg_td_backend_load(const char *path) {
	if (g_client)
		return 1;

	const char *target = (path && path[0]) ? path : TG_TD_DEFAULT_DYLIB;
	g_handle = dlopen(target, RTLD_LAZY);
	if (!g_handle) {
		snprintf(g_status, sizeof(g_status), "dlopen failed for %s", target);
		fprintf(stderr, "[tg-bgd] %s: %s\n", target, dlerror());
		return 0;
	}

	g_create  = (td_create_fn)sym("td_json_client_create");
	g_send    = (td_send_fn)sym("td_json_client_send");
	g_receive = (td_receive_fn)sym("td_json_client_receive");
	g_execute = (td_execute_fn)sym("td_json_client_execute");
	g_destroy = (td_destroy_fn)sym("td_json_client_destroy");

	if (!g_create || !g_send || !g_receive || !g_execute || !g_destroy) {
		snprintf(g_status, sizeof(g_status), "incomplete libtdjson at %s", target);
		dlclose(g_handle);
		g_handle = NULL;
		return 0;
	}

	g_client = g_create();
	if (!g_client) {
		snprintf(g_status, sizeof(g_status), "td_json_client_create failed");
		dlclose(g_handle);
		g_handle = NULL;
		return 0;
	}

	snprintf(g_status, sizeof(g_status), "TDLib attached from %s", target);
	fprintf(stderr, "[tg-bgd] %s\n", g_status);
	return 1;
}

int tg_td_backend_attached(void) {
	return g_client ? 1 : 0;
}

const char *tg_td_backend_status(void) {
	return g_status;
}

int tg_td_backend_send(const char *json) {
	if (!json)
		return -1;
	if (!g_client) {
		fprintf(stderr, "[tg-bgd] SendJson ignored: %s\n", g_status);
		return 0;
	}
	g_send(json);
	return 0;
}

int tg_td_backend_execute(const char *json, char **out_json) {
	if (!json || !out_json)
		return -1;

	*out_json = NULL;
	if (!g_client) {
		*out_json = (char *)malloc(sizeof(TG_TD_NOT_ATTACHED_JSON));
		if (!*out_json)
			return -1;
		memcpy(*out_json, TG_TD_NOT_ATTACHED_JSON, sizeof(TG_TD_NOT_ATTACHED_JSON));
		return 0;
	}

	void *result = g_execute(json);
	if (!result) {
		*out_json = (char *)malloc(sizeof(TG_TD_NOT_ATTACHED_JSON));
		if (!*out_json)
			return -1;
		memcpy(*out_json, TG_TD_NOT_ATTACHED_JSON, sizeof(TG_TD_NOT_ATTACHED_JSON));
		return 0;
	}

	/* td_json_client_execute returns a malloc'd C string. */
	*out_json = (char *)result;
	return 0;
}

int tg_td_backend_poll(tg_td_event_cb on_event, void *user) {
	if (!on_event || !g_client)
		return 0;

	int count = 0;
	for (;;) {
		void *result = g_receive(TG_TD_POLL_TIMEOUT);
		if (!result)
			break;
		on_event((const char *)result, user);
		free(result);
		count++;
	}
	return count;
}

void tg_td_backend_unload(void) {
	if (g_client && g_destroy)
		g_destroy(g_client);
	g_client = NULL;
	if (g_handle)
		dlclose(g_handle);
	g_handle = NULL;
	g_create = NULL;
	g_send = NULL;
	g_receive = NULL;
	g_execute = NULL;
	g_destroy = NULL;
	snprintf(g_status, sizeof(g_status), "TDLib backend detached");
}

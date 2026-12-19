//
// TGAlertFilterTests.c - Host unit tests for the tg-bgd alert classifier.
//
#include "alert_filter.h"

#include <assert.h>
#include <stdio.h>

static void test_incoming_message(void) {
	int64_t id = -1;
	assert(tg_alert_classify_json(
		"{\"@type\":\"updateNewMessage\",\"message\":{\"id\":7},\"is_outgoing\":false,\"chat_id\":-12345}",
		&id) == TGAlertMessage);
	assert(id == -12345);

	/* Whitespace around ':' and missing chat_id -> 0. */
	id = -1;
	assert(tg_alert_classify_json(
		"{ \"@type\" : \"updateNewMessage\" , \"is_outgoing\" : false }", &id) == TGAlertMessage);
	assert(id == 0);
	printf("[PASS] incoming message -> TGAlertMessage + chat_id\n");
}

static void test_outgoing_message(void) {
	int64_t id = 42;
	assert(tg_alert_classify_json(
		"{\"@type\":\"updateNewMessage\",\"is_outgoing\":true,\"chat_id\":999}", &id) == TGAlertNone);
	printf("[PASS] outgoing message -> TGAlertNone\n");
}

static void test_incoming_call(void) {
	int64_t id = -1;
	assert(tg_alert_classify_json(
		"{\"@type\":\"updateCall\",\"id\":55,\"is_outgoing\":false,\"state\":{\"@type\":\"callStatePending\"}}",
		&id) == TGAlertIncomingCall);
	assert(id == 55);

	id = -1;
	assert(tg_alert_classify_json(
		"{\"@type\":\"updateCall\",\"is_outgoing\":false,\"state\":{\"@type\":\"callStatePending\"}}",
		&id) == TGAlertIncomingCall);
	assert(id == 0);
	printf("[PASS] incoming ringing call -> TGAlertIncomingCall + id\n");
}

static void test_non_alerting_calls(void) {
	int64_t id = 1;
	/* Outgoing call. */
	assert(tg_alert_classify_json(
		"{\"@type\":\"updateCall\",\"id\":1,\"is_outgoing\":true,\"state\":{\"@type\":\"callStatePending\"}}",
		&id) == TGAlertNone);
	/* Ended call. */
	assert(tg_alert_classify_json(
		"{\"@type\":\"updateCall\",\"id\":1,\"is_outgoing\":false,\"state\":{\"@type\":\"callStateEnded\"}}",
		&id) == TGAlertNone);
	printf("[PASS] outgoing / ended call -> TGAlertNone\n");
}

static void test_garbage(void) {
	int64_t id = 7;
	assert(tg_alert_classify_json(NULL, &id) == TGAlertNone);
	assert(tg_alert_classify_json("", &id) == TGAlertNone);
	assert(tg_alert_classify_json("{\"@type\":\"updateChatTitle\",\"chat_id\":3}", &id) == TGAlertNone);
	assert(tg_alert_classify_json("not json at all", &id) == TGAlertNone);
	assert(tg_alert_classify_json("{\"@type\":\"updateNewMessage\",\"is_outgoing\":false}", NULL) == TGAlertMessage);
	printf("[PASS] NULL / empty / unrelated JSON -> TGAlertNone\n");
}

int main(void) {
	test_incoming_message();
	test_outgoing_message();
	test_incoming_call();
	test_non_alerting_calls();
	test_garbage();
	return 0;
}

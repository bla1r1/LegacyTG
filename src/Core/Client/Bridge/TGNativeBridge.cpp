//
// TGNativeBridge.cpp - Pure C-ABI bridge over td::ClientManager.
//
// Compiled into libtdjson.dylib on armv7 and linked statically on arm64.
// Uses a linear chunked arena for zero-malloc-per-field packing of
// td_api::Object types with zero JSON overhead.
//
#include "TGNativeBridge.h"

#include "td/telegram/Client.h"
#include "td/telegram/td_api.h"
#include "td/telegram/td_api.hpp"

#include <cstdlib>
#include <cstring>
#include <memory>
#include <mutex>
#include <string>
#include <utility>
#include <vector>

#define TG_BRIDGE_EXPORT __attribute__((visibility("default")))

namespace {

struct TGNativeArena {
	static constexpr size_t kInlineCap = 4096;
	uint64_t inlineBuf[kInlineCap / sizeof(uint64_t)];
	size_t inlineUsed = 0;

	struct Chunk {
		std::vector<uint8_t> buf;
		size_t used = 0;
	};
	std::vector<Chunk> chunks;

	void *alloc_raw(size_t size, size_t align) {
		if (size == 0) {
			return nullptr;
		}
		size_t inlineOff = align_up(inlineUsed, align);
		if (inlineOff + size <= kInlineCap) {
			void *ptr = reinterpret_cast<uint8_t *>(inlineBuf) + inlineOff;
			std::memset(ptr, 0, size);
			inlineUsed = inlineOff + size;
			return ptr;
		}
		if (chunks.empty() || align_up(chunks.back().used, align) + size > chunks.back().buf.size()) {
			size_t cap = size > 4096 ? size + align : 4096;
			chunks.push_back(Chunk{std::vector<uint8_t>(cap), 0});
		}
		Chunk &c = chunks.back();
		size_t off = align_up(c.used, align);
		void *ptr = c.buf.data() + off;
		std::memset(ptr, 0, size);
		c.used = off + size;
		return ptr;
	}

	template <typename T>
	T *alloc_struct() {
		return static_cast<T *>(alloc_raw(sizeof(T), alignof(T)));
	}

	template <typename T>
	T *alloc_array(size_t count) {
		return static_cast<T *>(alloc_raw(sizeof(T) * count, alignof(T)));
	}

	const char *copy_str(const std::string &s) {
		char *p = static_cast<char *>(alloc_raw(s.size() + 1, 1));
		if (!s.empty()) {
			std::memcpy(p, s.data(), s.size());
		}
		p[s.size()] = '\0';
		return p;
	}

	TGNativeBytes copy_bytes(const std::string &s) {
		TGNativeBytes b{nullptr, s.size()};
		if (!s.empty()) {
			uint8_t *p = static_cast<uint8_t *>(alloc_raw(s.size(), 1));
			std::memcpy(p, s.data(), s.size());
			b.data = p;
		}
		return b;
	}

 private:
	static size_t align_up(size_t v, size_t align) {
		return (v + align - 1) & ~(align - 1);
	}
};

#include "TGNativePack.inc"

td::ClientManager *manager() {
	return td::ClientManager::get_manager_singleton();
}

}  // namespace

extern "C" {

TG_BRIDGE_EXPORT int32_t tg_td_create_client_id(void) {
	return static_cast<int32_t>(manager()->create_client_id());
}

TG_BRIDGE_EXPORT int tg_td_send(int32_t client_id, uint64_t request_id, int32_t fn_id, const void *args) {
	if (request_id == 0) {
		return 0;
	}
	auto func = unpack_native_function(fn_id, args);
	if (!func) {
		return 0;
	}
	manager()->send(static_cast<td::ClientManager::ClientId>(client_id),
	                static_cast<td::ClientManager::RequestId>(request_id),
	                std::move(func));
	return 1;
}

TG_BRIDGE_EXPORT int tg_td_receive(double timeout, TGNativeEvent *out_event) {
	if (!out_event) {
		return 0;
	}
	std::memset(out_event, 0, sizeof(*out_event));
	auto response = manager()->receive(timeout);
	if (!response.object) {
		return 0;
	}
	out_event->client_id = static_cast<int32_t>(response.client_id);
	out_event->request_id = static_cast<uint64_t>(response.request_id);
	pack_native_object(*response.object, out_event);
	return 1;
}

TG_BRIDGE_EXPORT int tg_td_execute(int32_t fn_id, const void *args, TGNativeEvent *out_event) {
	if (!out_event) {
		return 0;
	}
	std::memset(out_event, 0, sizeof(*out_event));
	auto func = unpack_native_function(fn_id, args);
	if (!func) {
		return 0;
	}
	auto res = td::ClientManager::execute(std::move(func));
	if (!res) {
		return 0;
	}
	pack_native_object(*res, out_event);
	return 1;
}

TG_BRIDGE_EXPORT void tg_td_event_free(TGNativeEvent *event) {
	if (!event) {
		return;
	}
	delete static_cast<TGNativeArena *>(event->_arena);
	event->_arena = nullptr;
	event->data = nullptr;
}

// build.py finds this string in the dylib and refuses to package an app
// whose bridge differs, before it ever reaches a phone.
#define TG_LAYOUT_STR2(x) #x
#define TG_LAYOUT_STR(x) TG_LAYOUT_STR2(x)
__attribute__((used)) static const char kTGLayoutTag[] =
    "tg-bridge-layout:" TG_LAYOUT_STR(TG_NATIVE_LAYOUT_HASH);

TG_BRIDGE_EXPORT uint32_t tg_td_layout_hash(void) {
	return TG_NATIVE_LAYOUT_HASH;
}

TG_BRIDGE_EXPORT void tg_td_set_log_verbosity(int level) {
	td::ClientManager::execute(
	    td::td_api::make_object<td::td_api::setLogVerbosityLevel>(level));
}

}  // extern "C"

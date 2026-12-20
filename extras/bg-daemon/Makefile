# Standalone build for the optional LegacyTG background daemon (tg-bgd).
# Host build: make
# iOS builds: make ios IOS_SDK=/path/to/iPhoneOS15.6.sdk
#             make ios-armv7 IOS_SDK=/path/to/iPhoneOS15.6.sdk
#             make ios-arm64 IOS_SDK=/path/to/iPhoneOS15.6.sdk
# Clean:      make clean

CC       ?= cc
CFLAGS   ?= -O2 -Wall -Wextra -std=c99
IPC_DIR  := ../../src/Core/Platform
TARGET   := tg-bgd
SRCS     := main.c td_backend.c alert_filter.c $(IPC_DIR)/TGIpcProtocol.c
HDRS     := td_backend.h alert_filter.h $(IPC_DIR)/TGIpcProtocol.h

IOS_CC      ?= $(shell xcrun -f clang 2>/dev/null || command -v clang)
IOS_MIN     ?= 6.0
IOS_SDK     ?= $(firstword $(wildcard ../../build/deps/sdks/iPhoneOS15.6.sdk ../../../iTgLegacy/build/deps/sdks/iPhoneOS15.6.sdk))
IOS_LDID    ?= $(shell command -v ldid 2>/dev/null)
IOS_LIPO    ?= $(shell command -v lipo 2>/dev/null)

# macOS resolves dlopen/dlsym from libSystem; Linux needs -ldl.
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Linux)
LDFLAGS += -ldl
endif

.PHONY: all check ios ios-armv7 ios-arm64 clean

all: $(TARGET)

$(TARGET): $(SRCS) $(HDRS)
	$(CC) $(CFLAGS) -I$(IPC_DIR) -o $@ $(SRCS) $(LDFLAGS)

# Host tests, run by ./build.sh test. Everything lands in OUT, not in the sources.
OUT   ?= ../../build/obj/bg-daemon
TESTS := ../../tests
check:
	@mkdir -p $(OUT)
	$(CC) $(CFLAGS) -I$(IPC_DIR) -o $(OUT)/tg-bgd $(SRCS) $(LDFLAGS)
	$(CC) -std=c99 -I$(IPC_DIR) -o $(OUT)/protocol $(TESTS)/TGIpcProtocolTests.c $(IPC_DIR)/TGIpcProtocol.c
	$(CC) -std=c99 -I. -o $(OUT)/alert $(TESTS)/TGAlertFilterTests.c alert_filter.c
	$(CC) -fobjc-arc -framework Foundation -I$(IPC_DIR) -o $(OUT)/client $(TESTS)/TGIpcClientTests.m \
		$(IPC_DIR)/TGIpcClient.m $(IPC_DIR)/TGIpcProtocol.c
	$(OUT)/protocol $(OUT)/tg-bgd
	$(OUT)/alert
	$(OUT)/client $(OUT)/tg-bgd

ios-armv7: $(SRCS) $(HDRS)
	@test -d "$(IOS_SDK)" || { echo "error: set IOS_SDK=/path/to/iPhoneOS*.sdk" >&2; exit 1; }
	$(IOS_CC) $(CFLAGS) -arch armv7 -mno-thumb -isysroot "$(IOS_SDK)" -miphoneos-version-min=$(IOS_MIN) \
		-I$(IPC_DIR) -o $(TARGET)-armv7 $(SRCS)

ios-arm64: $(SRCS) $(HDRS)
	@test -d "$(IOS_SDK)" || { echo "error: set IOS_SDK=/path/to/iPhoneOS*.sdk" >&2; exit 1; }
	$(IOS_CC) $(CFLAGS) -arch arm64 -isysroot "$(IOS_SDK)" -miphoneos-version-min=$(IOS_MIN) \
		-I$(IPC_DIR) -o $(TARGET)-arm64 $(SRCS)

ios: ios-armv7 ios-arm64
	@test -n "$(IOS_LIPO)" || { echo "error: lipo not found" >&2; exit 1; }
	$(IOS_LIPO) -create -output $(TARGET) $(TARGET)-armv7 $(TARGET)-arm64
	@if [ -n "$(IOS_LDID)" ]; then $(IOS_LDID) -S $(TARGET); fi

clean:
	rm -f $(TARGET) $(TARGET)-armv7 $(TARGET)-arm64
	rm -rf build-deb org.legacy.itg.bgd.deb

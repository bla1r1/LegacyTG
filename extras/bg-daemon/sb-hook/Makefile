# Build the optional SpringBoard helper dylib (TGBgdSpringBoardHook.dylib).
# Targets iOS 6.0+ (armv7 + arm64 universal dylib), signed ad-hoc with ldid -S.

IOS_CC   ?= $(shell xcrun -f clang 2>/dev/null || command -v clang)
IOS_MIN  ?= 6.0
IOS_SDK  ?= $(firstword $(wildcard ../../../build/deps/sdks/iPhoneOS15.6.sdk ../../../../iTgLegacy/build/deps/sdks/iPhoneOS15.6.sdk))
IOS_LDID ?= $(shell command -v ldid 2>/dev/null)
IOS_LIPO ?= $(shell command -v lipo 2>/dev/null)

TARGET := TGBgdSpringBoardHook.dylib
SRC    := TGBgdSpringBoardHook.m
FLAGS  := -dynamiclib -O2 -Wall -Wextra -framework Foundation -framework CoreFoundation \
          -miphoneos-version-min=$(IOS_MIN) -install_name /Library/MobileSubstrate/DynamicLibraries/$(TARGET)

.PHONY: all armv7 arm64 clean

all: armv7 arm64
	@test -n "$(IOS_LIPO)" || { echo "error: lipo not found" >&2; exit 1; }
	$(IOS_LIPO) -create -output $(TARGET) $(TARGET)-armv7 $(TARGET)-arm64
	@if [ -n "$(IOS_LDID)" ]; then $(IOS_LDID) -S $(TARGET); fi

armv7: $(SRC)
	@test -d "$(IOS_SDK)" || { echo "error: set IOS_SDK=/path/to/iPhoneOS*.sdk" >&2; exit 1; }
	$(IOS_CC) $(FLAGS) -arch armv7 -mno-thumb -isysroot "$(IOS_SDK)" -o $(TARGET)-armv7 $(SRC)

arm64: $(SRC)
	@test -d "$(IOS_SDK)" || { echo "error: set IOS_SDK=/path/to/iPhoneOS*.sdk" >&2; exit 1; }
	$(IOS_CC) $(FLAGS) -arch arm64 -isysroot "$(IOS_SDK)" -o $(TARGET)-arm64 $(SRC)

clean:
	rm -f $(TARGET) $(TARGET)-armv7 $(TARGET)-arm64

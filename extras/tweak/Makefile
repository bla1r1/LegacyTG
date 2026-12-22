# LegacyTG Calls: the SpringBoard tweak, armv7 + arm64, iOS 6.0-12.
#   make            LegacyTGCalls.dylib and its .deb in build/out
#   make dylib      the dylib only
ROOT   := ../..
OUT    := $(ROOT)/build/obj/tweak
SDK    ?= $(ROOT)/build/deps/sdks/iPhoneOS15.6.sdk
CC_IOS := $(shell xcrun -f clang)
NAME   := LegacyTGCalls.dylib
SRC    := TGCallTweak.m
HDR    := $(ROOT)/src/Core/Platform/TGTweakProtocol.h
ARM64  := -arch arm64 -miphoneos-version-min=7.0
# ARM mode: this Xcode's linker drops Thumb bits (tools/machofix.c).
ARMV7  := -arch armv7 -mno-thumb -miphoneos-version-min=6.0
CFLAGS := -O2 -fobjc-arc -Wall -Werror -Wno-deprecated-declarations -isysroot $(SDK) -I$(ROOT)/src/Core/Platform
# Linked without -fobjc-arc: with it clang wants libarclite, which Xcode dropped
# and iOS 6 does not need.
LFLAGS := -dynamiclib -isysroot $(SDK) -framework Foundation -framework UIKit -framework QuartzCore -framework AudioToolbox \
          -framework CoreFoundation -framework CoreGraphics \
          -install_name /Library/MobileSubstrate/DynamicLibraries/$(NAME)

.PHONY: all dylib
all: dylib
	./build_deb.sh $(OUT)/$(NAME)
dylib: $(OUT)/$(NAME)

$(OUT)/$(NAME): $(SRC) $(HDR) Makefile
	@mkdir -p $(OUT)
	$(CC_IOS) $(CFLAGS) $(ARMV7) -c -o $(OUT)/armv7.o $(SRC)
	$(CC_IOS) $(CFLAGS) $(ARM64) -c -o $(OUT)/arm64.o $(SRC)
	$(CC_IOS) $(LFLAGS) $(ARMV7) -o $(OUT)/armv7 $(OUT)/armv7.o
	$(CC_IOS) $(LFLAGS) $(ARM64) -o $(OUT)/arm64 $(OUT)/arm64.o
	lipo -create -output $@ $(OUT)/armv7 $(OUT)/arm64
	ldid -S $@

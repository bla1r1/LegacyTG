# Standalone build for the optional LegacyTG background daemon (tg-bgd).
# Host build: make
# Clean:      make clean
#
# libtdjson is loaded at runtime via dlopen, so no TDLib link flags are needed.

CC      ?= cc
CFLAGS  ?= -O2 -Wall -Wextra -std=c99
IPC_DIR := ../../src/Core/Platform
TARGET  := tg-bgd
SRCS    := main.c td_backend.c alert_filter.c $(IPC_DIR)/TGIpcProtocol.c
HDRS    := td_backend.h alert_filter.h $(IPC_DIR)/TGIpcProtocol.h

# macOS resolves dlopen/dlsym from libSystem; Linux needs -ldl.
UNAME_S := $(shell uname -s)
ifeq ($(UNAME_S),Linux)
LDLIBS  := -ldl
else
LDLIBS  :=
endif

.PHONY: all clean

all: $(TARGET)

$(TARGET): $(SRCS) $(HDRS)
	$(CC) $(CFLAGS) -I$(IPC_DIR) -o $@ $(SRCS) $(LDLIBS)

clean:
	rm -f $(TARGET)

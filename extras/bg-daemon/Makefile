# Standalone build for the optional LegacyTG background daemon (tg-bgd).
# Host build: make
# Clean:      make clean

CC      ?= cc
CFLAGS  ?= -O2 -Wall -Wextra -std=c99
IPC_DIR := ../../src/Core/Platform
TARGET  := tg-bgd
SRCS    := main.c $(IPC_DIR)/TGIpcProtocol.c

.PHONY: all clean

all: $(TARGET)

$(TARGET): $(SRCS) $(IPC_DIR)/TGIpcProtocol.h
	$(CC) $(CFLAGS) -I$(IPC_DIR) -o $@ $(SRCS)

clean:
	rm -f $(TARGET)

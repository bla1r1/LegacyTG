# Optional Background Daemon (`tg-bgd`)

Work in progress on branch `feat/bg-daemon`.

Goal: move TDLib ownership into a small UIKit-less LaunchDaemon so jailbroken
iOS 6–12 devices can receive messages and incoming calls in background without
keeping the UI process or the silent audio loop (`TGBackgroundKeeper`) alive.

## Layout
- `../../src/Core/Platform/TGIpcProtocol.{h,c}` — shared pure-C99 framing and
  UNIX domain socket protocol (`TGI1` magic, 16-byte little-endian header,
  16 MB max payload).
- `main.c` — standalone daemon process skeleton (handshake, state snapshot,
  ping/pong, client mode, JSON execute stub, graceful shutdown).
- `org.legacy.itg.bgd.plist` — `launchd` manifest (runs as `mobile`).

## Build (host smoke build)
```sh
make
./tg-bgd --socket /tmp/tg-bgd.sock
```

## Remaining phases
1. Attach `libtdjson` (`tg_td_*`) inside `tg-bgd` and forward `SendJson` /
   `EventJson` / `ExecuteJson`.
2. Add an IPC backend mode inside `TGTransport` (keeping in-process mode as
   the default fallback for non-jailbreak installs).
3. Add notification/call delivery from `tg-bgd` (BulletinBoard / SpringBoard
   helper on iOS 6–12) and optional call-screen launch hook.
4. Add iOS armv7/arm64 cross-compile + optional `.deb` packaging.

# Optional Background Daemon (`tg-bgd`)

Work in progress on branch `feat/bg-daemon`.

Goal: move TDLib ownership into a small UIKit-less LaunchDaemon so jailbroken
iOS 6–12 devices can receive messages and incoming calls in background without
keeping the UI process or the silent audio loop (`TGBackgroundKeeper`) alive.

## Layout
- `../../src/Core/Platform/TGIpcProtocol.{h,c}` — shared pure-C99 framing and
  UNIX domain socket protocol (`TGI1` magic, 16-byte little-endian header,
  16 MB max payload).
- `main.c` — standalone daemon process (handshake, state snapshot, ping/pong,
  client mode, `SendJson` / `ExecuteJson` / `EventJson`, graceful shutdown).
- `td_backend.{h,c}` — optional `libtdjson` attachment. Everything is resolved
  with `dlopen`/`dlsym`, so the daemon links without TDLib and still runs when
  the library is missing: `ExecuteJson` then answers with the structured stub
  `{"@type":"error","code":501,"message":"TDLib backend not attached yet"}` and
  `SendJson` is accepted and ignored (the connection stays up).
- `alert_filter.{h,c}` — allocation-free C99 classifier that tags incoming
  `updateNewMessage` and ringing `updateCall` JSON updates and emits
  `TGIpcMsgIncomingAlert` frames.
- `org.legacy.itg.bgd.plist`, `control`, `postinst`, `prerm`, `build_deb.sh` —
  `launchd` manifest (runs as `mobile`) and optional `.deb` staging/packaging.
- `sb-hook/{TGBgdSpringBoardHook.m,TGBgdSpringBoardHook.plist,Makefile}` —
  optional MobileSubstrate helper loaded into `SpringBoard`. Listens for
  `org.legacy.itg.bgd.incoming_call` / `org.legacy.itg.bgd.message` Darwin
  notifications posted by `tg-bgd` and wakes `org.legacy.itg` on incoming calls
  via `SBSLaunchApplicationWithIdentifier` (iOS 6–7) or `LSApplicationWorkspace`
  (iOS 8–12).

## Build (host smoke build)
```sh
make            # cc -O2 -Wall -Wextra -std=c99
./tg-bgd --socket /tmp/tg-bgd.sock
```

## Runtime flags
| Flag | Meaning |
| --- | --- |
| `--socket PATH` | UNIX socket to listen on (default: `tg_ipc_default_socket_path()`). |
| `--tdlib PATH` | Path to `libtdjson.dylib` to `dlopen`. Without it the daemon runs in "not attached" mode (501 stubs). |
| `--help` | Usage. |

The startup log line ends with the backend status, e.g.
`[tg-bgd] listening on /tmp/tg-bgd.sock (pid 4242) [TDLib attached from /usr/lib/libtdjson.dylib]`
or `... [dlopen failed for libtdjson.dylib]`.

## Build (iOS armv7 + arm64 universal binary + .deb)
```sh
make ios IOS_SDK=/path/to/iPhoneOS15.6.sdk
./build_deb.sh ./tg-bgd
```
`make ios` creates a fat Mach-O (`armv7` + `arm64`) with `lipo` and ad-hoc signs it with `ldid -S` when available. `./build_deb.sh` stages the package and runs `dpkg-deb -b` if installed.

## Remaining phases
1. ~~Attach `libtdjson` (`tg_td_*`) inside `tg-bgd` and forward `SendJson` / `EventJson` / `ExecuteJson`.~~ Done (dynamic, optional).
2. ~~Add an IPC backend mode inside `TGTransport` (in-process remains the default).~~ Done (`usingDaemon` / `startWithDaemonAtPath:`).
3. ~~Add iOS armv7/arm64 cross-compile + optional `.deb` staging/packaging.~~ Done (`make ios`, `build_deb.sh`).
4. ~~Add SpringBoard alert/call-launch helper hook for iOS 6–12.~~ Done (`sb-hook/`).
5. ~~Wire an optional Settings toggle for `TGUseBackgroundDaemon`.~~ Done (`Notifications > Background Daemon`, dev builds only until the daemon works on a device).
6. Test `tg-bgd --tdlib /path/to/libtdjson.dylib` + `TGBgdSpringBoardHook.dylib` on real hardware (`armv7`/`arm64`) with a live session.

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

## Remaining phases
1. ~~Attach `libtdjson` (`tg_td_*`) inside `tg-bgd` and forward `SendJson` /
   `EventJson` / `ExecuteJson`.~~ Done (dynamic, optional).
2. Add an IPC backend mode inside `TGTransport` (keeping in-process mode as
   the default fallback for non-jailbreak installs). The Foundation-only client
   lives in `../../src/Core/Platform/TGIpcClient.{h,m}`.
3. Add notification/call delivery from `tg-bgd` (BulletinBoard / SpringBoard
   helper on iOS 6–12) and optional call-screen launch hook.
4. Add iOS armv7/arm64 cross-compile + optional `.deb` packaging.

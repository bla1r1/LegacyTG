# LegacyTG roadmap

Status: `done` · `initial` (usable first version) · `partial` · `planned` · `deferred` · `wontfix`.

LegacyTG is a Telegram client for iOS 6.0–12.5.7 on armv7 and arm64: an
Objective-C UIKit UI over TDLib 1.8.70, loaded at runtime as
`libtdjson.dylib`. The hand-written libtg MTProto stack is gone; about 2500
lines written for this app sit on the TDLib API. Features gate by device tier
(Vintage, Legacy, Modern, Full), not by iOS version; Settings > This Device
explains every missing button. Vintage is the iPhone 3GS/4 and iPod touch 4
(256–512 MB, armv7, never past iOS 7); Legacy the 4S/5/5c and iPod touch 5
(armv7, up to iOS 10); Modern the 5s/6/6+ and iPod touch 6 (first 64-bit,
stopped at 12.5); Full the 6s and later (2 GB+).

The closed milestones below are the order the work landed. What each one built
is described by subject in the area guides: [login and accounts](STATUS.md#authentication--multi-account),
[chat list](STATUS.md#chat-list--folders), [chat](STATUS.md#chat--composer),
[message types](STATUS.md#message-types--cards), [media](STATUS.md#media-stickers--audio),
[profile](STATUS.md#profiles--contacts), [groups](STATUS.md#groups--forums),
[channels](STATUS.md#channels--comments), [contacts](STATUS.md#contacts--user-search),
[calls](STATUS.md#voice--video-calls-tgcalls), [stories](STATUS.md#stories),
[settings](STATUS.md#settings--appearance), [privacy and security](STATUS.md#privacy--security),
[notifications](STATUS.md#notifications--keep-alive) and
[bots and payments](STATUS.md#bots-stars--payments). Counts and the top gaps are in
[STATUS.md](STATUS.md). Statuses and counts here were updated on
8 December 2026 (941 `done`, 2 `partial`, 5 `missing`, 14 `dev-only`,
27 `n/a`; `scripts/tdlib_fields.txt` at 0 `todo`, 0 `open`).

## Closed milestones

One line each; the linked guide describes what it built.

| Milestone | Status | Summary |
|---|---|---|
| M1 Build and TDLib bridge | done | armv7 Makefile, TDLib submodule, `libtdjson.dylib` split (static linking exceeds the 16 MB branch limit), `tools/machofix.c`, opus, iOS 7 target. [status overview](STATUS.md) |
| M2 Login and accounts | done | Phone, code, 2FA, email and QR steps; sign-up, terms, password recovery; three account slots, each with its own TDLib directory. 1.3 s from launch to authorized on a 4S. [login-accounts](STATUS.md#authentication--multi-account) |
| M3 Chat list | done | Snapshot first paint, 12 `loadChats` retries, live re-sort, rows, archive, folder strip, drag order, bulk actions. [chat-list](STATUS.md#chat-list--folders) |
| M4 Chat core | done | Paged history, bubbles, reply/forward/edit/delete, drafts, typing, pins, reactions, multi-select, scheduled sends, secret chats. [chat](STATUS.md#chat--composer) |
| M5 Media and files | done | Photo viewer, video and GIF playback, document preview, save to camera roll, downloads with cancel, file information. [media](STATUS.md#media-stickers--audio) |
| M6 Stickers and GIFs | done | WebP stills, TGS Lottie, WebM VP9 alpha, pack install by link/search, favourites, editor, custom emoji packs. [media](STATUS.md#media-stickers--audio) |
| M7 Groups, forums and channels | done | Member actions, permissions, invite links, forum topics, channel comments, direct messages, send-as, channel settings. [groups](STATUS.md#groups--forums), [channels](STATUS.md#channels--comments) |
| M8 Voice and video notes | done | Opus record/play, waveform, speed, transcription line, round video recorder and player; 4 s records to 22 KB on a 4S. [media](STATUS.md#media-stickers--audio) |
| M9 Themes, icons and design tokens | done | UIKit draws the chrome on every iOS version (`996512d`, `8e0d1b4`); the app draws only the chat, sheets, snackbars, viewer, player and call screen. Procedural SVG icon set (`6861366`) with outline/filled pairs; `TGStyle`, `TGTheme+Colours`, six-step spacing, light theme. [settings](STATUS.md#settings--appearance) |
| M10 Search | done | In-chat text search, global search over chats/messages/media, local-first and server results, no-match states. [chat](STATUS.md#chat--composer), [chat-list](STATUS.md#chat-list--folders) |
| M11 Stories | done | 48 story functions on screens: strip, viewer, reactions, posting, period/privacy, albums, archive, statistics, public search. [stories](STATUS.md#stories) |
| M12 Profiles and contacts | done | User, group and channel profiles; own profile with three tiles, online line and Add a bio; editing, action tiles, media panes, music strip; contacts list, add, block, share. [profile](STATUS.md#profiles--contacts), [contacts](STATUS.md#contacts--user-search) |
| M13 1:1 calls | done | tgcalls 9.0.0 signalling and media, VoiceProcessingIO audio, call screen, emoji key, rating, recent calls. Modern clients still refuse this version; two peers that accept 2.4.4 still work. [calls](STATUS.md#voice--video-calls-tgcalls) |
| M14 Settings and privacy | done | Telegram-shaped Settings, passcode, two-step, sessions, blocked users, visibility rules, storage, data and network pages. [settings](STATUS.md#settings--appearance), [privacy-security](STATUS.md#privacy--security) |
| M15 Notifications and push | done | Three scopes and previews, exceptions, sounds, reaction and story settings, `registerDevice`, push routing to chat and message. Delivery needs the APNs certificate held for the official bundle ID. [notifications](STATUS.md#notifications--keep-alive) |
| M16 Message types, cards and veils | done | Service sentences for about 75 types, previews for every content type, structured fields, one card for commerce and shared peers, one veil for spoilers/view-once/paid media, polls rebuilt, protected chats block copy/forward/save. Checked on the 4S with dev showcase rows, not yet with real messages. [message-types](STATUS.md#message-types--cards) |
| M17 Custom emoji | done | Composer keeps ids and sends or edits real custom emoji; picker tab; reactions, header and sender names; animation through the sticker pipeline, up to 3 per bubble; fallback emoji on iOS 6. Without Premium only Saved Messages accepts them. [chat](STATUS.md#chat--composer), [message-types](STATUS.md#message-types--cards) |
| M18 Device tiers, delivery and iOS 6 | done | Tier gates and This Device, `scripts/devrun.sh`, `TG_DEV` fenced out of release, Mac Catalyst probe, iOS 6 selector/base64/image-decode fixes. [settings](STATUS.md#settings--appearance) |
| M19 Performance and C/C++ migration | done | yyjson zero-copy parsing, streaming Opus, vector Lottie math, TDLib update coalescing, controller decomposition, 1271 client and 185 call host tests. The migration plan is in git history at `c7149c0^:docs/C_CPP_MIGRATION_PLAN.md`. |
| M20 Payments, Stars and gifts | done | In-app Stars checkout (`TGStarsCheckout`), paid media/messages/reactions, `refundStarPayment`, subscriptions, Send a Gift, gift collections, Stars resale & auction bidding, giveaways, and Premium screen (with primary-device payment notice). Card/external web checkout, TON wallet, Passport, and StoreKit are intentionally `n/a` on iOS 6 for security. [bots-payments](STATUS.md#bots-stars--payments) |
| M22 Video calls | done | H.264 and VP8 engine, hardware VideoToolbox on iOS 6/7/A4, SCTP data channel, P2P ICE, bad-network playout with FEC, and live calls to official clients. [calls](STATUS.md#voice--video-calls-tgcalls) |
| M23 Sending files, music and send options | done | Document/audio picker, AudioFileStream music streaming, silent and repeated sends, GIF caption and view-once timer. [media](STATUS.md#media-stickers--audio) |
| M24 Chat-list previews and badges | done | Thumbnails, type glyphs, reaction/poll badges, compact counts, folder tags, typing indicator, Saved Messages row, pinned tint. [chat-list](STATUS.md#chat-list--folders) |
| M25 Story rings | done | Story rings around avatars in chat list and profile, own-story composer button in navigation bar. [stories](STATUS.md#stories) |
| M26 Chat search filters | done | Sender, media and date chips in in-chat search; global scopes (`Channels`, `Apps`, `Posts`, `Downloads`), search tokens, and message jump. [chat](STATUS.md#chat--composer), [chat-list](STATUS.md#chat-list--folders) |
| M27 Failed-send mark | done | Failed exclamation mark in bubble and chat row, tap to retry without hold menu. [chat](STATUS.md#chat--composer) |
| M28 Profile cover, QR and Premium badge | done | Profile header cover gradient from profile accent color, QR code viewer for profile, Premium star badge beside names, verification note and unofficial warning. [profile](STATUS.md#profiles--contacts) |
| M29 Profile media tabs | done | GIF and polls media panes, search within tab, actionable Files/Voice/Links rows (preview interaction, streaming voice, open URLs). [profile](STATUS.md#profiles--contacts) |
| M30 Settings search | done | Local index and instant keyword search field over every Settings section with deep linking and highlighting. [settings](STATUS.md#settings--appearance) |
| M31 Notification pages | done | Category sub-pages, in-app banner, permission warning, badge settings, custom sound assignment, lock-screen name display, and preserved mute flags. [notifications](STATUS.md#notifications--keep-alive) |
| M32 Contacts invite and import | done | Invite Friends row, address-book permission & import, formatted phone/country/QR add, New Call & active group calls, and contact row badges (Verified, Premium, SCAM/FAKE). [contacts](STATUS.md#contacts--user-search) |
| M33 Localisation | done | Native language names (`native_name`), official language pack coverage, plurals, `TGLocalizedGender` gender forms, `docs/i18n/allowed-english.md`, and Language translation controls. [settings](STATUS.md#settings--appearance) |
| M34 Developer talk on the user's path | done | `TGErrorText` error table, `TG_DEV` gating for consoles/diagnostics, and rewritten user-facing strings without TDLib or media-engine jargon. [settings](STATUS.md#settings--appearance) |
| M35 Message actions still missing | done | Poll creation, copy in multi-select, forward options, pinned list sheet, search jump, reply quotes, secret-chat key verification, and share to forum topic (`topic_id`). [chat](STATUS.md#chat--composer) |
| M36 Group administration and channel tools | done | Per-admin rights editor, Administrators, Removed Users, Linked Channel, scam/fake warnings, invite-link details/QR, join-request date/bio, Statistics graphs, and Boosts status. [groups](STATUS.md#groups--forums), [channels](STATUS.md#channels--comments) |
| M37 Settings and appearance detail | done | Privacy rules (Bio, Gifts, Voice, Phone), blocked count, Touch ID / Face ID, wrong-passcode wipe, per-chat storage clear, bubble corners editor, tap-to-next-media, sticker settings, Business/Premium gating, Settings tab avatar, colour/gradient background editor, and full-UI text size scaling. [settings](STATUS.md#settings--appearance), [privacy](STATUS.md#privacy--security) |
| M39 Stories after the strip | done | Camera video (`AVCaptureMovieFileOutput`), reply, share/repost, profile story-album shelves, and live-story metadata/RTMP/preview surfaces (live SFU playback/host blocked on M21). [stories](STATUS.md#stories) |
| M40 Bots and mini apps | done | Web App host (`TGWebAppLauncher`), in-app browser over OpenSSL TLS 1.2/1.3 (`TGWebTLSProtocol` + `TGWebCompat` verified on iOS 6.1.6 `iPod4,1`), trusted Mini App bot cache, browser domain exceptions, inline bot mode, bot commands, guest bots, and `TG_DEV` gating. [bots-payments](STATUS.md#bots-stars--payments) |
| M41 Dark theme and auto-night | done | Official `.tgios-theme` files with `isDark`, Night Blue palette, Auto-Night scheduling, and wallpaper automatically following active theme. [settings](STATUS.md#settings--appearance) |
| M42 Landscape and iPad | wontfix | Closed as out of scope (portrait iPhone layout only). |
| M44 Message detail and unread TDLib fields | done | Rich-message blocks, author signature, view/forward counts, viaBot, guest bots, timer countdown, service-action buttons, slot-machine reels, animated gift artwork (`mint_date`, `min_price`), story card picture, call discard reasons, live-location heading, and `0 todo / 0 open` in `scripts/tdlib_fields.txt`. [message-types](STATUS.md#message-types--cards) |
| M45 Updates, changelog and usage | done | MTProto inline bot update checker, official update dialog with changelog, anonymous telemetry, Cydia repo on GitHub Pages (`gh-pages`). |

## Open milestones

All safe TDLib business logic is closed. Only M21 (group-call / live-story SFU
media) and two hardware verification passes remain.

| Milestone | Status | Left |
|---|---|---|
| M21 Group-call audio & video SFU | `planned` | Multi-peer RTP/SFU audio & video engine, AudioUnit mixing in `TGGroupCallViewController`, private video calls, and live-story playback/hosting. |
| M38 Media polish | `partial` | `tlottie` renderer, live photo extraction, video scrub preview, saved GIFs, sticker search, and link preview picture done. 4S custom-emoji animation check left. |
| M43 Platform delivery and device coverage | `partial` | Universal arm64+armv7 fat IPA, background keep-alive, crash telemetry, and iOS 6.1.6 (`iPod4,1`) verification done. 4-inch screen pass (iPhone 5/5c) left. |

## M21: Group-call audio & video SFU

- [ ] `planned` WebRTC/RTP multi-peer audio, AudioUnit playback and recording,
  per-participant volume and mute in `TGGroupCallViewController`.
- [ ] `planned` Decode the join payload and keep the call in the app, instead
  of returning it to TDLib and leaving `client has no group-call audio engine`
  on screen.
- [ ] `planned` Active-speaker video decode for video chats, private video call
  polish, and live-story stream playback / host broadcast (`TGLiveStoryViewController`).
- [ ] `planned` The sample AES buttons in the video-chat tools move behind
  `TG_DEV`; they test crypto, not a call.

**Blocked by:** tgcalls is WebRTC and C++17; there is no armv7 build and iOS 7
has no VideoToolbox encoder. The signalling, participant list, RTMP URLs and
recording flags are already wired.

**Closes:** `calls.md` — Group-call audio, Private video calls; `groups.md` —
Group-call audio; `stories.md` — Live story screen, Live story playback, Live
story host, Story comments and paid pins.

## M38: Media polish

- [x] `done` Official `tlottie` renderer (Rust static lib for armv7, arm64 and
  host) for mattes, trim paths, gradients and repeaters.
- [ ] `partial` Custom-emoji animation checked on a 4S (`TGDeviceTierLegacy`).
  On `iPod4,1` (iOS 6.1.6, single-core A4, `bench/20261126-144334`), chat
  scroll holds 60.0 fps (480/480 frames, 0% dropped, worst 21-22 ms, 0.14 s
  app CPU over 8.03 s); live animated-sticker playback is gated to Legacy+.

**Blocked by:** hardware check on a 4S.

## M43: Platform delivery and device coverage

- [x] `done` iOS 6 support: iOS 7-only calls are guarded; verified on real
  iOS 6.1.6 hardware (`iPod4,1`, `scripts/walk.sh --pass light` 39/39 screens
  passed with 0 crashes).
- [ ] `partial` A 4-inch screen check on a 5/5c; the UI was built for
  3.5-inch.

**Blocked by:** hardware on the bench.

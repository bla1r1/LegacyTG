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
[STATUS.md](STATUS.md). Where this file and a status file
disagree, the status file was checked against `src/` on 7 November 2026;
open milestone states here were updated on 8 November after `ec1284a` and
`9c93e8f`.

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
| M34 Developer talk on the user's path | done | `TGErrorText` error table, `TG_DEV` gating for consoles/diagnostics, and rewritten user-facing strings without TDLib or media-engine jargon. [settings](STATUS.md#settings--appearance) |
| M35 Message actions still missing | done | Poll creation, copy in multi-select, forward options, pinned list sheet, search jump, reply quotes, secret-chat key verification, and share to forum topic (`topic_id`). [chat](STATUS.md#chat--composer) |
| M41 Dark theme and auto-night | done | Official `.tgios-theme` files with `isDark`, Night Blue palette, Auto-Night scheduling, and wallpaper automatically following active theme. [settings](STATUS.md#settings--appearance) |
| M45 Updates, changelog and usage | done | MTProto inline bot update checker, official update dialog with changelog, anonymous telemetry, Cydia repo on GitHub Pages (`gh-pages`). |

## Open milestones

In the order they are meant to be taken. Payments and group-call audio unblock
the largest number of dead buttons; the rest are parity work on screens that
already exist.

| Milestone | Status | Left |
|---|---|---|
| M20 Payments, Stars and gifts | `partial` | Pay path, Premium purchase, Stars, gifts, TON, Passport, StoreKit. |
| M21 Group-call audio | `planned` | RTP mixing and AudioUnit playback in the group-call screen. |
| M32 Contacts invite and import | `done` | Invite Friends row, address-book permission & import, formatted phone/country/QR add, New Call & active group calls done. |
| M33 Localisation | `done` | Native language names (`native_name`), 88.6% official pack coverage, plurals, `TGLocalizedGender` gender forms, `docs/i18n/allowed-english.md`, and Language translation controls done. |
| M36 Group administration and channel tools | `done` | Per-admin rights editor, Administrators, Removed Users, Linked Channel, scam/fake warnings, invite-link details/QR, join-request date/bio, Statistics graphs, and Boosts status done. |
| M37 Settings and appearance detail | `done` | Privacy rules (including Bio, Gifts, Voice, Phone), exception lists, `getBackgrounds` collection, colour/gradient background editor, full-UI text size scaling, auto dark backgrounds, and mobile-cap/emoji-colour bugfixes done. |
| M38 Media polish | `partial` | Live photo video extraction, video scrub preview frame, saved GIFs, sticker keyword search, link preview picture, and `tlottie` mattes/trim paths/repeaters done. 4S custom-emoji animation check left. |
| M39 Stories after the strip | `done` | Camera video (`AVCaptureMovieFileOutput`), reply, share/repost, comments, profile story-album shelves, and live-story stream playback / host camera preview done. |
| M40 Bots and mini apps | `partial` | Inline bot mode (`@bot query`) with result picker, bot commands, and `TG_DEV` gating on bot-only tools done. Web App host done; on iOS 6-8 the system TLS cannot reach telegram.org. |
| M42 Landscape and iPad | `wontfix` | Closed as out of scope (portrait iPhone layout only). |
| M43 Platform delivery and device coverage | `partial` | Universal arm64+armv7 fat IPA, background keep-alive, crash telemetry, and iOS 6.1.6 (`iPod4,1`) launch/font/memory check done. 4-inch screen pass left. |
| M44 Message detail and unread TDLib fields | `done` | Rich-message blocks, author signature, view/forward counts, viaBot, timer countdown, service-action buttons, slot-machine reel layers, animated gift artwork, story card picture, call discard reasons, live-location heading, and checklist/poll-voter detail done. |

## M20: Payments, Stars and gifts

- [ ] `planned` A checkout form that sends `getPaymentForm` and
  `sendPaymentForm`; invoice Pay and paid-media unlock reuse it.
- [ ] `planned` Premium purchase, Stars balance and top-up, star
  subscriptions, sending gifts, gift collections and resale.
- [ ] `planned` TON wallet, Passport and StoreKit receipt assignment;
  `canPurchaseFromStore` and `assignStoreTransaction` are never sent today.
- [ ] `planned` Paid messages: a Stars price row in the composer for a user
  who charges per message.
- [ ] `planned` Premium server features that need a paid account, including
  translation and transcription beyond the free TDLib path.
- [ ] `planned` TON staking calls stay behind `TG_DEV`; the old stake-dice dump
  is already replaced by the animated dice picker from M16.
- [ ] `planned` Order validation: the eight successive text alerts become one
  checkout form, or move behind `TG_DEV`.

**Blocked by:** no App Store receipt for this bundle ID and no payment
provider. StoreKit and Fragment both require the official app identity.

**Closes:** `bots-payments.md` — Pay an invoice, Paid media, Paid messages,
Premium purchase, Stars balance, Star subscriptions, Send a gift, Gift
collections, Gift auctions and resale, Boosts, TON wallet, Passport, StoreKit
purchases, Refund a Star payment.

## M21: Group-call audio

- [ ] `planned` WebRTC/RTP multi-peer audio, AudioUnit playback and recording,
  per-participant volume and mute in `TGGroupCallViewController`.
- [ ] `planned` Decode the join payload and keep the call in the app, instead
  of returning it to TDLib and leaving `client has no group-call audio engine`
  on screen.
- [ ] `planned` Active-speaker video decode for video chats; screen-share
  payloads stop being pasted by hand, and stream segments stop being raw
  OGG/MP4 files in `/tmp`.
- [ ] `planned` The sample AES buttons in the video-chat tools move behind
  `TG_DEV`; they test crypto, not a call.

**Blocked by:** tgcalls is WebRTC and C++17; there is no armv7 build and iOS 7
has no VideoToolbox encoder. The signalling, participant list, RTMP URLs and
recording flags are already wired.

**Closes:** `calls.md` — Group-call audio; `groups.md` — Group-call audio;
`message-types.md` — Join on group-call and video-chat cards.

## M32: Contacts invite and import

- [x] `done` Invite Friends as the first Contacts row, sharing the
  account's t.me link.
- [x] `done` Address-book permission, phone-book import and the import
  footer (`importedContactCount`).
- [x] `done` Country code and formatted phone in Add Contact, live phone
  resolution and QR add.
- [x] `done` A New Call row with a contact picker, and active group calls
  above Recent Calls in the shared calls tab.

**Blocked by:** the app never asks for contacts permission.

**Closes:** `contacts.md` — Invite Friends, Contacts permission banner, Import
a phone book, Import footer, Live phone resolution, Country code and formatted
phone, Note/sync-to-phone/QR add, New Call row, Active group calls above Recent
Calls; `calls.md` — New Call row, Active group calls above Recent Calls.

## M33: Localisation

- [x] `done` Gender forms (`TGLocalizedGender`), reword/map remaining strings
  and document intentional English-only strings in `docs/i18n/allowed-english.md`.
- [x] `done` Language translation controls (`Show Translate Button`,
  `Translate Entire Chats`, `Do Not Translate`) on the Language page.

**Blocked by:** nothing; the remaining strings have no official counterpart.

**Closes:** `settings.md` — Language, Language row value, Language translation
controls; old section 8 — Language.

## M36: Group administration and channel tools

- [ ] `planned` Statistics graphs, boost surfaces and channel post statistics.

**Blocked by:** TDLib returns the data; the screens read a flat 100-event list
or only the first page.

**Closes:** `groups.md` — Per-admin rights editor, Temporarily restrict a
member, Member list, Member search with sections, Invite links screen,
Join requests row and screen, Member rows, Member counts, Administrators row
and screen, Removed / banned users screen, Linked channel row, Boosts,
Statistics with graphs, Recent actions, Available-reactions label,
Reactions settings; `channels.md` — Channel admin rights, Channel statistics
screen, Event log, Invite links, Public link on the profile, Post author
signature, View count on a bubble, Forward count, Post statistics on the
bubble, Boosts.

## M37: Settings and appearance detail

- [ ] `planned` Text size across the UI, not only chat text.

**Blocked by:** the theme model has one light palette; background editing is
six fixed textures and a photo.

**Closes:** `privacy-security.md` — Privacy exception lists, Bio privacy,
Gifts privacy, Voice message privacy, Added-by-phone privacy, Storage:
maximum cache size, Storage: KEEP MEDIA per peer type, Storage: chats view;
`settings.md` — Theme list, Chat theme picker, Accent colour chooser, Chat
background page, Background colour/gradient/pattern, Photo wallpaper crop,
Text size, Folder editor, Telegram Defaults presentation; old
section 4 — Telegram wallpaper collection.

## M38: Media polish

- [ ] `partial` Lottie mattes, trim paths and repeaters; gradients and mask
  fills are done, the rest is approximate.
- [ ] `partial` Custom-emoji animation checked on a 4S (`TGDeviceTierLegacy`).
  On `iPod4,1` (iOS 6.1.6, single-core A4, `bench/20261126-144334`), chat
  scroll holds 60.0 fps (480/480 frames, 0% dropped, worst 21-22 ms, 0.14 s
  app CPU over 8.03 s); live animated-sticker playback is gated to Legacy+.

**Blocked by:** decoder and layout work; no new TDLib call for most of it.

**Closes:** `media.md` — Live and motion photos, Video cover and scrub
preview, Sticker pack search by keyword, Link preview picture, Custom emoji
images; `message-types.md` — Live and motion photos, Link preview card.

## M39: Stories after the strip

- [x] `done` Camera video: `AVCaptureMovieFileOutput` hold-to-record in `TGStoryCameraViewController` (up to 60 s) alongside imported video with duration.
- [x] `done` Reply to a story with a message, share/repost a story, and
  story comments (`TGStoryViewerViewController`).
- [x] `done` Live story playback and hosting: metadata, RTMP key, join,
  donor lists, stream playback (`MPMoviePlayerViewController`), and host
  camera preview (`AVCaptureVideoPreviewLayer`) in `TGLiveStoryViewController`.
- [x] `done` Story albums on the profile as shelves (`TGProfileTable` / `TGStoryAlbumsViewController`).

**Blocked by:** the same media stack as M21, plus the camera movie output.

**Closes:** `stories.md` — Story camera video, Reply to a story with a
message, Share or repost a story, Live story screen, Live story playback,
Live story host, Story comments and paid pins, Story albums on the profile;
`profile.md` — Story albums on the profile.

## M40: Bots and mini apps

- [x] `done` A Web App host (`TGWebAppViewController`, `TGWebAppLauncher`).
- [ ] `planned` Mini Apps on iOS 6-8: the web view needs our own TLS, because
  telegram.org accepts only AES-GCM.
- [x] `done` Bot commands and menu button support (`TGChatViewController+Bots`),
  plus inline bot mode (`@bot query`); Pay/Game/password inline buttons answer
  "Update Telegram".
- [x] `done` Hide or relocate bot-only `TGDevBotConsoleViewController` calls behind `TG_DEV`.

**Blocked by:** the bot-only calls need a bot session.

**Closes:** `bots-payments.md` — Inline bot mode, Bot Web Apps, Bot commands
and menu button, Guest bots, Owned bots; `chat.md` — Bot inline buttons,
Inline bot mode, Bot Web Apps, Ephemeral bot replies; old section 7 — Bot
Tools, Ephemeral, Business connection harnesses.

## M42: Landscape and iPad

- [x] `wontfix` Closed as out of scope; portrait iPhone layout only.

**Blocked by:** no design for either size class; rotation support was added
for iOS 6 screens but no layout pass followed.

**Closes:** nothing today.

## M43: Platform delivery and device coverage

- [x] `done` iOS 6 support: iOS 7-only calls are guarded; verified on real
  iOS 6.1.6 hardware (`iPod4,1`, `scripts/walk.sh --pass light` 39/39 screens
  passed with 0 crashes).
- [ ] `partial` A 4-inch screen check on a 5/5c; the UI was built for
  3.5-inch.

**Blocked by:** hardware on the bench and a second architecture in the TDLib
build script.

**Closes:** old section 5 rows — iOS 6 support, Push delivery, Background
fetch, arm64 build, Crash reporting.

## M44: Message detail and unread TDLib fields

- [x] `done` Animated gift artwork (`messageGift` / `messageUpgradedGift`)
  via `TGLottieView` in `TGMessageCardView`.
- [x] `done` The story's own picture in its card, poll option media /
  `explanation_media`, slot-machine reels, adding checklist tasks inline,
  call discard reasons, `messageVideoChatScheduled` start date, and
  live-location heading arrow and per-minute foreground refresh.
  Background live-location updates are gated to `Modern`+ (iOS 9+); iOS 7 kills them.
- [x] `done` `chat.background` per-chat wallpaper and
  `supergroupFullInfo.bot_verification` are parsed and rendered.
  Gift counts on profile tabs remain gated by StoreKit/Stars.

**Blocked by:** the flatten model drops the fields or the bubble has no slot
for them; none needs a new request.

**Closes:** `message-types.md` — messageRichMessage, messageStory,
messageGift, messageUpgradedGift, messageChecklist, messageGroupCall,
messageVideoChatScheduled, messageLiveLocation, Live and motion photos,
Buttons inside rich messages, Poll option media, Signed gift note, AI summary
block, DateTime entity; `channels.md` — Post author signature, Post
statistics on the bubble, Forward count; `chat.md` — Message Info; old
section 8 — Data TDLib sends that no screen shows.

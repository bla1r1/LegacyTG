# Changelog

## Unreleased

### Calls
- Jailbreak: the LegacyTG Calls package shows an incoming call full screen over the lock screen and other apps, wakes the screen and keeps the app connected. Turn it on in Settings > Notifications and Sounds > Full-Screen Calls. It replaces the background daemon.
- The same package brings back banners and lock-screen notifications on iOS 6 when LegacyTG is installed from Cydia. On iOS 6 Cydia now installs it together with LegacyTG.

### Gifts and Stars
- Gift shop: send a gift, buy a collectible from the resale store, take part in an auction. A gift's page can upgrade, craft, transfer, sell and answer offers.
- Each Star transaction opens its page. Resale and received gifts show their real price.
- Star reactions keep the name you chose last.

### Chats
- Reply to a message in another chat; suggest a post to a channel with a price and a time, also as its administrator from a person's topic.
- A channel opened by link shows Join Channel at once instead of a message field first.
- Inline bots' rows show pictures, durations and places. A chat with a theme shows its wallpaper.
- Quotes open at the quoted line. Forum topics have their own unread and read marks.
- Polls: a menu on each option with who added it and when; the latest voters' pictures by the poll and by each answer.
- A giveaway names the channels to join and the countries; its results name the winners. Tap a name to open it.
- The attachment menu shows only the bots that work in this kind of chat.
- Instant View shows tables, pictures in the text and embedded posts.
- News has settings: topics for For You, the folders Added reads, translation, hidden channels, and compact or expanded posts. For You no longer stays empty.
- The News tab shows only to accounts that can use it: while Telegram asks for Premium, a free account has neither the tab nor Channels Feed and Hide from Chat Lists in a channel's menu. It comes and goes with Premium, without a restart.
- A channel hidden from the chat lists says Added to News at the bottom. Tap it for Add to Chats, which brings the channel back muted, or Remove from News.
- The preview over a held chat keeps its title when the menu is long.
- Premium subscribers are recognised: Settings shows Emoji Status and Telegram Business, and custom emoji, stealth mode and story durations are no longer refused by the app.
- Menus put a tick beside the chosen line, also in the options of Forward.
- Night Mode switched on over an open chat repaints all of it: the pinned message, the message field, Join and Mute, and the text in the bubbles.
- A channel scrolled up to old posts stays there: new view counts, reactions and edits no longer throw it down to the newest post. The same in groups, and after a vote, a reaction or a delete.
- The down button goes to the newest post also from far up or from an old post opened by link, and no posts are skipped after the connection was lost.
- A forum topic, a post's comments and a chat in Saved Messages show only their own messages, however far you scroll and whatever is written elsewhere in the group. The pinned messages and the unread mention and reaction buttons are the topic's own too.

### Profile, stories and links
- A reposted story says whose it is and opens the original; an edited one is marked.
- A story with music names the track; tap it to save the track to your profile or Saved Messages.
- The QR code page shows the card's theme; choose a colour or a collectible for it there.
- Stories: comments of a live story show their Stars, reactions and time; taps on links and places land where they are drawn.
- More `tg://` and `t.me` links open their screen: settings pages, business chats, gifts, text styles, a moment in a video.
- Links in a bio, a story, search and Instant View open in the browser chosen in Settings > Data and Storage > Web Browser. That choice now also wins over the one made on your other devices.
- Privacy exceptions can hold groups. Quick replies show albums as one row.

### Speed and memory
- The chat list no longer rebuilds for every single update, and Settings > Device > Pause Updates on Scroll works again.
- The chat list drops about 40% fewer frames while it scrolls on the iPod touch 4, and no longer builds its rows behind an open chat.
- A closed story, and a chat left with music on or a live location in view, no longer stay in memory. A story video that loads late no longer plays over the next story.
- Fixed a rare crash right after launch, while the chat list was being saved, and one when a chat with a playing animated sticker was closed.
- TDLib 1.8.73.

## 3.1 (10) - 2026-12-20

### Crashes and memory
- Recording video notes no longer kills the app: on iOS 6 every recorded piece kept 15 MB of memory.
- Fixed crashes when a screen opened while another was still closing, when the browser closed during a load, at the end of a group call and while the system was closing the app.
- Lists and text fields on iOS 6-8 no longer call a screen that is gone (24 classes).
- A photo in a chat no longer costs up to 35 MB while it is scaled; the emoji face no longer takes 14 MB on iOS 6; Forward no longer keeps every picture in memory.
- A web page with very long or deep scripts, or with many files, no longer crashes or freezes the app.
- A file downloaded in the browser cannot leave the downloads folder, whatever its server names it.

### Speed on iOS 6
- The first chat after launch scrolls at once instead of freezing for about 2 s.
- Big groups no longer stop for 1-3 s on names in letters no font has.
- The first message with an emoji no longer takes 1.9 s to lay out.

### Chats
- Messages sent in a forum topic stay in that topic, and drafts are kept per topic and read from your other devices.
- Invite links show the chat's card first and open the chat after joining. Chats guarded by a bot open its Mini App.
- A single 🎲 🎯 🏀 ⚽ 🎰 🎳 is sent as a dice and rolls.
- Bank card numbers and TON addresses in messages copy on a tap.
- A bot's streamed answer shows as it is written and can be stopped. Bot keys that ask for your phone number or location send them after a question; keys a bot has disabled are grey.
- Force reply, the bot menu button's Mini App, and a Mini App that closes once it has sent its message.
- "Delete for All" is offered only where Telegram allows it. Retrying a message too early says how long to wait.
- Editing a message keeps its link preview options. Scheduled messages show their time, repeat and video processing.
- Video notes: two in a row no longer overwrite each other, and leaving the app pauses the recording.
- Poll results have their own line for the bar and the mark, and a poll says why you may not vote in it.
- Photos follow the corners of their bubble, and round plates are round again on iOS 6.

### Groups and channels
- Channels have the limit of different reactions per post, and changing the reactions no longer resets it.
- Do Not Restrict Boosters in group permissions; the chosen sticker and emoji packs are shown by name.
- A channel opened by link shows its subscriber count.

### Stories, privacy and links
- A reply to a story shows the story and opens it; places, venues and gifts on a story answer a tap.
- Saving the exceptions of a privacy setting no longer erases its group, Premium and bot exceptions.
- Proxy, folder, language, video chat and settings links open the page they name.
- Telegram FAQ opens again.
- Telegram ads are not shown anywhere in the app.

### Browser
- A tap on a picture opens it in the media viewer with the others of the page; the menu has Photos and Videos.

## 3.0 (9) - 2026-12-13

### Calls
- Group calls and video chats carry sound over Telegram's SFU: join, mute, speaker, per-participant volume and the speaking indicator (up to 6 voices mixed on Vintage, 12 elsewhere).
- The group call screen is redrawn after official's VideoChatScreen: black, video tiles on top, the people on a dark card, one row of 56 pt speaker / video / microphone / leave controls in official's colours. Invites, the invite link, call messages and End Video Chat are in "...".
- Others are heard in group calls: SRTP decrypted the header extension the SFU puts on every packet, so every voice was dropped. A muted listener also keeps sending silence, or the SFU stopped sending them the others.
- Opening a video chat (the bar over the chat, the card in it) joins it at once; there is no second Join. The screen closes when the call ends, when you are removed, or on leave, as a private call's does.
- Tapping a person opens official's context menu: volume slider (0–200%), Mute / Allow to Speak, Mute for Me, Send Message or Open Group / Channel, Remove. The separate participants page is gone. The line under a name is official's: this is you, speaking, the bio, listening.
- The camera works in group calls on every device that makes private video calls, through official's Video Preview (front or back camera, Continue). Other people's video is not shown yet.
- A chat with a running video chat shows a strip under the bar (title, "N participants" or "Tap to join", Join), so the call opens from the chat.
- Private video calls: switching the camera keeps the frame-rate cap and no longer shows a stale frame.
- Live stories: a full-screen live view with the camera preview, the broadcast, live comments and paid pins.
- Paginated call history.

### Forums
- The topic list has official's header: the group's name and member count (tap for Group Info), the group picture on the right and a "..." menu with Group Info, Add Member, New Topic and Show / Hide General Topic.
- Topics have their coloured bubble icons; the latest topics show in the chat list preview.
- Topic Info: tap a topic's title or icon for its own page with the icon, "in <group>", Mute, Search, its link and only that topic's media.
- A topic's chat keeps the topic's name in the bar instead of switching to the group's.
- The topic list opens on the last list seen while Telegram answers (7 s on a cold iPod touch 4 before).

### Chats
- Forward is redrawn as official: Chats and Contacts, folders, Select to send to several chats; contacts show their saved names.
- Attachments: captions, albums, "send as file", video badges and spoilers; a hold menu on the send and voice buttons; voice notes can be paused and previewed before sending; round video gestures.
- Composer autocomplete, inline emoji search and skin tones; Create Link in text formatting; caption translation.
- In-chat search: a search bar in the navigation bar and filter chips that stay put.
- Several pinned messages in one bar, Save and Share in the message menu, a separator above Delete in the hold menu, iOS 8+ and 11+ swipes.
- Message cards as official's: gifts, upgraded gifts, suggested photos, wallpapers, birthdays, story mentions, giveaways, stake dice, contacts, calls, games and invoices; rich messages expand with Show more; translation, effects, paid media and Stars checkout, payment receipts, one-shot location.
- Read ticks: own messages showed one tick forever; they show read again. Reactions under own messages sit at the bubble's right edge.
- Round notes: the unplayed dot moved into the duration plate.

### Chat list and search
- Reaction and poll badges, media thumbnails, New Secret Chat, the archive row on top of All chats, a hold peek card on iOS 6-12.
- Global search filters by Archive and Folder; Mark as Not Spam; monoforum routing.
- The folder strip keeps its scroll across a switch; the in-app banner shows the chat's photo.

### News, communities, Stars
- The News tab (Added and For You) where Telegram turns it on for the account.
- Communities: lists, member counts and every admin action.
- Gifts and Stars: resale, auctions, upgrades, refunds, gifting and reactions; Premium plans and Stars transaction pages; Affiliate Program for bots; giveaways can be joined and prepaid ones launched.

### Profiles, settings and accounts
- Four account slots for every account, a full account switcher and per-account log out; an upload in flight survives a switch.
- Profile headers, tabs, audio rows and collectible usernames; shared media calendar and selection.
- Notification exceptions by category, reaction notifications, in-app alert options and New Contacts.
- Passcode with Touch ID and data wipe, per-chat cache controls, storage, autosave, privacy and appearance options.
- Background Preview (blurred, motion, dimming) for every way to set a wallpaper; the wallpaper grid loads again.
- Sticker pack search and previews, live photos, link preview thumbnails.

### Browser
- In-app browser with its own TLS 1.2/1.3 (OpenSSL), downloads, and CSS and JavaScript (up to ES2023) lowered for the old WebKit, so modern sites open on iOS 6.

### Client and fixes
- TDLib 1.8.72.
- A crash when a forum's topics changed right after its screen closed (iOS 6), and the same pattern in 20 other screens.
- Holding a channel in the chat list no longer crashes the app.
- Sign-in: QR login survives unexpected states; all sign-in screens polished.
- Push notifications open the account they were sent to.
- Sticker packs by name, story links and the secret chat screenshot notice reach Telegram again.
- Card and external checkout are turned off on iOS 6, where their pages do not load safely.

## 2.2 (8) - 2026-12-05

### Profile and bots
- Profile editing: name, bio, username, birthday and personal channel; a new avatar from a photo, a trimmed video or an emoji on a background; the profile photo pager and grid.
- Bot pages: the bot profile with its "..." menu, description limit and locked username; report flow, gift collections and Change Number.
- Profiles show emoji status, covers and gifts; deleted accounts are handled in chats and the chat list.

### Emoji and stickers
- The Emoji tab is one feed as in official Telegram: the standard emoji groups first, then your custom emoji packs, with pack icons at the end of the strip.
- Installed emoji and sticker packs in the avatar "Use an Emoji" picker and the emoji status picker.
- Favourite stickers, saved GIFs and status lists load again.
- Emoji on iOS 6 are drawn from the bundled colour font; stickers play faster (NEON Lottie, WebP decoded at display size).

### Chats and media
- Sending photos and albums fixed; picked photos send at once, with a separate Timer button for view-once and self-destruct.
- Chat wallpapers from the server, blurred and dimmed in the dark theme; per-chat wallpapers.
- Inline bot buttons sit below the bubble; reply keyboards update live and follow the theme; request-poll, request-chat and request-users buttons.
- Mini apps (launcher, device access), business chat automation, contact import, story and gift features, group statistics and boosts, translation controls and text size.

### Client and fixes
- TDLib is called through a direct C bridge instead of JSON: no JSON parsing for updates and requests, less CPU and memory on armv7.
- The app refuses a TDLib library built for another bridge layout at start, instead of crashing on the first update.
- Settings shows the signed-in account immediately at launch.
- iOS 6: settings cards no longer stay dark after switching from the dark theme to the light one.


### Chats, search and message actions
- Message detail and TDLib fields: channel posts and forwarded messages display `author_signature` even without view counts, `forward_count` and `forwardSource` attribution, `via_bot_user_id`, `linkPreview` media, and all fields in Message Info.
- Rich messages (`messageRichMessage`): formatted text entities (bold, italic, underline, strikethrough, code, spoiler, links, mentions), tables, embedded media blocks, and tappable article button rows.
- Timed messages and service actions: live timer countdown (`deleteAt`) in the message stamp, and interactive accept/set actions on `messageSuggestProfilePhoto`, `messageSuggestBirthdate`, and `messageSuggestedPost*` service messages.
- In-chat search filters: horizontal filter chips (`All`, `Photos`, `Videos`, `Files`, `Links`, `Music`, `Voice`, `Sender`, `Date`) and tap-to-jump to the exact message.
- Global search scopes and tokens: `Channels`, `Apps`, and `Posts` scopes alongside search tokens (`Archive`, `Folder`, `Peer`, `Date`).
- Forum topic forwarding: `TGForwardPicker` lets you pick a target topic (`topic_id`) when forwarding into a forum supergroup.
- Secret chat key verification: Encryption Key row added to secret chat profiles.

### Groups, settings, notifications and media
- Group administration: per-administrator rights editor with custom title (`setAdminRights`), `Administrators` and `Removed Users` lists, `Linked Channel` / `Discussion` row, scam/fake warning rows, invite-link details with QR code and revoked grouping, and join-request date/bio rows.
- Settings and privacy: added `Bio`, `Voice Messages`, `Finding by Phone Number`, and `Gifts` privacy rules; official wallpaper collection (`getBackgrounds`) merged into Chat Wallpaper; fixed `setAutoDownloadOverMobile` overwriting limits with 10 MB and `setChatAccentColour` clearing a group's background custom emoji.
- Notifications and media: per-scope custom notification sound picker, `Names on Lock Screen` toggle, live/motion photo (`content.video`) metadata extraction, and throttled `AVAssetImageGenerator` scrub preview frames in the video viewer.
- Error mapping and dev gating: unified `TGErrorText` mapper translates raw TDLib error codes (`PHONE_CODE_INVALID`, `Bad Request: ...`) into user-facing sentences with `"Telegram refused that."` fallback; diagnostic consoles (`File Tools`, `Active Notifications`, `TDLib State`, `Stars` console, call diagnostics) gated behind `TG_DEV`.

## 2.1 (7) - 2026-11-25

### Chats and messages
- Quote selection: select a span of text inside a message bubble and reply quoting that fragment (`inputTextQuote`).
- Inline bots (`@bot query`): recent inline bot suggestions, richer result cards and action buttons.
- Multi-select copy: select multiple messages and copy their text together.
- Forward options: sheet to hide sender names or strip media captions before forwarding.
- Pinned messages list: dedicated sheet listing all pinned messages in a chat, plus in-chat search jump.
- Scroll jump buttons: anchored cleanly above the input bar and channel bottom bar so they no longer overlap.
- Video notes: rear-camera hardware LED torch toggle when recording, and screen lamp on the front camera.
- Callouts and menus: popup menus and reaction emoji adapt cleanly across light and dark themes.

### Profiles and media
- Profile header: accent cover gradient, Premium star badge, profile rating badge, third-party verification note (`bot_verification`), unofficial client notice, gift-derived name colour and gift count.
- Business profiles: opening hours with open/closed status and location map thumbnail.
- Profile QR code: reachable directly from the profile menu, rendered with bundled `qrcodegen` so it works on iOS 6 without Core Image.
- Profile media tabs: GIF and Polls panes, photo/video split, month sections and calendar, pane counts, in-pane search, multi-select, and actionable Files, Voice and Links rows.
- Avatars: placeholder gradients aligned with official Telegram, fixed avatar caching (`avatars_v2`), late-download handling and stale `file_id` cleanup.

### Settings, folders and notifications
- Settings search: local instant search over every Settings section with deep linking and row highlighting.
- Folders and search: unread counts on folder tabs and a Downloads shortcut in global search.
- Notifications: system permission warning banner and badge settings (include muted chats, count messages vs chats).
- Dark theme and Auto-Night: `.tgios-theme` support, built-in Night Blue theme, scheduled Auto-Night and wallpaper switching with the active theme.
- Update check: checks for new app releases hourly.

### Performance (armv7 and older hardware)
- Chat list: cell accessories consolidated into one `TGChatRowMetaView` (6 layers per row instead of 16, worst scroll frame latency reduced from 35 ms to 22 ms).
- Chat cache and memory: message page cache moved to `pages.sqlite` with TDLib's message DB disabled, `TGMessageModel` replaces per-message dictionaries, and chat layout caches are shared across chats with memory-warning eviction.
- Off-main rendering: background text rendering (`TGTextRenderAsync`), cached `CTFont`, targeted cell reloads, C++ throttling of noisy TDLib updates and `yyjson` for synchronous queries.
- Audio and video notes: `AVAudioSession` and player setup moved off the main thread; redundant contacts reloads removed.

### Security and fixes
- Passcode privacy: privacy cover shown when backgrounding the app with a passcode set, and notification text hidden ("New message").
- Link and parser safety: external URL allowlist (`http`, `https`, `tg`, `telegram`, `mailto`), timed pasteboard clear for sensitive values, and hardened parsers across core, calls (ICE/STUN/DTLS/SRTP), themes, Lottie and the video player.
- Fixes: chat pagination stays anchored during trimming, login code length and focused box border fixed, story viewer hides the status bar on iOS 6+.

## 2.0 (6) - 2026-11-24

### Irreversible: read before updating
- The local Telegram database is now encrypted. On the first launch of 2.0 an existing database is re-encrypted with a key kept in the keychain; chats, media and the login stay. After that, 1.5 and older cannot open it: going back to an older version means signing in again and downloading the chats anew.
- App files are protected until the phone is first unlocked after a restart. Until that first unlock the app waits instead of opening the database.

### Calls
- Video calls: one-to-one video calls with the official Telegram apps over the 9.0.0 protocol. H.264 through the phone's hardware encoder and decoder on every iOS from 6 (VideoToolbox, which iOS 6 and 7 do not expose publicly), VP8 when the other side has no H.264, the camera can be turned off mid-call. Checked between an iPod touch 4 on iOS 6.1.6 and the official iOS app, both ways.
- Clear sound on old phones: the crackle and the 400 ms delay on the iPod touch 4 came from encoding on the audio thread, which skipped 60% of its cycles. Encoding and decoding now run on their own threads; audio goes in 60 ms Opus packets with forward error correction sized from the loss the other side reports, and a playout buffer stretches speech over gaps instead of clicking.
- Steadier video: lost packets are asked for again with a wait matched to the round trip, keyframes are requested again when they do not arrive, the send rate follows measured loss, the other side is asked for less when the phone falls behind, and frames are decoded in the camera's own colour range (55-85 ms per frame were spent converting).
- Peer-to-peer calls: when both sides' privacy settings allow it, the call goes straight between the two devices (on the same Wi-Fi it connected directly within a second), and returns to Telegram's relay within 3 s if the direct path goes quiet.
- Network changes: switching between Wi-Fi and mobile data or losing the network for 3-20 s no longer ends the call; the screen says "Connecting..." meanwhile.
- Ringing: incoming calls ring with the bundled ringtone and vibrate, respecting the mute switch; outgoing calls play a ringback once the other phone rings.
- Calls in the background: with the app behind another one, an incoming call arrives as a notification with the ring, and opening it brings up the call screen.
- Interruptions and audio routes: a phone call, an alarm or Siri pauses the call and it resumes afterwards; headphones and Bluetooth take the sound and give it back to the speaker when they leave; the proximity sensor darkens the screen at the ear.
- Fixed: every second call within one launch never started; versions 3.0.0 and 2.4.4 were offered to the other side without being implemented.

### Secret chats
- Secret chats work: start one from a profile with the official confirmation, see the official panel ("You have invited ... to join a secret chat" and what secret chats do) while it is empty, a green padlock and green name in the chat list, the padlock beside the name in the chat, the encryption key picture to compare, the self-destruct timer, and on iOS 7+ the "took a screenshot" notice to the other side.
- Fixed: starting a secret chat showed "An error occurred." even when it worked, and its profile opened without the person.
- As in every Telegram app, a secret chat exists only on the device it was started or accepted on.

### Polls
- Create polls and quizzes: Attach > Poll opens the official New Poll screen with a question and description, up to 12 options that appear as you type, Show Who Voted, Allow Multiple Answers, Allow Adding Options, Allow Revoting, Shuffle Options, and Set Correct Answer with an explanation. Cancel asks before discarding a filled poll.

### Emoji
- iOS 7: emoji are drawn from the bundled Apple Color Emoji pictures directly, in messages, names, chat previews and the emoji panel, every sequence up to Unicode 15.1 including flags, keycaps, skin tones and families. iOS 7 could not draw the bundled font under load: the app closed or froze for half a minute when the phone was turned with the emoji panel open.
- The right-facing people emoji of Unicode 15.1 no longer crash older iOS, and the font no longer carries picture metadata that iOS 7 misread.
- The emoji panel draws each emoji once and keeps the picture, so scrolling and turning the phone stay light on every device; the category strip shows the new emoji as well.
- Custom emoji: more of them animate in one message on stronger phones: 3 on iPhone 3GS/4 and iPod touch 4, 5 on iPhone 4S/5, 10 on iPhone 5s/6, 20 on newer; the rest show their still picture.
- Fixed: custom emoji overlapping in a row, country flags drawn as two letters, emoji cut at the bottom, bubbles too narrow for their emoji.

### iPad
- Master-detail split view: the chat list beside the open chat, with the iOS 6 bar gloss and tab bar chrome, a doodle wallpaper behind an empty chat, and the open chat kept selected in the list.

### Interface
- Every list screen follows one layout: the same empty states, add rows and sections across Settings, chats, contacts, groups, Business and Stars. Along the way: the Topics menu under its button, archive and Saved Messages rows, the notifications footer, the theme carousel, language search, Edit Profile, the Your Color header, login headings, the recent calls row, the call info button, wallpaper checkmarks, the AI compose bar, code entry boxes.
- The message field stays above the keyboard and the emoji panel through rotation and on iOS 7.
- The tab bar follows an emoji chat theme used for the whole app.
- Switch rows with a description no longer overlap the row below on iOS 6.
- Chat list: search and the archive row stay hidden above the list at launch; Saved Messages no longer shows an online dot; empty Stories and Archive panes in a profile are centred.
- Captions widen their bubbles, the composer footer no longer overlaps the text, and swipe actions in the chat list take taps.
- The sticker panel scrolls without end again and opens the right pack from the strip.

### Sign-in and accounts
- Phone numbers typed without + or 00 stay national (Kyrgyz 996... is no longer taken for a country code); a pasted international number is split correctly.
- Log Out returns to the login screen.
- Country flags show in the country list on iOS 6.
- The sessions list on your other devices shows this app's real version.

### Notifications and battery
- A background keep-alive keeps Telegram connected behind other apps and shows new messages as notifications.
- Leaving the app pauses animated stickers, video stickers and GIFs, sets you offline and defers list reloads.
- Smaller caches and memory-warning cleanup on 256 MB devices, so the system closes the app less often.

### Safety and stability
- Stickers, animated emoji, wallpapers, video and voice messages from other people are checked for size and structure before they are decoded, so a crafted file cannot exhaust memory or crash the app.
- The Telegram datacenter is read reliably from the session file for diagnostics.

### Size and install
- A smaller download: emoji pictures at 32 px, stripped binaries and JPEG artwork.
- Installing from Cydia or Zebra asks to restart SpringBoard so the icon appears at once, and the package is built in the format older dpkg expects.

## 1.5 (5) - 2026-11-19

- Apple Color Emoji: cartoon OpenMoji replaced with native 32-bit TrueColor Apple Color Emoji font (`AppleColorEmojiCompat.ttf`) extracted from macOS, with 40/64 ppem strikes covering Unicode 15.1 and 249 country flag ligatures. Glyphs render in full fidelity with smooth Apple gradients and calibrated gamma without blown highlights or quantization dithering.
- Animated stickers (.tgs): rendered via `tlottie` (no_std Rust engine compiled for armv7 iOS 6 softfp), with `TGLottieRender` C++ fallback and `TGCrashGuard` signal isolation to prevent malformed animation files from crashing the process.
- Chat performance: chats open instantly on the last-viewed page (`TGChatPageCache`) without blank screen flashes. Message bubbles are recycled through `TGChatCellPool` and drawn off the main thread via `TGTextRender` LRU cache, bringing smooth 60 fps scrolling on iPod touch 4 and iPhone 4S.
- Panel performance: instant loading and smooth scrolling across stickers, custom emoji and GIFs. Sticker shelves are cached on disk and in memory (`TGBitmapFile`, `TGJSONCache`), GIF minithumbnails stay in memory to avoid main-thread JPEG decode stalls, and grid clearing on tab switch is eliminated.
- TDLib 1.8.70: updated to TDLib 1.8.70 and compiled with size optimization (`-Oz`), shrinking the `__TEXT` segment by ~2 MB for a significantly lower RAM footprint on 256–512 MB devices.
- Telegram Stars & Giveaways: stars subscriptions, giveaways results with prize codes and participating channels, and unique gift releasing channels ("released by @channel").
- Profile enhancements: Star rating level badge and details sheet, video avatars looping in headers on Modern and Full tiers, and sticker profile pictures played over the background fill.
- Link previews & rich chat items: official action buttons under link previews (SEND MESSAGE, VIEW CHANNEL, VIEW THEME, etc.), Saved Messages reactions displayed as tag chips, big emoji pre-sized before sticker arrival, external album covers for tracks without artwork, and animated slot machine dice reels and lever.
- Secret media, polls and 18+ veil: self-destructing secret chat media with one-time view, open poll "Add an Option" support up to 100 characters, service line shortcuts leading directly to referenced polls/checklists/games, and 18+ sensitive media under official veil and confirmation alert.
- Stories and navigation: tappable links and message areas in stories with official hit testing and menus, deep-linking into specific Settings sub-pages (`tg://settings/blocked`, `passcode`, `storage`, etc.), and Instant View folding details, anchors and button rows.
- Recent Actions: channel name and profile colour changes are displayed with official text, colour dots and emoji swatches.
- Telemetry & stability: crash markers (`OOM@Screen`) recorded and reported on next launch, install distribution channel tracking (`src=ipa` vs `src=deb`), and active Telegram datacenter (DC 1–5) resolved directly from session binlogs.
- Cydia repository tooling: `update_repo.py` orders debs by control file Version rather than file timestamp, preventing old packages from overriding fresh builds.

## 1.4 (4) - 2026-11-16

- Sign-in works again. 1.3 was built with placeholder API keys, so Telegram refused every new sign-in, and the screen kept loading because the error was never shown. Errors from Telegram are shown again on every sign-in step.
- A fresh install opens on the phone number instead of an empty "Chats / Loading..." list, and Log Out waits on a spinner rather than an empty chat list.
- The phone step names your country and its code before you sign in. Country opens Telegram's full list: A to Z with an index and search by name or code.
- Log in by QR Code is back under the phone number.
- The keyboard closes when you tap empty space or drag the screen, on iOS 6 too, where the number pad had no way to close.
- Recent Actions for supergroup and channel admins: the last 48 hours of service actions in Telegram's own words.
- The passcode and the database key are kept on jailbroken installs: the 1.3 package had lost its keychain permission.
- More of what Telegram sends is shown: when someone was last online, story rings, chat list notices, the full hold menu, SMS word codes, call status and rating, extra usernames, the join request bar, slow mode, jumps to unread reactions and poll votes, why a message failed to send, link preview pictures, commenters' photos, auto-delete timers, quotes, bot commands, business hours and the public photo.
- The API keys are no longer readable as plain text in the app.

## 1.3 (3) - 2026-11-14

- iOS 6: the dark theme no longer closes the app at launch. It set a section-index background colour and a bar tint that only exist from iOS 7; both are checked now.
- One download for every device: `LegacyTG.ipa` carries the 32-bit (armv7) and 64-bit (arm64) app in one package, and the Cydia repository installs the same build.
- A message that failed to send is marked in the chat and in the chat list; one tap sends it again.
- Send files and music: the document picker on iOS 8 and later, songs from the music library on every version, plus silent and repeating scheduled messages. Music plays while it is still downloading.
- The chat list shows what a message is (photo, voice, sticker) with its thumbnail, who is typing in a group, reaction, poll and folder badges, and counts as 99+.
- Profile photos open full screen and swipe through every photo a person has; before, the gallery always said "No Photos".
- Fixes for iOS 6: the sign-in code screen, the terms screen, sending music and the profile music strip no longer close the app; the passcode is stored again on jailbroken installs.
- Switching accounts no longer shows the other account's themes, wallpapers or media; screens stop listening for updates when they close.
- Custom emoji: every emoji in a message is drawn (five identical ones were drawn once), and one the renderer cannot animate keeps its picture instead of a blank.
- Dates, file sizes and durations read the same everywhere: in the app's language, with the pack's units, and an hour-long track as 1:00:00.
- Search looks like iOS 6: the field and Cancel sit on the navigation bar, scopes are a bar segmented control, and "No Results" is said once.
- Chat Folders opens with the official explanation; Recent Calls shows photos and the official empty text; privacy pages use Telegram's own help text, so they translate.
- Reordering chat folders moves the folder you drag.
- Gift pages keep the navigation bar and show the Star for a gift of Stars.
- Decoded pictures stay under 16 MB on 32-bit devices (32 MB on 64-bit), and the chat applies new messages in batches every 100 ms.

## 1.2 (2) - 2026-11-09

- Official Telegram themes: light and dark, chat themes with their paired wallpapers, patterns, Night Blue and scheduled Auto-Night.
- The composer grows with the text; Return starts a new line. The AI screen can translate, restyle or fix a message before you send it.
- Faster launch: the first screen appears in about a second instead of three to five, with custom emoji already drawn in the chat list.
- The app checks for updates through our bot once a day and shows the official update screen with the changelog.
- A "Share Statistics" switch in Privacy and Security. It sends the app version, iOS, device, tier, jailbreak flag and language; never the account id.
- The blocked list shows real blocked accounts with their avatars; deleted accounts are left out.
- An empty Downloads screen now says that files downloaded in chats will appear there.

## 1.1 (1) - 2026-11-08

- Telegram for iOS 6 to 12.5: phone, code, password and QR sign-in, three accounts, and a Telegram-shaped Settings.
- Chats, groups, channels and forums with replies, forwards, edits, pins, reactions, folders, archive, scheduled messages and secret chats.
- Photos, videos, GIFs, documents, voice messages, round video, stickers and custom emoji, with downloads and saving to the camera roll.
- Stories, profiles, contacts, 1:1 calls, notifications, privacy controls, passcode lock and two-step verification.
- Search in a chat and across the app, with text from the official Telegram language packs.
- Release builds for 32-bit and 64-bit devices, with checksums for every download.

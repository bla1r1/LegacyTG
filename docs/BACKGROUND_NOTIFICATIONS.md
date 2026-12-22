# Background Notifications & Keep-Alive Architecture

## Prior Art & Credit
The background keep-alive technique used here is based on [Exteria](https://github.com/sqmrak/exteria.git) by sqmrak. Exteria demonstrated that playing an in-memory silent PCM audio loop with `AVAudioSessionCategoryPlayback` and `AVAudioSessionCategoryOptionMixWithOthers` keeps an iOS 6 process alive indefinitely in the background without user-audible sound or interruption to other media apps.

## Problem Statement
Standard Telegram push notifications rely on Apple Push Notification service (APNs). On iOS 6.0–12.5.7 devices, APNs is unviable for sideloaded or custom builds without Apple Developer team certificates, and Apple APNs TLS protocols on iOS 6 suffer from outdated cipher suites. When an app is suspended, iOS freezes TCP sockets, causing TDLib to disconnect within 10–30 s.

## Architecture

### 1. Keep-Alive (`TGBackgroundKeeper`)
- Plays a 1 s 8 kHz mono 16-bit PCM silent WAV from memory via `AVAudioPlayer`.
- Session category: `AVAudioSessionCategoryPlayback`.
- Category option: `AVAudioSessionCategoryOptionMixWithOthers` (does not interrupt iPod music or video playback in other apps).
- Number of loops: `-1` (infinite).
- TDLib stays open only while the loop or a call really plays. When the loop does not start, or a phone call or alarm interrupts it, TDLib is closed under a background task (a suspended app holding `db.sqlite` is killed with `0xdead10cc`) and started again when the loop resumes or the app comes back.
- Power impact: `mediaserverd` consumes ~4.9 MB RSS and minimal CPU cycles (~0.1%) processing empty PCM frames.

### 2. Network & Event Pipeline
- With the process kept alive in the background, TDLib's receive thread (`tg.receive`) stays parked in `td_json_client_receive`.
- When a new message arrives over the open TCP socket:
  1. TDLib receives `updateNewMessage`.
  2. `TGClient` checks:
     - Message is incoming (`!is_outgoing`).
     - Chat is not muted (`[self isChatMuted:chatId]`).
     - Message date is within 15 s clock skew margin of `readyAt`.
  3. `TGClient` posts `TGInAppNotificationReceivedNotification`.
  4. `AppDelegate` checks `applicationState != UIApplicationStateActive`.
  5. Schedules a `UILocalNotification`:
     - `alertBody = "Sender: Message text"`.
     - `alertAction = "Open"`.
     - `soundName = UILocalNotificationDefaultSoundName`.
     - `userInfo = @{ @"chatId" : ... }`.

### 3. iOS 5/6 SpringBoard & BulletinBoard Integration
On iOS 6 SpringBoard stores the notifications of an app in `/Applications` (the Cydia package) and never shows them. `-[SBPushStore allLocalNotificationEnabledBundleIDs]` gives BulletinBoard only apps that are not system ones or carry `SBInternalAppTag`. The tag is not used: without `SBShowInternalApps = true` in the SpringBoard preferences it also hides the icon. The tweak (section 4) adds the app to that list instead, so the package needs it for banners; an IPA install is not a system app and does not.

To show, the app also needs its BulletinBoard records, which SpringBoard writes itself:
- BulletinBoard records (`/var/mobile/Library/BulletinBoard/SectionInfo.plist` and `SectionOrder.plist`):
   - Section ID `org.legacy.itg` registered with `alertType = 1` (banner), `showsInLockScreen = 1`, `showsInNotificationCenter = 1`.

### 4. SpringBoard tweak (`extras/tweak`)
On a jailbroken phone the tweak replaces the silent loop. It holds a process assertion on the app, starts it again when it is gone, and draws incoming calls over the lock screen and other apps. While `TGTweakHoldsApp()` is true `TGKeepAliveOrPause` starts no audio and TDLib stays open. If the tweak does not show a call within 1.5 s, the app posts the notification as before. The protocol is `src/Core/Platform/TGTweakProtocol.h`; build, use and limits are in `extras/tweak/README.md`.

### 5. Memory Footprint & Jetsam Defense
256 MB devices (iPod touch 4th gen, iPhone 3GS/4 — Vintage tier) have strict kernel Jetsam limits: ~40–45 MB dirty limit in background.
To ensure the app survives in background indefinitely:
- **Vintage tier cache ceilings**:
  - `TGPeerStore._photos`: 30 (down from 120).
  - `TGChatListStore._previewImages`: 20 (down from 80).
  - `TGChatViewLayout.layoutCache`: 80 (down from 500).
  - `TGChatViewLayout.senderAvatars`: 24 (down from 120).
- **Background purging**:
  - Upon `applicationDidEnterBackground:`, `TGRecursivePurgeVC` walks view controllers and calls `clearMemoryCaches`.
  - `TGMediaStore` clears image buffer caches.
  - `malloc_zone_pressure_relief(zone, 0)` returns unmapped pages to the kernel.
- **Memory warning handler**:
  - `AppDelegate.applicationDidReceiveMemoryWarning:` triggers `purgeMemoryCaches` to drop caches before Jetsam SIGKILL.

### 6. Verified Hardware Metrics (iPod touch 4, iOS 6.1.6)
- Launch (3 s): 36.4 MB Task / 30.0 MB Dirty (reduced from 59.9 MB Task / 45.7 MB Dirty).
- Foreground settled (9 s): 40.5 MB Task / 33.8 MB Dirty.
- Background idle (audio keep-alive active): 40.1 MB Task / 33.3 MB Dirty.
- Large heap blocks (>= 64 KB): 9.9 MB total.

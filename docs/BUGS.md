# Closed bugs

The queue is empty. Every entry below is fixed; the closing commit or test is in
the last column. B22–B25 were never filed. The full root-cause notes are in git
history at `cf71bc9`.

| # | Symptom | Area | Fix | Check |
|---|---|---|---|---|
| B1 | Media grid became the stories grid | media, profile | Shared grid keyed only to `kind == "stories"`; separate cache and invalidation (`4797b90`, `31d403f`, `f0ddf51`) | Device |
| B2 | Avatars and thumbnails took >30 s | files | `downloadFile:` ignored `updateFile`; progress now handled, watchdog fixed (`4797b90`) | Device |
| B3 | Folders crashed the app | chat-list | `formattedText` dict read as a title; type-safe parse, `TGPopupMenu` (`25c97cf`, `b3dcc8d`) | Device |
| B4 | Network state said "long time ago" | chat-list | No "yesterday" case; formatter and `connectionState` reader (`e940635`) | Device |
| B5 | Gifts drawn as text, no icons | profile | `TGFlattenGift` + `TGGiftGlyph`, files downloaded (`c4fbf05`) | Device |
| B6 | A chat opened from Contacts had no avatar | contacts | `privateChatWithUser` now feeds the returned chat through `mergeChat` (`082cc56`) | Device |
| B7 | iOS 6.1.6 crashed while scrolling audio cells | core | Attribute-taking `NSString` APIs die on 6.1.6; all call sites go through `TGTextDraw` gated on `NSFoundationVersionNumber` | Device: audio cell still to confirm |
| B8 | Email step never left the phone screen | login | `handleAuthState` returned early on `WaitEmailAddress` / `WaitEmailCode`; test `testAuth_EmailStatesReachTheScreen` | No account on the bench |
| B9 | Unpin / Unmute / Unarchive opened delete | chat-list | `hasSuffix:@"Pin"` was case-sensitive; case-blind match | UIKit, pinned chat missing |
| B10 | Photos went blank after scrolling away and back | chat, media | An LRU-evicted id stayed in `imagesRequested`; id cleared on load | Needs >12 photos |
| B11 | iOS 6 aborted on any snackbar, menu or profile | core | `UIImageView setTintColor:` is iOS 7; `TGIcons tintImageView:` fills the glyph on 6 | 6.1.6 verified |
| B12 | QR login crashed on iOS 6 | login | `inputCorrectionLevel` is not on iOS 6's `CIQRCodeGenerator`; only listed keys are set | 6.1.6 verified |
| B13 | Backgrounding killed the app (`0xdead10cc`) | core | `pauseForBackground:` sends `close` under a background task, `resumeFromBackground` starts a new client; `testBackground_ClosesTDLibWithoutSigningOutTheScreens` | iPod verified |
| B14 | Entering a chat killed iOS 6 (`initWithBase64EncodedString`) | core | `TGBase64` gates both spellings on `instancesRespondToSelector:`; `testBase64Decode_RoundTripsBothPaths` | Device verified |
| B15 | Decode burst `SIGSEGV 0x0` in list and profile | core | One gated pooled decode entry (`TGIconsDecodeGate`), `TGDECODE_MAX_PIXEL` 1024 on 256 MB | 4S verified |
| B16 | Round video recorder threw on iPod touch 4 | media | `videoMirrored` over `automaticallyAdjustsVideoMirroring`; lint rule 24 | iPod verified |
| B17 | Round video recorded nothing (`-11803`) | media | `startRunning` on a dispatch queue; lint rule 25 | iPod verified |
| B18 | Blue "name · Ringing" wall after a call | calls | `TGCallMiniBar` gave its window a root view controller; window now has no root VC | iPod verified |
| B19 | Send on a round video did nothing | media | Duration left out the running file; completion ran on the export thread | iPod verified; delivery unconfirmed |
| B20 | QR login or phone send overflowed the stack | login | `setBusy:` assigned `self.busy` and recursed; lint rule 26 | iPod verified |
| B21 | Receive thread took 10% of the A4 while idle | core | Single-threaded `ClientManager` ignored the receive timeout; waits up to 20 ms on a semaphore; `testIdleLoopDoesNotSpin` | Host |
| B26 | Profile message count and date jump came back empty | profile, chat | `messageTopicMain` / `messageTopicMessageThread` are not in `td_api.tl`; fixed topic types | Host |
| B27 | Nobody's emoji status showed | profile | Id is one level down under `type`; gift uses `model_custom_emoji_id` | Device |
| B28 | Jump to a message outside the loaded window missed | chat | `historyForChat:aroundMessageId:` with offset `-limit/2`, no bottom pin on targeted open, album members matched | Device |
| B29 | Current clips opened black on the iPod | media | H.264 High at 60 fps; `TGSoftVideoPlayer` over FFmpeg on Vintage, 480x480 | iPod verified |
| B30 | Some voice notes failed with `op_open_file: -132` | media | MP3/M4A posted as voice; `OP_ENOTFORMAT` falls back to `AVAudioPlayer` | No host test |
| B31 | Profile photo dropped back to initials | profile | Header was rebuilt and photo decoded on every answer; decoded photo kept, file asked once | No host test |
| B32 | My Profile listed Saved Messages content | profile | Own user id is also the Saved Messages chat; tabs are gated | No host test |
| B33 | A channel not joined said "last seen recently" and offered Mute | chat-list, channels | `chatKindForChat:` from `getChat` and the group record; Join sends `joinChat` only when pressed | Device |
| B34 | `TGCallTests` died at `key + 88` now and then | calls | `TGCallReflector stop` returned while the reader was in `onPacket`; it now joins the reader | 30 of 30 clean |
| B35 | Media came first on every profile | profile | `profileTabPosts` read as Media; `TGProfileTabKinds` order fixed | Device |
| B36 | A fresh release install opened on an empty "Chats / Loading..." list instead of login | login | `WaitPhoneNumber` kept the dev showcase's chat list with no `TG_DEV` guard and sent the step to a nil login screen; `TGAuthScreenForState` puts login up first; `TGAuthRouteTests` | Seen in the iPhone 4 6.1.3 emulator; fix not yet on a device |
| B37 | `securityd: SecItemCopyMatching: missing entitlement` on 1.3; the database key and passcode were never stored on a jailbroken install | build | `make ipa` re-signed the lipo'd binary with a bare `codesign`, `ipa-arm64` never had entitlements, and `2>/dev/null \|\| true` hid it; both now `ldid -S` the `.xcent` and fail loudly | `check_release.sh` reads every slice of every IPA: fails on 1.3, passes now; not yet on a device |
| B38 | The phone step left Country and the code empty when signed out | login | Both guesses went through `getCountry`, which TDLib answers with 401 before authorization (not on its pre-authentication list); `countryForCode:` looks the code up in `getCountries`; `testCountryForCode_AsksTheListTDLibAnswersBeforeSignIn` | Seen in the iPhone 4 6.1.3 emulator; not yet on a device |
| B39 | The QR login step offered "QR Code" to paste a link; it always answered 401 | login | That is `confirmQrCodeAuthentication`, the signed-in device's half, which TDLib refuses before sign-in; the row and the unreachable web-token handler are gone. `scripts/lint_preauth.sh` (in `make test`) follows every login call into the stores and fails on a request off TDLib's pre-authentication lists: it flags B38's `getCountry` and this one on the old trees | Lint; not yet on a device |
| B40 | Login spun forever after Continue, with no error | login, client | `TGUpdateHandlers+Misc` ended its switch with `default: return YES` (refactor `c3d2ba75`, 11 November), claiming every unknown type, `error` included; the error branch and `onError` never ran, so no alert and no end to the spinner. Unknown types now fall through. A failed request with a completion now logs its type and message, and the phone hand-off logs whether it was sent. `testLoginStepError_ReachesOnError` | iPhone 4 6.1.3 emulator: the alert now says `API_ID_INVALID` |
| B41 | A server naming its file `..` made the browser's download delete Documents | browser | The name went into `removeItemAtPath:` unchecked; `TGSafeDownloadName`; `testDownloadNameCannotLeaveTheFolder` | Host test |
| B42 | A web page could crash the app: a long `a+b+c…` or `f()()…` chain, or 250 nested arrows, overflowed the stack of the JS rewriter | browser | The tree is at most 1000 deep and the rewriter has its own 2 MB stack; deeper scripts load untouched; `testWebCompatJSLongChainsFitAWorkerStack` | Host test |
| B43 | A page with many files froze the app | browser | Each waiting request blocked a GCD thread, 64 took them all; they wait in an `NSOperationQueue` of 6; `testManyRequestsLeaveWorkerThreadsFree` | Host test |
| B44 | `0xdead10cc` with Background Connection on (B13 again) | core | TDLib stayed open when the silent loop did not start or a phone call cut it; it now closes, and reopens when the loop is back; `testInterruptionReportsTheLossAndTheReturn` | Device: a phone call to confirm |
| B45 | Story Notifications crashed with an exception that is not muted | stories | `nil` in a dictionary literal; `testStoryException_UnmutedChatHasARowWithoutDetail` | Host test |
| B46 | Forward kept every chat's and contact's picture in memory while open | chat | Rows ask `TGPeerStore`'s bounded cache when drawn; a memory warning empties it | No host test: UIKit |
| B47 | Crash when a screen is opened while another modal is still closing, e.g. the browser on a heavy page | all modals | iOS 6 throws "a transition is already in progress"; `TGPresent` waits for the running transition, up to 5 s, and drops a second tap on the same screen | Device, iPod touch 4: 3 crashes before, none in 126 open/close rounds after. No host test: UIKit transitions |
| B48 | Segmentation fault when the browser closes while a page loads | browser | `TGWebTLSProtocol` called its client from a worker thread, also after WebKit had freed it; every call now goes to the thread that started the load and is dropped after `stopLoading`; `testClientHearsOnTheThreadThatStartedTheLoad` | Host test; iPod touch 4: none in 84 open/close rounds |
| B49 | Race at the end of a group call | calls | The audio and video threads read `ice`, `dtls`, `videoEngine` and the server's parameters through nonatomic getters while `-stop` cleared them on main, so they could message a freed object; the shared references are atomic now, in one-to-one calls too; `testReferencesSharedWithTheAudioThreadAreAtomic` | Host test. Found by reading, no report with this stack |
| B50 | Abort in libtdjson while the system closes the app (13 Dec, 09:51) | core | `exit()` destroyed TDLib's later statics before our `atexit` handler stopped its thread. `applicationWillTerminate:` now stops the thread and ends the process first | No host test: process teardown |
| B51 | Lists and fields calling a screen that is gone | iOS 6-8, 24 classes | `delegate` and `dataSource` are not weak before iOS 9 and were never cleared; each owner clears them in `dealloc`. `lint_ios6.sh` fails on a new one, and on a class with two `dealloc`s, where only one runs | Lint: 30 places before, none after |

Suggested order when something regresses: `TGClient+Files.m` (B1+B2), status
formatter (B4), tab kinds (B1 UI), gifts flatten (B5), contacts `getChat` on open
(B6), then folder parsing (B3).

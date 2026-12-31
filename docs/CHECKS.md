# Device checks

A feature is **done** when its behaviour matches the official Telegram clients,
not because the button exists. Each row says what to tap, what should be on
screen, how long to wait and what to find in the log (`scripts/devrun.sh`).
Process: [CONTRIBUTING.md](CONTRIBUTING.md). Closed bugs: [BUGS.md](BUGS.md).

Token sizes and colours are checked by `scripts/lint_tokens.sh`, not by a row here. Who builds controls and how things open (modals, bar buttons, alerts) is checked by `scripts/lint_controls.sh` and `scripts/lint_presentation.sh` against `scripts/ui_ownership.txt`.

---

## Hot zones

Zones that were fixed more than once. Column format: check — device test — host test.

### Chat rendering

| Check | Device | Host |
|---|---|---|
| Long word (URL, hashtag) wraps instead of overflowing the bubble on 320 pt | Chat with 40+ char URL: wraps, background within screen, not clipped | Geometry test in `TGMessageLayout.m`: 60-char URL in 280 pt bubble ≠ one line |
| Cell height matches text height, including caption under album | Album with long caption: not cut, gap ≤ 4 pt | `TGMessageLayout.m` fixture: measured height = computed height ± 1 pt |
| Typing indicator touches only header subtitle, never the feed | Second account types: scroll position doesn't jump, last cell stays | Idempotence: same layout twice → same height |
| Reply strip stays visible; tap scrolls to quote and flashes it | Tap reply strip: feed scrolls, flashes, no artefacts on neighbours | Snapshot reply-strip attrs after `updateNewMessage`: attrs survive |
| Sender name colour is pinned to the sender, not random | 3+ member group, two senders in a row: second name doesn't stick to first bubble; colours repeat between runs | senderId → colour mapping in `TGIcons+Avatars.m`: stable across runs |
| Edited/ticks never overlap last text line | 4S photo proof: Edited/timestamp never overlaps at any message length | Layout: text width + label width ≤ bubble width |
| An edited bubble reads "12:29 edited", not "edited 12:29" | Edit a sent message in a private chat: the corner says the clock first and "edited" after it; short and long messages keep the line inside the bubble | `TGMessageLayoutTests.testMessageStamp_EditedComesAfterTheClock`, `testMessageStamp_ClockIsTheLocalHourAndMinute` |
| The pinned strip names itself with a pin and the words | Pin a message, leave and reopen the chat: the strip under the bar has the pin mark, "Pinned message" and the text; hold it to Unpin All | No host test: UIKit strip; the unpin path is `pinnedBannerHeld:` |
| The unread divider says "Unread messages" | Open a chat with unread messages from the list: the divider above the first unread reads "Unread messages" in sentence case | No host test: separator row is built in `messagesWithSeparators:` |
| Attach sheet choices carry the mark for their kind | Tap Attach: Photo or Video, Location and Contact each carry a leading glyph; tapping any still opens the same picker | No host test: asset strip and sheet are UIKit; actions are unchanged |
| Flags the system face lacks draw in every label on iOS 6 | iOS 6's Apple Color Emoji has ten flags and draws the rest as two boxed letters ([I][Q] for Iraq in a chat list preview); only message bubbles used the bundled OpenMoji. Every UILabel's text goes through `tg_setText` (TGLocalizationUIKit): one pass over the UTF-16 units finds regional-indicator pairs, `TGAppleEmojiHasFlag` asks once per pair whether Apple's face joins it, and a label with a missing flag gets the flag in OpenMoji at 85% of the text size. iOS 6 UIKit drew such mixed text wrong (one line, unjoined letters; with word wrap stretched gaps and dropped characters), so the label is switched to `TGFlagLabel`, which draws through `TGTextRenderDrawLabel` (CoreText, the label's own line pitch, ellipsis on the last line) and measures the same way; it goes back to UILabel with the next text without a flag. Checked on the iPod touch 4 chat list by screenshot, 18 November 2026 | `TGMessageLayoutTests.testFlags_OnlyTheOnesTheSystemCannotDrawAreFound`; the label switch is UIKit, screenshots only |
| Warm chat scroll on the iPod touch 4 stays near 25% dropped frames | `scripts/bench.sh --prof --udid <iPod>`, 18 November 2026: warm chat scroll 23% dropped, worst frame 144 ms (49% and 972 ms before). Fixed: TGLocalized remembered misses (every UILabel text, 3-5% of main); TGPerfReport logs from a ring at BACKGROUND instead of NSLog on main (1.8%); row heights cached against the message array and the layout cache generation (heightForRow 6% to 1%); sticker builds and loops on two serial queues at LOW and BACKGROUND on one core (ten parallel builds took 2-3 s each against the scroll); skeuomorphic button images cached (5% of the chat list); the chat list and contacts no longer rebuild rows off screen. A page of history is measured on a serial LOW queue before the table reloads (`TGMeasureMessageTexts`, 100-300 ms that left the main thread); custom emoji texts too, off main with the empty stand-in picture. Rows rebuilt for what arrives on its own (a picture, a sticker, a read mark, an edit's full re-read) wait for the table to stand still, checked twice 0.1 s apart so a stalled frame mid-scroll does not pass for a stop; each one had reloaded every visible row mid-scroll. Custom emoji pictures load and decode on one serial BACKGROUND queue and announce themselves once per 0.1 s; a dev NSLog per emoji batch cost 8% of main. Reaction chips are reused, the message body's attributed text is kept in its layout, and a sticker's loop is not rastered while a single core scrolls. First scroll after opening a chat: 88-94% dropped before, 49% (no sampler) and 49-61% with `--prof` after; the warm scroll 19-27%. On iOS 6 a bubble's body is now a picture drawn by `TGTextRender` (CoreText, C++): `TGRenderedLabel` takes it from a byte-bounded LRU (4 MB on 256 MB devices, 8 MB above) or draws it with the same engine, and the rows four either side of the one coming into view are drawn ahead on a serial LOW queue with their custom emoji rects; link hit tests use the same layout. Warm scroll 13-19% dropped, p95 frame 34-43 ms (was 19-27%, 54-85 ms); first scroll 38-47% without the sampler. The task's resident memory during the scroll read 76-95 MB against 61-78 MB before; the spread between runs is as large as the change. Row layouts of a history page are worked out on a background queue before the table reloads (inputs gathered on main; the shared clock formatter is locked), and the reaction chips of a row are one picture on one layer with a tap that finds the chip by its frame: a text row went from 24-30 layers (15-24 shown) to 8-11 (7-9 shown). First scroll 30-44% dropped, main thread 2.1-2.3 s of an 8 s run (3.3-3.8 s of 9.5 s before); warm 12-21%. Custom emoji stills on iOS 6 stay views over the text: on the iPod they animate, and a still drawn into the text would sit under the animation. A custom emoji picture is decoded once per size: TDLib's answer to the launch batch had decoded every WebP again and re-encoded its saved PNG while the saved picture was still decoding (60-70 files rewritten per launch); first scroll 27-38% against 33-48% for the build before it, run alternately on the iPod. The saved custom emoji paths are read off the main thread: the plist parse sat inside the chat's first cellForRow, 92 ms of one 458 ms frame; first scroll 25-38% against 38-46%, worst frame 592-930 ms against 843-1013 ms. While the chat table moves, the text render queue and the custom emoji decode queue are suspended and resume 0.25 s after it stands still (`TGTextRenderHold`, `setDecodesHeld:`): drawing ahead held CoreGraphics' glyph lock the main thread's own text waited on (167 ms of a first scroll) and took the core from the frames it drew for; a row that comes in meanwhile draws its body on main as before, and an emoji not yet decoded lands when the table stops. First scroll 32.3% against 38.0% over 12 alternating pairs (better in 8), second scroll 16.2% against 15.4%. Against the 18 November evening build, 16 alternating pairs: first scroll 36.1% against 38.2% dropped (median 33.5% against 38.5%), second scroll 16.0% both. 19 November, after a run of mixed chats (round video, stickers, media) showed parking itself at ~26% of main: hidden subviews are no longer taken out of the tree and put back on every reuse (`parkHiddenViews` / `unparkViews` removed); backboardd walks the hidden layers again (+0.5-0.7 s of 8) but the main thread saves ~0.8 s, first scroll of that chat 38% against 60.5%, second 24% against 33% over 4 pairs. Vintage shows still stickers and no wallpaper (`canPlayAnimatedStickers`, `canShowWallpaper`): with both switches on, the first scroll went from 42% to 28%, the second from 26% to 21%. On the Pavel Durov channel against the 19 November 04:00 build: first scroll 16.8% against 24.3% dropped, second 10.3% against 12.5%, worst frame ~140 ms against 520-630 ms (4 pairs). A text row's time, eye and ticks drawn as one picture made no difference (18% both) and was not kept. Later on 19 November the views a cell builds stay out of the tree while hidden and come back at their depth when shown (`settleHiddenViews`), moving only what changed, and bubbles are pooled by what they show (text, media, audio, sticker or round, card; `TGBubbleReuseIdentifier`): on the mixed chat the first scroll went from 29.3% to 21% dropped, the second from 21% to 16.7%, backboardd -0.3 s and main -0.2 s of 8; on the Pavel Durov channel 16.3% to 14.3% and 9.7% to 9% (3 pairs each); 30 open-scroll-leave loops without a crash. With the saved first page (`TGChatPageCache`) and TDLib's page switched in only while the table stands still: Pavel Durov channel first scroll 10.7% against 14.7% dropped, second 7% against 8.7%, worst frame ~100 ms (3 pairs). Still open: backboardd ~2.4-3 s of the 8; the first scroll's first second is the chat's first build (history arrives 3.4-3.7 s after the tap, TDLib's first getChatHistory answers one message in 1.5 s); a body taller than `TGMetricTextHoldMaxHeight` (480 pt) is drawn on its own queue that the scroll hold leaves running, after a 1050 pt post drawn on main took one 2.3 s frame | `TGLocalizationTests.testRememberedMissTranslatesOnceThePackHasTheString`, `TGMessageLayoutTests.testLayoutCacheGeneration_MovesOnlyWhenALayoutChanges`, `TGMessageRowLayoutTests.testTextsToMeasure_CopiesEveryText`, `testMeasureOffMain_GivesTheSizeTheRowLayoutReads`, `testCustomEmojiOffMain_SameSizeAsOnMain`, `TGScreenLogicTests.testStillCheck_ALateSecondLookDoesNotConfirm`, `testEmojiRedraw_WaitsForTheTableToStandStill`, `TGCustomEmojiStoreTests.testSavedPicture_ArrivesLaterNotInTheCall`, `testLoadedBurst_IsOneNotification`, `testSavedPictureDecoding_IsNotDecodedAgainFromTheSource`, `testSavedPaths_LoadOffTheCallingThread`, `testHeldDecodes_LandAfterRelease`, `TGTextRenderTests.testHold_DrawsNothingUntilLetGo`, `testHold_LetsATallBodyThrough`, `TGSettingsPageModelsTests.testPowerSaving_VintageKeepsOnlyTheSwitchesItHonours`, `TGMessageCellFactoryTests.testBubblePool_ByWhatTheRowShows`; `TGMessageRowLayoutTests.testRowLayout_OffMainMatchesMainUnderContention`, `TGTextRenderTests` (picture size, run colours, plates, underline, hit test, attachments left to the label, LRU bytes, prefetch off main with emoji rects); reaction chip reuse, the kept body text, the held sticker loops and TGRenderedLabel itself are UIKit, bench and screenshots only; the queues, image cache and off-screen reloads are GCD and UIKit, bench only |
| A closed screen leaves nothing in memory | `scripts/leaks.sh` (dev build, about 50 min; device only, it counts live UIKit objects), 17 December 2026 on the iPod touch 4: 22 cases, 30 openings each, no screen left alive and the malloc heap up by 0.2 MB at most. `live-location` and `story` were added on 27 December 2026: 10 openings each on the iPod touch 4, none left alive, heap up by 0.02 MB at most; on the emulator the build before B121 and B122 kept all 4 of 4 |
| Screens stay well under the 108 MB iOS killed us at on the iPod touch 4 | `scripts/leaks.sh --peak` (25 cases, about 14 min, a fresh launch each), 17 December 2026: highest 69 MB, a scrolled group (78 before B52 and B53); a scrolled channel 60 MB (84 before). Channel, scroll and emoji panel in one run: 69 MB against 96 |
| A big group scrolls without freezing on the iPod touch 4 | `itglegacy://bench/scroll/8` three times in a public group after a fresh launch, five runs of each build in turn, 17 December 2026: 25, 42 and 48 fps (7, 39 and 43 before B54 and B55), longest frame 1.2 s (3.3 s before) |
| The first scroll after launch does not freeze on the iPod touch 4 | `scripts/bench.sh --swap --only chat --prof` (`CHAT=1`, `CHAT=2` for the big groups), 17 December 2026: the sticker chat 57 fps, longest frame 137 ms (37-46 fps and 1.7-2.6 s before B59); the groups 46-55 fps on the first pass, 55-57 on the second, longest frame 130-690 ms. With `--prof` the report also lists what other threads ran while main stood still |
| The app does not stand still between taps on the iPod touch 4 | `scripts/hangs.sh` (dev build, about 5 min) walks chats, channels, the composer with the emoji panel, and Settings, and lists every stop of the main thread over 100 ms with the code it stood in. 31 December 2026: 31-33 s of 236 (66-70 s before B134). The longest is the launch, 1.1-1.6 s; a stop over 1 s anywhere else is a regression |

### Stickers and GIF panel

| Check | Device | Host |
|---|---|---|
| Panel opens without freeze on A5; switching tabs ≤ 1 s | Tap panel: first stickers ≤ 1 s, tabs respond immediately | Rebuild test in `TGEmojiPanel.m`: 50-sticker fixture fits budget |
| Emoji and stickers are separate feeds | Tap each tab: content switches wholesale; mixed feed = fail | Fixture data → 3 sections; no item in two sections |
| Sticker sends on first tap; long press → favourites | Tap: sends; long press: favourite appears; survives restart | `getSavedAnimations` round-trip: write/read, order stable |
| GIF badge visible before and during playback | Open GIF: muted loop plays, badge visible | State test: playing/paused doesn't affect badge |
| WebP sticker decodes (not black square) | Install a sticker with real WebP: pixels visible | Decode fixture WebP through `UIImage+WebP.m`: non-zero pixels |
| Panel holds on 3.5" and 4" | 5s and 4S: grid holds, tabs not buried under keyboard | Panel metrics vs. two screen widths |
| No installed sticker sets doesn't crash the panel | Offline: recents strip shown, no crash | Fixture: no installed sets → recents shown |

### Emoji, reactions and topic badges

| Check | Device | Host |
|---|---|---|
| Emoji strip is Telegram's categories, with the built-in set as the offline fallback | Open Emoji: strip names and icons match Telegram; cut the network and reopen: built-in strip still draws, no empty tabs | `TGClientEmojiReactionsTests.testEmojiCategories_AsksForTheDefaultsAndReadsTheSource`; premium rows carry no list and are dropped |
| The magnifier searches and suggests in two sections | Emoji → magnifier → "cat": Results fills within 1 s and Suggested sits above it; a repeated glyph appears once; log shows one `searchEmojis` and one `getKeywordEmojis` | `testSearchEmojis_…DropsDuplicateGlyphs`, `testKeywordEmojis_IsTheSuggestedRow` |
| Held emoji card plays the animation and shows the reaction title | Hold 😀 → Animated Preview: plays or says there is none; Reaction Info: title and Available/Not available appear in ≤ 1 s | `testAnimatedEmoji_ReadsTheStickerAndSound`, `testEmojiReaction_ReadsTheTitleAndTheAnimation` |
| Custom reaction animation and the suggestion link are reachable from the same card | Hold an emoji → Custom Reaction Animation plays a TGS; Suggest Replacement Link offers Copy/Open and the copied URL opens the translation platform | `testCustomEmojiReactionAnimations_FlattensTheStickerList`, `testEmojiSuggestionsUrl_IsTheLinksText` |
| Holding a reaction makes it lead the bar, now and after reopening | Hold a message → hold 🔥 in the bar: it jumps to the front, the ring moves with it; reopen the menu: 🔥 still leads; log shows `setDefaultReactionType` | `testSetDefaultReaction_SendsTheEmojiAndLeadsTheBarAtOnce` |
| Notifications page owns reaction settings and the recent list | Settings → Notifications and Sounds → Reactions: the switch flips and survives reopening; Clear Recently Used Reactions empties the bar's recent order after a confirm | `testReactionNotificationSettings_OffKeepsTheSourcesThisScreenDoesNotShow`, `testClearRecentReactions_IsAnswered` |
| A forum topic's unread reactions show, then clear on open | Topics list shows "3 reactions" under the row; open the topic: the badge is gone on return, and the log names `readAllForumTopicReactions` | `testForumTopics_CarryTheUnreadReactionCount`, `testReadAllForumTopicReactions_SendsTheChatAndTopic` |
| A hold lifts the bubble, dims the chat and opens the short menu under it; administrative rows sit under More | Hold any message: the bubble leaves the list and settles at the top of the screen, the chat behind it is dimmed and blurred, the reaction bar floats over the bubble and the card opens below it; Reply, Copy, Edit, Pin, Copy Link, Forward, Delete, Select and the reaction bar are there (the card scrolls when the screen is short); a tap outside puts the bubble back, removes the backdrop and dismisses the menu; More opens Translate, Message Info, Reactions, Report Spam and the rest in a second card | No host test: UIKit lifecycle and CoreImage. Lift/blur in `TGChatViewController+Actions`; anchored card in `TGPopupMenu`; menu rows in `TGChatViewController+Actions`; flatten fields they read are covered below |
| One reactor shows their face; more show emoji and count | In a group, react with one account: the chip under the bubble is that account's round picture plus the emoji. Add a second account's reaction: the chip becomes emoji + 2 | `TGMessageParserTests.testFlatten_ReactionGroupsCarryTheSoleReactorAndTheViewCount`, `testFlatten_CustomReactionKeepsItsIdAndFallsBackToAStar` |
| Tapping a reaction chip opens its reactor list directly | Tap a chip: a pushed screen titled "👍 Reactions" lists picture, name, reaction date/time and the emoji; Back returns to the chat. A custom emoji opens the same list by `custom_emoji_id` | `TGClientMessagesFunctionsTests.testAddedReactions_CarriesTheDateAndMineAndAcceptsACustomType`; list layout is device-only |
| An own post shows "Viewed by N"; opening it lists readers | As a channel/group admin, hold your own post: "Viewed by 3" sits in the first card. Tap it: readers with avatars and dates appear. In a private chat with viewers refused, the same row shows the read date or Telegram's reason | `testViewersAndReadDate_NamesWhoAndWhyNot`, `testViewers_AnErrorAnswerIsNilNotAnEmptyList` |

### Chat list

| Check | Device | Host |
|---|---|---|
| `getChats` doesn't block UI; list never left empty | Cold start: first row ≤ 1 s, first screen ≤ 3 s on 4S; the last painted list appears immediately, then is replaced by the live one when `loadChats` answers | Model test: 200-chat fixture fits budget; `TGChatSnapshotRow` keeps only plist-safe list fields |
| `updateNewMessage` inserts at top; rest not resorted | Receive on second device with list open: row appears on top, no scroll jump | Insertion test: chat becomes first, all other positions unchanged |
| Unread badge matches server; reading clears exactly what was read | Read a chat on second account: badge clears identically on both, never over-clears | Counter model: mark-read decrements by amount read, not to zero |
| Paging down twice never returns a duplicate chat id | Scroll to bottom twice: second page has no already-visible chat id | Dedupe test: same fixture page added twice → no duplicate |
| `updateNewChat`/`updateChatOrder` don't duplicate or drop rows | Second account creates group: one row, correct position | Merge test: repeat event for same chat_id → no second row |
| Preview shows draft, not last message | Leave draft, return to list: preview = draft; clear draft → last message | Preview model: draft overrides and lifts |
| Avatars don't reload on every list open | Open → leave → return: same chat avatars don't blink | Cache: pending/done bookkeeping reduces repeat downloads |
| The list keeps its name and puts the network state on a second line | Airplane mode → open Chats: "Chats" stays, "Waiting for network" sits under it ≤ 1 s; a chosen folder keeps its name; network returns: the line goes and the folder name stays | No host test: navigation-title UIKit lifecycle; the state string itself is `TGNetworkSubtitleForState` |
| A pinned chat with unread messages shows both marks | Pin a chat, receive 2 messages from a second account: the count keeps the right edge and the pin sits immediately left of it on a 320 pt screen; neither covers the preview | `TGChatListRowGeometryTests.testPinnedUnreadRowKeepsBothMarksAndTheyDoNotOverlap` |
| The archive row appears as soon as the archive holds a chat | Archive one chat: it leaves the main list and "Archived Chats · 1 chat" appears under the stories strip ≤ 2 s even with fewer than ten chats; a second archived chat reads "2 chats" | `TGChatListRowGeometryTests.testArchiveSubtitleIsSingularForOneChat`; row visibility is controller state, device-only |
| With folders, the strip's last pill opens the archive | Have one folder and one archived chat: the pill strip ends with "Archived"; tap it: the archive screen pushes; the main list is untouched | No host test: UIKit strip; the pill's tag is outside the folder indexes |
| Swipe offers the same verbs as the hold menu | iOS 8+: swipe a row: Delete, Archive, Mute, Pin and Mark as Read/Unread all present and each acts; iOS 6/7: the hold menu carries the same five | No host test: `UITableViewRowAction` is unavailable before iOS 8, so the hold path is the one those devices run |
| An empty list says what to do next | A fresh account with no chats: "No chats yet" and "Start Messaging" over the empty illustration; the button opens the compose sheet | No host test: empty view is UIKit |
| The header is Telegram's: Edit pill, title with folder chevron, dashed add-story and blue compose | Open Chats: Edit is left, the title has a chevron, the dashed circle opens the story composer and the blue circle opens the compose sheet; tapping the title lists folders and Mark All Read | No host test: UIKit bar; folder choice is the same `runFolderChoice:` the old pill used |
| The search field is a pull-down, not a permanent row | Open Chats: the first paint starts on the stories row with no search field; pull down and the search field appears; release after scrolling and it parks again | No host test: scroll-offset lifecycle |
| My Story is the first stories tile, with the account photo and a plus badge | Open Chats on an account with a profile photo: the first tile is that photo with a blue plus; tap with no active story opens the composer, tap with one opens the viewer, hold opens the stories menu | `testActiveStoryRow_*` covers the data; the tile is UIKit |
| A peer's active story collapses into the title while scrolling | Scroll past the stories row: the first peer with an active story appears as a small round avatar beside "Chats"; tap opens that story; scroll back and the avatar leaves | No host test: `collapsedStoryRow` filters `storyRows` and the title is UIKit |
| Edit selects, moves pins, deletes, archives and mutes chats | Tap Edit: rows gain checkmarks; select two and Delete confirms and removes both; Archive moves them; Mute silences them; drag a pinned chat by its handle to reorder and reopen the list: the order persists (setPinnedChatIds) | No host test: table editing and drag are UIKit; the request is the existing pinned-list call |


### Stories

| Check | Device | Host |
|---|---|---|
| The chat list opens on a stories strip with a ring per unread story | Cold start on a 4S: the strip appears above the first chat in ≤ 3 s; an account with active stories shows its avatar inside an accent ring, a read one shows the separator ring; a chat's photo matches the chat list | `testActiveStoryRow_ReadsTheListAndMarksUnread`, `testActiveStoryRows_SendsLoadThenReadsEachChat` |
| A held story bubble hides or restores that chat's stories | Hold a friend's story bubble: "Hide from Stories Row" moves the chat off the strip in ≤ 2 s; reopen the archive and hold it there: "Move to Main Stories" puts it back | `testSetActiveStoriesList_SendsTheChatAndTheList` |
| Tapping a story opens the viewer and marks it read | Tap the strip: full-screen picture or video, one progress segment per story, tap right moves on, tap left goes back, a hold pauses and release resumes, the close cross returns to the list; log shows `openStory` on entry and `closeStory` on every move | `testOpenStory_SendsBothIds`, `testCloseStory_SendsBothIds` |
| The reaction rail sends and clears the chosen emoji | Open a story: the rail fills from `getStoryAvailableReactions`; tap ❤️ and reopen: it is marked chosen; tap it again: the reaction is removed; a live story puts 1★ pending and commits after two seconds | `testAvailableStoryReactions_SendsTheRowSizeAndReadsTheEmojis`, `testSetStoryReaction_SendsTheEmoji`, `testSetStoryReaction_NilRemovesItWithANull` |
| Add Story posts a photo or video with caption, privacy and period | Strip → Add Story: pick a picture, type a caption, choose Close Friends and 48 hours, Post: the row rejoins the strip in ≤ 30 s and the story shows the caption; log names `canPostStory` then `postStory` with `active_period` 172800 | `testCanPostStory_ReadsTheOkAndTheRefusal`, `testPostStory_SendsTheContentPrivacyAndPeriod`, `testPostStory_AnEmptyPathSendsNothing` |
| The own-story menu edits, covers, deletes, keeps on the profile and sets privacy | Open your story → More: Edit Caption changes the line on screen; Change Cover Frame reports Telegram's answer; Remove from Profile makes it private; Story Privacy sends the chosen users; Delete removes the story and the viewer moves on | `testEditStory_KeepsContentWhenOnlyTheCaptionChanges`, `testEditStoryCover_SendsTheTimestamp`, `testToggleStoryPostedToChatPage_SendsTheFlag`, `testSetStoryPrivacySettings_SendsTheSelectedUsers`, `testDeleteStory_SendsBothIds` |
| The album manager creates, renames, orders, fills and empties an album | Stories → Story Albums: + creates "Trip"; drag the second above the first and reopen: order holds; open Trip → Add puts an archived story in it; swipe removes it; More → Rename and Delete report Telegram's answers | `testCreateStoryAlbum_SendsTheNameAndStories`, `testSetStoryAlbumName_ReadsTheChangedAlbum`, `testReorderStoryAlbums_SendsTheWholeOrder`, `testStoriesInAlbum_FlattensTheStories`, `testAddStoriesToAlbum_SendsTheIds`, `testRemoveStoriesFromAlbum_SendsTheIds`, `testReorderStoriesInAlbum_SendsTheOrder`, `testDeleteStoryAlbum_SendsTheAlbumAndChat` |
| Story Info lists interactions, forwards and both graphs, and reports | Own story → More → Story Info: Load Interactions names viewers and reactions, Load Public Forwards names reposts, Load Statistics draws the points as bars; Report asks Telegram's options, then the note, and shows the result | `testStoryInteractions_SendsTheFiltersAndRows`, `testChatStoryInteractions_SendsANullReactionForAll`, `testStoryPublicForwards_ReadsMessagesAndReposts`, `testStoryStatistics_FlattensTheGraphPoints`, `testReportStory_FirstAnswerIsTheOptionList`, `testReportStory_ChosenOptionAndTextReachTheServer` |
| Settings → Stories lists the chats with their own story notifications | Settings → Stories: each row matches the official client's story switch and mute time; Refresh re-reads in ≤ 2 s; a row opens that chat | `testStoryNotificationExceptions_ReadsEachChat` |
| The archive lists every posted story and pages | Stories → Story Archive: the newest stories appear with thumbnails and view counts; Load More extends the list; a row opens the viewer | `testArchivedStoryIds_SendsThePagingAndReturnsIds` |
| Stealth mode sends the request and shows the server's answer | Stories → Activate Stealth Mode → Activate: a Premium account reports active; a free account shows Telegram's refusal sentence, not a generic failure | `testActivateStealthMode_SendsAndKeepsTheServerWord` |
| Public discovery searches by tag, location and venue and opens the result | Search "#kyiv" → Public Stories → Search Public Stories: results list; the location sheet takes city or country/city and shows found stories; a venue provider and id do the same; a result opens the viewer | `testSearchPublicStoriesByTag_SendsTheTagOffsetAndLimit`, `testSearchPublicStoriesByLocation_SendsTheAddressFields`, `testSearchPublicStoriesByVenue_SendsProviderAndId` |
| A live story starts, shows its RTMP address, streamer, senders, donors and reactions | Stories → Start Live Story → RTMP stream: the story id and group call appear, Get RTMP URL fills the address and key and copies them, Replace asks first, Join returns the payload; Streamer, Message Senders and Top Donors fill in place; Add 1★ then Commit/Cancel report Telegram's answer | `testStartLiveStory_SendsTheShapeAndReadsTheGroupCall`, `testJoinLiveStory_SendsTheCallAndReturnsThePayload`, `testLiveStoryRtmpUrl_ReadsUrlAndKey`, `testReplaceLiveStoryRtmpUrl_IsItsOwnRequest`, `testLiveStoryStreamer_FlattensTheParticipant`, `testLiveStoryMessageSenders_FlattenPremiumAndSender`, `testSetLiveStoryMessageSender_BuildsTheSenderObject`, `testLiveStoryTopDonors_ReadsTheTotalAndRows`, `testPendingLiveStoryReactions_SendAddCommitAndRemove` |
| Business story actions show a user account Telegram's refusal | Own story → More → Edit as Business Story / Delete as Business Story on a user account: the sheet says Telegram refuses it; the same rows on a business-capable account send the business request | `testDeleteBusinessStory_IsTheBusinessRequest`, `testEditBusinessStory_SendsTheBusinessRequest` |

### Group calls and video chats

| Check | Device | Host |
|---|---|---|
| Group Settings opens the call and the video-chat setup | Group profile → More → Group Settings → Calls: Group Call opens the call screen with the chat's real `video_chat` id, and Video Chat opens setup. A chat with no video chat shows "No video chat in this chat yet" and Create, not an invented call | `testGetGroupCall_FlattensTheRecordAndKeepsASnapshot` |
| A video chat is created and scheduled with Telegram's own window | Video Chat → Create Video Chat → "Video chat, in 1 hour": the call id appears in ≤ 3 s and the call screen opens; a start date under 10 seconds is refused on screen before a request goes out | `testCreateVideoChat_SendsTheChatTitleDateAndRtmp`, `testCreateVideoChat_RejectsAScheduleOutsideTelegramWindow` |
| Join, leave and end each send their request and redraw | Call screen → Join Call: the status says joined and the participant count fills; Leave Call clears it; End Call asks first and then shows the ended state; log names `joinVideoChat`/`joinGroupCall`, `leaveGroupCall`, `endGroupCall` | `testJoinVideoChat_SendsTheParticipantAndReturnsThePayload`, `testJoinGroupCall_SendsInputAndParametersAndReadsInfo`, `testLeaveAndEndGroupCall_SendTheCallId` |
| The participant list shows avatars, speaking, hands, mute, video and volume | Join with two accounts: both rows carry a picture or initials; the speaking account gets the accent dot and "Speaking"; raise a hand and the row says "Hand raised" ≤ 2 s; mute it and the row says "Muted" | `testUpdateParticipant_AddsSortsAndRemoves`, `testCurrentParticipant_IsTheOneWithIsCurrentUser` |
| Per-person mute, volume, hand and ban reach TDLib | Hold or tap a participant: Mute for Everyone, Mute for Me, Volume (25–200%), Raise/Lower Hand and, on an owned call, Ban are offered only when the flags allow; the list follows the server's answer | `testToggleParticipantMuted_SendsTheSenderAndFlag`, `testSetParticipantVolume_ClampsToTelegramsRange`, `testToggleParticipantHand_SendsTheSenderAndFlag`, `testBanParticipants_SendsEveryId` |
| Invitations, the invite link and its revoke are real requests | Invitation section: Invite a Member by id reports success/privacy/already/banned; Copy Invite Link fills the clipboard; Revoke asks first. Decline an Invitation takes the message id and reports Telegram's sentence | `testInviteVideoChatParticipants_SendsTheUserIds`, `testInviteGroupCallParticipant_ReadsTheInviteOutcome`, `testInviteLink_SendsCanSelfUnmuteAndReadsTheUrl`, `testRevokeInviteLink_SendsTheCallId`, `testDeclineInvitation_SendsTheMessageItCameWith` |
| Available participants and the default participant are the server's list | Setup → Default Participant: the sheet names the senders `getVideoChatAvailableParticipants` returned; choosing one sends `setVideoChatDefaultParticipant` and reopens with that name | `testAvailableParticipants_ReadsSenders`, `testDefaultParticipant_SendsTheSender` |
| Title, messages-allowed, mute-new and start-notification switches name their state | Setup: each row reads On/Off from the call record; tapping flips it, sends its request and reads the state back in ≤ 2 s; a member without the right sees Telegram's refusal | `testVideoChatTitle_RejectsAnEmptyOrLongOne`, `testToggleMessagesAllowed_SendsTheFlag`, `testToggleMuteNewParticipants_SendsTheFlag`, `testToggleStartNotification_SendsTheFlag` |
| Recording starts in the chosen mode and ends | Setup → Start Recording: Audio / Video landscape / Video portrait all send `startGroupCallRecording` with the chosen flags; the call header shows the recording clock; End Recording stops it | `testStartRecording_SendsTitleAndMode`, `testEndRecording_SendsTheCallId` |
| RTMP is read and replaced, and the key changes | Setup → Get RTMP URL: the address and key appear and are copied; Replace asks first, then shows a different key; log names `getVideoChatRtmpUrl` and `replaceVideoChatRtmpUrl` | `testRtmpUrl_GetAndReplaceReadTheUrlAndKey` |
| Screen sharing starts, pauses, resumes and stops | Setup → Start Screen Sharing takes the join payload and sends `startGroupCallScreenSharing`; Pause/Resume/Stop each report the answer; without a payload the request is not sent | `testScreenSharing_StartPauseAndEnd` |
| My video on/off and pause are real flags | Call screen → Turn My Video On/Off and Pause/Resume My Video: the call row changes after Telegram's answer; the screen states that no camera frames are produced | `testToggleMyVideo_SendsEnabledAndPaused` |
| Call messages send, show, delete one and delete a sender's | Messages → Send Message: the row appears after `updateNewGroupCallMessage`; holding a row offers Delete, Delete and Report, and Delete Everything from Sender; the call screen shows the newest three | `testSendMessage_SendsFormattedTextAndStars`, `testDeleteMessages_SendsIdsAndSpamFlag`, `testNewAndDeletedCallMessages_MoveTheSnapshot` |
| Stream channels and a segment are the real bytes | Streams and Data → Load Streams lists channel/scale/timestamp; tapping one at Medium fetches `getGroupCallStreamSegment`, reports the byte count and writes the file under tmp; the footer says this client has no group-call decoder | `testGroupCallStreams_FlattensEveryChannel`, `testStreamSegment_SendsQualityAndReturnsBytes` |
| The data channel encrypts and decrypts through TDLib | Streams and Data → Encrypt Sample Payload then Decrypt Last Payload: the second row reports the decrypted byte count and whether it matches the sample, both through `encryptGroupCallData`/`decryptGroupCallData` | `testEncryptAndDecrypt_RoundTripTheBytes` |
| The speaking flag names the participant Telegram matched | Streams and Data → Mark Myself Speaking: the answer names this account, or says TDLib matched none; Stop Speaking sends the same flag false | `testSetSpeaking_SendsTheAudioSourceAndReadsTheParticipant` |
| The call screen never claims audio or video it cannot carry | Every call screen says the tgcalls payload is returned but no group-call media engine is present; participant, message and stream rows are still drawn from real answers | No host test: the sentence is in the screen footer and the update/lifecycle is UIKit-bound |

### Account and sign-in

| Check | Device | Host |
|---|---|---|
| Typed phone prefix shows its country and Telegram's formatting | Login phone step, type `38044…`: the line under the instructions names Ukraine and the formatted number; log shows one `getPhoneNumberInfo` per change | `TGClientAuthFunctionsTests.m`: info flattened from a `phoneNumberInfo` answer; errors answer nil |
| Web login token signs in or is dismissed, with the server's answer | Login → Web Login Token: a valid token opens the account; an expired one shows Telegram's message; Dismiss says the web login stops waiting | Requests measured: token and dc_id, `dismissWebToken` |
| A QR link is confirmed by the server | Login → Log in with QR Code → Enter a QR Link: a fresh link signs in, a stale one shows the refusal | `session` is success, anything else is an error |
| A Firebase code path asks for the push secret and reports the answer | Code step when Telegram sent a Firebase code: link appears; a wrong secret shows the server's refusal | Request measured: `sendAuthenticationFirebaseSms` |
| Changing the number sends, resends and reports a missing code | Settings → Privacy & Security → Phone Number: confirmation names the country, a wrong code is refused on screen, Send It Again and It Never Arrived both answer | `sendPhoneNumberCode` type `phoneNumberCodeTypeChange`, null settings; `resendPhoneNumberCode` reason |
| Lost-password recovery and the slow reset both show the server's stage | Two-Step Verification → Forgot Password?: wrong code refused; reset answers ok/pending/declined with the date, and a pending reset can be cancelled | `requestPasswordRecovery`, `checkPasswordRecoveryCode`, `recoverPassword`, the three reset results, `cancelPasswordReset` |
| Login email pre-check, change and resend are visible | Privacy & Security → Login Email Address: the pre-check answer is shown, the code sheet masks the address, Send It Again refreshes it | `isLoginEmailAddressRequired` maps ok to required; code wrapped as `emailAddressAuthentication` |
| Temporary password reads state and is created with the 2FA password | Privacy & Security → Temporary Password: says active/none and how long; Create asks the password and reports the new lifetime | State and create both flatten has/valid_for; a wrong password is an error |
| Ownership handover pre-check is shown before the password | Group member → Hand Over Ownership: too-new session names the wait and stops; allowed goes on to the password | Four `canTransferOwnership` results and their retry times |
| Application verification row sends the token for the pending id | Settings → Privacy & Security → Application Verification after the update: row says Required and shows the nonce; sending reports accepted/refused | Update keeps id/nonce; `setApplicationVerificationToken` sends both and clears it on ok |

### Sign-in, calls and the utility screens

These screens are UIKit; the requests behind them are already pinned by the tables above. The two new formatting families are host-tested in `TGUIFormatTests.m` so the words on four screens cannot drift apart.

| Check | Device | Host |
|---|---|---|
| The first screen carries Telegram's paper plane and names the country as a number is typed | Launch signed out: the plane and LegacyTG sit above "Please confirm your country code and enter your phone number."; type `+380` and `67…`: the line under the instructions names Ukraine and the formatted number ≤ 1 s, and Next stays inactive on fewer than four digits | `TGUIFormatTests.testFullPhoneKeepsOnePrefix`; the `getPhoneNumberInfo` shape is `TGClientAuthFunctionsTests` |
| The code step counts down, resends and submits at the code's own length | Code step: "Resend code in 0:59" ticks down, Resend is tappable at 0:00 and sends `resendAuthenticationCode`; a code as long as `length` sends once without a second tap; a wrong code leaves the field usable ≤ 6 s | The clock shape is `TGUIFormatTests.testCallDuration`; the timer itself is UIKit |
| Password, email, recovery and sign-up keep every request and say what the server said | `itglegacy://loginstep/` for the password, email, email code and recovery steps: each screen names its field, Forgot password? asks Telegram, a recovery code removes the password, an email code is checked, and a new number reaches Your Name | Existing `TGClientAuthFunctionsTests` request shapes |
| The 1:1 call screen keeps its own layout | Call another account: gradient, emoji key on top, round avatar, name and status under it, the timer reads ılı 0:07, mute and speaker light with their glyph (speaker is a speaker cone, never the notifications bell), End is red; incoming shows Accept and Decline, never the active controls | `TGUIFormatTests.testCallDuration`; the picture/layout path is UIKit and `scripts/devrun.sh` |
| The encryption key opens as a card and the call can be minimised and returned to | Established call: four emoji sit on top in the centre; tap them: "Encryption Key" explains the comparison and Close returns. Back hides the call and leaves a bar with the name and timer; tap it: the same call reopens without dialling again; hanging up removes the bar ≤ 2 s | No host test: the key card and the bar window are UIKit; the key itself is `TGCall`'s |
| The video control tells the truth | Tap Video on a call: the sheet says this build carries audio only; it never shows a camera preview or claims a video stream | No host test: the sentence is in the screen |
| The forward picker searches, groups recents and sends to several chats | Hold a message → Forward: Recent Chats and All Chats are headed; type "ky": Results narrow; tick two chats, Send (2) forwards the message to both and closes; Cancel leaves without sending | `TGUIFormatTests.testForwardSearchIgnoresCaseAndAccents`; the table is UIKit, and so is its use of `TGPeerStore`'s bounded avatar cache (only drawn rows ask for a face): scroll both tabs, faces fill in |
| Scheduled messages name the day and time, empty cleanly and delete by swipe | Chat → Scheduled Messages with none: "No scheduled messages" over the illustration; after scheduling one: "Today at 18:30 · in 2 h", the row's menu sends/moves/deletes, and a swipe Delete confirms first | `TGUIFormatTests.testScheduledWhenNamesTodayAndTomorrow`, `testScheduledRelative` |
| Topic rows carry an icon, preview, time, pin and unread badge; an empty forum can start one | Open a forum: each row has a coloured icon, the last message and a time; a pinned topic shows the pin, a closed one says Closed, unread counts sit right; hold offers Info/Rename/Icon/Pin/Close/Delete; with no topics the empty state's New Topic opens the same sheet | No host test: rows are UIKit; the requests stay `TGClientChatToolsTests`/forum tests |
| Saved Messages topics show their bookmark, preview and date, with an honest empty state | Saved Messages → Topics: pinned rows lead with a pin, each row shows the last text and time, hold offers Pin/Jump/Tags/Clear; a fresh account says "No saved topics" instead of a blank table | No host test: UIKit; `savedTopics` shape is covered by the saved-message tests |
| The Instant View reader keeps headings, quotes, lists and tables and offers the page's actions | Open a link with Instant View: title, subtitle, headings, bullets, quotes, tables and captions read in order; Action offers Open in Browser, Copy Link and Share, and each acts | No host test: attributed rendering is UIKit |
| The in-app browser opens a page's photos and videos in the media viewer | `itglegacy://browser/<url>`, then `pagemedia/photos`, `pagemedia/videos`, `pagemedia/tap/<x>/<y>`, `pagemedia/menu`: a picture that is not a link opens at its place among the page's pictures, a linked one stays a link, an mp4 plays with its controls; closing during a download leaves no `webmedia-*` in tmp. By hand: a finger tap, and Save Image / Save Video from the viewer's menu | `testPageMediaScriptFindsPicturesVideosAndTheTappedOne`, `testPageMediaAnswerIsNotTrusted`, `testWebMediaFileIsNamedByItsBytesAndGoesWithItsOwner` |
| A feature this device cannot run says so in Telegram's empty-state shape | Settings → a gated feature on a 4S: the illustration, the feature's name and the reason appear, not a paragraph on a blank screen; This Device uses the same reason wording | No host test: UIKit |
| A reactor or reader opens the person they name | Hold a message → reactions → tap a reactor: their profile opens with the name; a reader list does the same; Back returns to the list | Existing reaction/viewer request tests; the tap is UIKit |
| Close Friends shows faces and checkmarks, and a refusal puts the check back | Settings → Privacy → Close Friends: contacts carry a picture, name and username; tapping ticks at once; a server refusal unticks and shows Telegram's sentence; the footer counts the selected | Existing `setCloseFriends` shape; the list is UIKit |
| New Contact validates both fields and never sends a contact with no person | Contacts → Add: Done is inactive until a name and five phone digits; a full number creates the contact and returns; a number Telegram cannot match says so instead of adding user 0 | No host test: UIKit; `importContacts`/`addContact` shapes are in the contact tests |
| The QR scanner offers a light, a manual link and a real target | Settings → Devices → Scan QR Code: four corner brackets aim the window; Light toggles the torch; Enter a Link takes `t.me/name` and opens that chat; text that is not a link is shown and the camera resumes | No host test: camera and torch are UIKit/AVFoundation |

### Usernames and group settings

| Check | Device | Host |
|---|---|---|
| Account names match `getMe`, and one switch moves a name between Active and Disabled | Settings → Edit Profile → Username: each `@name` matches the account; switch a disabled name on, reopen: it is under Active; switch it off: back under Disabled ≤ 2 s | `TGClientUsernamesTests`: `accountUsernamesWithCompletion`, `toggleUsernameIsActive` shape and refusal |
| Edit → drag changes the order Telegram shows | Username screen with two active names → Edit → drag the second above the first → Done, reopen: order holds | `TGClientUsernamesTests`: `reorderActiveUsernames` carries the whole list in order |
| Group Settings shows the group's real mode switches | Group profile → More → Group Settings: Forum/Join by Request/Hidden/Translation match the official client; toggling one and reopening shows the new state ≤ 2 s | `TGClientUsernamesTests`: one read of `getSupergroup` + full info, and each toggle's request |
| Group username change or refusal is the server's sentence | Group Settings → Editable Username: a free name becomes the group's `@name`; a taken one shows Telegram's message and the old name stays | `TGClientUsernamesTests`: `setSupergroupUsername` names the supergroup id; error text survives |
| Disable All keeps the editable name and can be undone | Group Settings → Disable All Usernames: other names move to Disabled, the primary stays active; switch one back on | `TGClientUsernamesTests`: `disableAllSupergroupUsernames`, `toggleSupergroupUsernameIsActive` |
| Default admin rights say what the server did | Privacy & Security → Default Admin Rights: choosing Standard sends the rights object; a user account shows Telegram's bot-only refusal and the row keeps "Not set" | `TGClientUsernamesTests`: both presets' full `chatAdministratorRights` object and the refusal path |
| Basic-group resolver shows the record before opening | Debug Menu → Open Basic Group by ID → a valid id: dialog names the group, member count, status and upgrade state; Open Chat then opens it | `TGClientUsernamesTests`: `getBasicGroup` → `createBasicGroupChat`, title and member count flattened |
| Group Settings carries identity, members, behaviour and tools; the profile More menu has one row for it | Group profile → More → Group Settings: the screen pushes at once with a Loading row, then the sections that account's role allows and the current values ≤ 2 s; a profile with no navigation stack gets the same screen presented with Done | `TGGroupSettingsViewController.rebuild` and `loadOwnRole`; the push/present fallback is `TGPresentControllerFrom` |
| A basic group shows only the rows it supports | Basic group → Group Settings: Photo, Name, Members, Add/Find, Chat Tools, Import, Clear by Date, Upgrade; no username, invite link, permissions or supergroup switches | `rebuild` reads `chatTypeBasicGroup`; the server refusal path is unchanged |
| Member avatars appear in both member lists | Group profile and Group Settings: a member with a profile photo shows it within 2 s; one without keeps initials immediately and the row never blanks; scrolling does not reload the table wholesale | `TGClientAccountTests.testProfilePhoto_*` pins the file-id lookup; `TGMemberAvatarStore` cache/download is UIKit-bound |
| Member rows open the person, and a hold keeps the member actions | Group profile and Group Settings → tap a member: their profile opens with the name; hold the same row: Member Info, Member Details, Send Message and the admin rows appear; neither tap opens a private chat | `TGClientGroupsTests.testMembersOfChat_*` pins the row the sheet and the screen read |
| Owner and administrator badges show the group's real tag | Group profile → member rows: an owner or administrator whose custom title is "Curator" carries a Curator pill; one with no tag carries Owner or Admin; the details card never says "N admins" | `TGClientGroupsTests.testMemberRow_EveryStatusWordAndTheOwnerFlag` (trimmed tag), `testMembersOfChat_SupergroupCarriesStatusAndOwner` (tag rides the row) |
| A plain member sees the group, not controls Telegram would refuse | Open Group Settings as a member of a supergroup: Group Info and the member list are read-only, with no Permissions, Tools or Username sections and no Edit button. As the owner or an administrator the management sections come back. In a basic group an unrestricted member still gets Add Members, as Telegram does | `TGGroupSettingsViewController.loadOwnRole` / `rebuild` reads `getChatMember` for this account; the server refusal path remains for a right an administrator lacks |
| An iOS 6 action sheet runs the row the user touched | Group profile → More: the destructive row is no longer lifted to the top while the indices stay behind; tapping the row that reads Group Settings opens Group Settings, not View with Topics | `TGAlertSheet showChoices` keeps the buttons in their reported order on the legacy `UIActionSheet`; iOS 7+ uses `UIAlertController` and keeps the red style |
| Telegram's refusal is shown where rights are missing | Non-admin taps Permissions or a mode switch: the sheet names why Telegram refused; the row keeps its old value | The same `BOOL ok, NSString *error` completions the supergroup tests cover |
| A profile's action tiles match the peer: Message and Call for a person, Add for a group this account may invite to | Open a contact from Contacts: message, call and video (where the tier has it), mute and more appear; open a group as a plain member: no Add tile; as an owner or an administrator with the invite right: Add appears in ≤ 2 s | No host test: UIKit header. `TGMemberRowForMember` carries the role the tiles/gates read; `TGClientGroupsTests.testMembersOfChat_*` |
| A group profile leaves or deletes according to the role | Group profile → More as a member: Leave Group; as the owner: Delete Group, and Leave Group is absent; Leave → confirm: the chat leaves the list and Back lands on the chat list; Delete → confirm: the owner's chat leaves for everyone and Telegram's refusal appears if it will not | `TGClientChatsTests` covers `deleteChat` / `leaveChat` and `deleteChatForEveryone`; the menu is device-only |
| Group Settings sections follow Telegram and rows this account cannot use say who can | Open Group Settings as an administrator without the invite right: Add Members and Join Requests are grey with the reason, not missing; with the right they are actionable. Group Type sits above Invite Link, Usernames before Tools, and Delete/Leave is the last section | No host test: UIKit table. Rights come from the same `getChatMember` record the role gate uses |
| Group Settings saves a name, description or photo with a visible answer | Edit the name and tap Save: the nav title and Group Name row change, then "Group name updated" shows; a refused edit keeps the old value and shows Telegram's sentence | No host test: UIKit. The requests are `setChat` / `setChatPhoto`, already covered by `TGClientGroupsTests` |
| Contacts are grouped by first letter, with @username over the phone number | Open Contacts with 8+ names: A–Z headers and the side index appear; a contact with a username shows `@name` under it, one without shows `+number`; picking for a group still ticks the same rows | No host test: UIKit table |
| A profile photo is dated, not numbered | Profile → avatar → Profile Photos: each row shows its date under the picture, or "Profile photo" when Telegram sent none; swipe still offers Remove | `TGClientAccountTests.testProfilePhotos_CarryBothTheirOwnIdAndTheFileToDraw` pins the date |

### Communities, checklists, quick replies and AI tools

| Check | Device | Host |
|---|---|---|
| Settings → Communities and Replies opens the hub with real counts | A 4S: the row sits beside Stories; the hub shows Communities and Saved Replies with counts, AI Compose, and Telegram's suggested actions or the sentence saying there are none; no row opens a placeholder | `testCommunityUpdate_KeepsTheOrderAndTheStatusWord`, `testLoadQuickReplyShortcuts_RequestsAndReadsTheUpdates` |
| A community can be created around an owned chat | Hub → Communities → New Community: pick a group or channel, type a name, choose visible/hidden; the detail screen opens with the name in the title in ≤ 3 s and log shows `createCommunity` then `getCommunityFullInfo` | `testCreateCommunity_SendsTheNameChatAndVisibility` |
| The detail screen reads the full record and writes name, photo, permissions and delete | Tap a community: chats, administrators, banned and request counts fill in; rename changes the title; a picked photo appears; Members Can Edit Chats flips; Delete asks first, sends `deleteCommunity` and pops; a community with no access says so | `testCommunityFullInfo_SendsTheIdAndFlattensChatsAndCounts`, `testSetCommunityName_SendsTheIdAndTheName`, `testSetCommunityPhoto_SendsAStaticPhotoAndHonoursRemoval`, `testSetCommunityPermissions_CarriesTheOnePermissionObject`, `testDeleteCommunity_SendsTheIdAndDropsTheCachedRow` |
| Saved Replies lists, creates, renames, reorders and deletes shortcuts | Hub → Saved Replies: rows show message count and first line; Edit → drag the second above the first and reopen: the order holds; swipe Delete asks first; New Shortcut checks the name, then saves its first message; log shows `loadQuickReplyShortcuts`, `checkQuickReplyShortcutName`, `addQuickReplyShortcutMessage`, `setQuickReplyShortcutName`, `reorderQuickReplyShortcuts`, `deleteQuickReplyShortcut` | `testCheckQuickReplyShortcutName_ReportsTheServerAnswer`, `testSetQuickReplyShortcutName_SendsTheIdAndNewName`, `testDeleteQuickReplyShortcut_RemovesTheCachedRow`, `testReorderQuickReplyShortcuts_SendsTheWholeOrder`, `testAddQuickReplyShortcutMessage_SendsTheNameAndTheContent` |
| A shortcut's messages can be read, added, edited, deleted and re-added | Open a shortcut: its messages appear with tick boxes; Add Message and Add Album extend it; mark one and Edit Selected changes its text; Delete Selected removes it and offers Re-add N Removed Messages, which puts it back; log names each request | `testLoadQuickReplyMessages_ReadsTheUpdateAndFlattensText`, `testAddQuickReplyShortcutMessageAlbum_SendsEveryContent`, `testEditQuickReplyMessage_SendsTheShortcutMessageAndContent`, `testDeleteQuickReplyShortcutMessages_SendsTheIdsAndDropsThem`, `testReaddQuickReplyShortcutMessages_SendsTheNameAndIds` |
| The composer sends a saved reply into the open chat | In a chat → attach → Quick Reply: the manager opens in send mode; tap a shortcut: the messages appear in the chat in ≤ 2 s and the manager pops; log shows `sendQuickReplyShortcutMessages` with the chat and shortcut ids | `testSendQuickReplyShortcutMessages_SendsChatShortcutAndMarker` |
| The checklist editor composes a new list and edits an existing one | Attach → Checklist: title and tasks, Send Checklist posts the list; hold the posted list → Message Tools → Checklist: check a task and the line fills in, Add Task appends, Rename Task and Title rewrite the whole list; the progress row counts done tasks; log names `sendMessage`/`inputMessageChecklist`, `markChecklistTasksAsDone`, `addChecklistTasks`, `editMessageChecklist` | `testChecklistForMessage_ReadsTheListAndItsFlags`, `testEditMessageChecklist_SendsTitleTasksAndFlags`, `testAddChecklistTasks_SendsInputTasks`, `testMarkChecklistTasksAsDone_SendsBothSides`, `testSendChecklist_SendsInputMessageChecklist` |
| A suggested post can be approved or declined, and a suggested action hidden | A suggested post's Message Tools shows price, date, state and both permissions; Approve asks first and sends the date, Decline offers silent or with a comment and sends it; Hub → Suggested Actions → Hide removes the row; a user without the right sees Telegram's sentence | `testSuggestedPostForMessage_ReadsPriceDateStateAndFlags`, `testApproveSuggestedPost_SendsChatMessageAndDate`, `testDeclineSuggestedPost_SendsTheComment`, `testHideSuggestedAction_MergesTheUpdateAndSendsTheObject` |
| Message Tools and AI Compose show Telegram's real answer, never invented text | Hold a text message → More → Message Tools: Summarize, Fix Text, Translate Rich and Get Full Rich fill a result screen or show Telegram's refusal; Fact Check sets and clears the line; Send as Rich Draft on a user account reports the bot-only refusal. Settings → AI Compose: Compose Text/Rich, Create Rich, Fix Rich and Translate Rich each preview their result; Send puts it in the chosen chat | `testComposeTextWithAi_SendsStyleLanguageAndEmoji`, `testComposeRichMessageWithAi_SendsParagraphBlocks`, `testCreateRichMessageWithAi_SendsPromptLanguageAndEmoji`, `testFixTextWithAi_ReadsTheFixedTextAndDiff`, `testFixRichMessageWithAi_SendsARichMessageAndReadsText`, `testSummarizeMessage_SendsChatMessageLanguageAndTone`, `testTranslateMessageRichMessage_ReadsTheRichAnswer`, `testTranslateRichMessage_SendsABuiltRichMessage`, `testGetFullRichMessage_ReadsTheWholeBlockList`, `testSendRichMessageDraft_SendsTheDraftShape`, `testSetMessageFactCheck_SetsAndClearsWithANull` |

### Backgrounds and diagnostics

| Check | Device | Host |
|---|---|---|
| Installed backgrounds match the account, in the light and dark lists | Settings → Appearance → Chat Backgrounds: every background on the official client is listed; flipping Dark Theme Backgrounds swaps the list and its default ≤ 2 s | `TGClientAppearanceDiagnosticsTests`: `getInstalledBackgrounds` sends the theme flag, flattens id/name/default/type/file |
| A catalogue search shows a result or Telegram's miss | Chat Backgrounds → Search Telegram's Backgrounds → `cat`: the result appears with its thumbnail; a nonsense name shows the server's sentence in the page | `searchBackground` names the query, error text survives |
| Installing a found background makes it the default | Tap a search result → Install as Default: the result joins Installed with "Default" under it, and a reopened chat uses it | `setDefaultBackground` sends `inputBackgroundRemote` and keeps the pattern type |
| A background's remote address is readable and copyable | Installed → a background → Show Remote URL: the alert names the HTTPS address; Copy Address puts it on the clipboard | `getBackgroundUrl` sends name and type; a chat theme and a nameless background refuse without a request |
| Remove, reset and delete-default each show their answer | Remove drops one row ≤ 2 s; Reset restores Telegram's set; Delete Default puts chats back and leaves the installed list | `removeInstalledBackground`, `resetInstalledBackgrounds` and `deleteDefaultBackground` shapes, including refusals |
| Network page reads state, config, database and totals | Settings → Data and Storage → Network: TDLib State names the authorization and connection words, Application Config lists key/value rows, Database Statistics shows the report, Data Usage matches the official client's figure | `getCurrentState` flattening, `getApplicationConfig` nested JsonValue, `getDatabaseStatistics` string |
| Network type and added usage entries reach TDLib | Network Type → Wi-Fi: the row says Wi-Fi and the server's answer; Add Usage Entry → 100/200 bytes, 3.5 s: the totals grow by the entry | `setNetworkType` object and refusal; `addNetworkStatistics` call entry fields |
| A statistical graph renders its points | Network → Statistical Graph → chat id, token: the list names the point count and draws one bar per point; an async token is followed; an expired token shows Telegram's message | `getStatisticalGraph` data/async/error paths and line rendering |
| A custom request shows its own result | Debug Menu → Send Custom Request → `getOption`, `{"name":"version"}`: the viewer pretty-prints the result and Copy keeps it | `sendCustomRequest` method and parameters, result string |
| Changing the database key warns, saves and survives a refusal | Debug Menu → Database Encryption Key: the warning names the risk; a set key survives a relaunch (TDLib opens the database); a refused change keeps the old key | `setDatabaseEncryptionKey` base64 bytes, key saved on ok, old key restored on error, empty key refused |

### Business, anti-spam and the web proxy carrier

| Check | Device | Host |
|---|---|---|
| Settings → Telegram Business opens a real page, not a placeholder | Settings → Telegram Business: the page pushes with the profile, automated messages, business info, chatbots and feature sections; `getBusinessFeatures` fills the included list ≤ 3 s; with the network cut the page says Telegram did not list any and still opens every row | `TGClientBusinessTests.testGetBusinessFeatures_AsksWithNullSourceAndReadsTheList`; the page is `TGBusinessViewController` |
| Business profile fields send their requests and show the server's answer | Business → Business Profile → Name/Bio/Username: a save accepted by Telegram updates the row ≤ 2 s; on a user account the alert carries Telegram's bot-only sentence, and the row keeps the old value | `testSetBusinessAccountName_SendsFirstAndLast`, `testSetBusinessAccountBio_SendsTheBio`, `testSetBusinessAccountUsername_SendsTheName`, `testSetBusinessAccountProfilePhoto_LocalPathIsStaticPhoto` |
| Greeting and away messages carry the shortcut, recipients and schedule | Business → Greeting Messages: switch on, set Shortcut ID and Inactivity Days, turn New Chats off, reopen: values hold ≤ 2 s. Away Messages: Custom Schedule shows Start and End, turning Existing Chats off leaves the rest on | `testSetBusinessGreetingMessage_SendsShortcutRecipientsAndDays`, `testSetBusinessGreetingMessage_OffSendsNull`, `testSetBusinessAwayMessage_CustomScheduleCarriesBothDates`, `testSetBusinessAwayMessage_OutsideHoursType` |
| Location, opening hours and intro write what the rows show | Business → Location: set coordinates and address, Save reports accepted; Delete confirms and the rows empty. Opening Hours: Mon–Fri on, 9–18, Save; reopen: the same five days and hours. Intro: title, message and an image, Save; Reset clears all three | `testSetBusinessLocation_SendsAddressAndPoint`, `testSetBusinessLocation_NilRemovesIt`, `testSetBusinessOpeningHours_SendsEachInterval`, `testSetBusinessStartPage_SendsTitleMessageAndSticker`, `testSetBusinessStartPage_EmptyRemovesIt` |
| Links to chat list, create, edit, read and delete with the server's answers | Business → Links to Chat: Create asks a name then a preset message; the link appears with that title ≤ 3 s. Info names the chat id and message; Edit changes both lines; Delete confirms and drops the row. A spent allowance shows Telegram's "you can't create more links" sentence | `testGetBusinessChatLinks_ReturnsEveryLink`, `testCreateBusinessChatLink_SendsTitleAndPresetText`, `testEditBusinessChatLink_NamesTheLinkAndTheNewInfo`, `testDeleteBusinessChatLink_SendsTheUrl`, `testGetBusinessChatLinkInfo_AsksByNameAndReadsTheChat` |
| Business Messages sends, edits, reads, pins, stops and deletes with the id the page holds | Business → Business Connection: paste a bot's connection id and Read: the record or Telegram's refusal appears. Business Messages: set Chat ID and text, Send Message reports the answered message id or the refusal in Answer; Edit Text/Caption/Media/Checklist/Live Location, Clear Reply Markup and Stop Poll each replace Answer with Telegram's reply; Read/Pin/Unpin/Delete do the same | `TGClientBusinessTests.testSendBusinessMessage_SendsTextAndFlags`, `testSendBusinessMessageAlbum_SendsEveryPhoto`, `testEditBusinessMessageText_SendsTheNewText`, `testEditBusinessMessageCaption_SendsCaptionAndPlacement`, `testEditBusinessMessageMedia_SendsPhotoContent`, `testEditBusinessMessageChecklist_SendsTasks`, `testEditBusinessMessageLiveLocation_SendsThePointAndPeriod`, `testEditBusinessMessageReplyMarkup_ClearsIt`, `testStopBusinessPoll_SendsTheMessage`, `testReadBusinessMessage_SendsTheMessage`, `testSetBusinessMessagePinned_TrueAndFalse`, `testDeleteBusinessMessages_SendsEveryId`, `testGetBusinessConnection_RefusalIsTheMessage` |
| Group Settings has the aggressive anti-spam switch and the false-positive report | Supergroup → Group Settings: Aggressive Anti-Spam matches the official client and flips ≤ 2 s; where Telegram says the group cannot carry it the switch is disabled with the reason. Anti-Spam False Positives lists only event-log deletions marked reportable; report one, confirm: it leaves the list and the success sentence appears | `testAggressiveAntiSpam_ReadsTheFullGroupRecord`, `testToggleAggressiveAntiSpam_SendsTheSupergroupId`, `testAntiSpamCandidates_KeepsOnlyReportableDeletions`, `testReportAntiSpamFalsePositive_SendsSupergroupIdAndMessage` |
| The web proxy carrier passes a message and reports an error | Settings → Proxy → Web Proxy Carrier: carrier id 1 and a message; Pass Text sends and Answer shows TDLib accepted it or the refusal for an id that is not open. Report Error with Load Failed and a sentence shows the same; a carrier id TDLib does not know reports its own sentence | `testProcessWebProxyCarrierText_SendsTheTextMessage`, `testProcessWebProxyCarrierBinary_SendsBase64Data`, `testReportWebProxyCarrierError_LoadFailedCarriesTheSentence`, `testReportWebProxyCarrierError_UnsupportedHasNoSentence` |

### Settings, privacy and storage

The screens here are UIKit tables whose rows are built from the client's answers; no host test can drive them. The checks are device-only for that reason, and the requests behind each row are already pinned by the tests named in the rows above.

| Check | Device | Host |
|---|---|---|
| The root list is grouped like Telegram's and every row names its value | Settings on a 4S: profile card first, then chats/devices, then notifications/privacy/data/appearance/power/language, then stickers and backgrounds, then Help, then Log Out; Data and Storage shows the cache size, Devices the current device, Language the pack name and Proxy Off or the server; ten taps on the version still open Debug | No host test: UIKit table built in `TGSettingsViewController+Pages.m`; the values come from `storageStats`, `sessionsWithInactiveTtl`, `languages` and `getProxies` |
| Privacy and Security follows Telegram's section order with icons | Settings → Privacy and Security: SECURITY rows carry their tiles, PRIVACY follows with Last Seen/Profile Photo/Phone Number/Calls/Group Invites/Forwarded Messages, then MESSAGES, CLOSE FRIENDS, CONTACTS, ACCOUNT STATUS, DELETE MY ACCOUNT; every old row is still reachable | No host test: `TGSettingsViewController+PrivacyPages.m`; request shapes are the ones already checked under Account and sign-in |
| Appearance keeps settings, not the component gallery | Settings → Appearance: preview bubbles on top, CHAT SETTINGS, TELEGRAM DEFAULTS, ACCENT COLOR, CHAT BACKGROUNDS, THEMES; no UI Component Gallery row; the gallery is under Debug Menu → Dev & Showcase | No host test: `TGSettingsViewController+AppearancePages.m` |
| Devices shows this session, the others and an honest empty state | Settings → Devices: CURRENT SESSION names the platform, IP and "This device"; a second login appears under ACTIVE SESSIONS; with no other session that section reads "No other sessions" instead of vanishing; Session Settings holds the timeout and Scan QR Code (which opens a t.me link), Connected Websites and the red Terminate row stay in place | No host test: `TGSessionsViewController.m`; `getActiveSessions`/`terminateAllOtherSessions` are covered by `TGClientAccountTests` |
| Network is grouped into connection, diagnostics, usage and statistics | Data and Storage → Network: four headed groups in that order; Network Type still changes the connection, TDLib State/Config/Database still open their lists, Data Usage still resets, Statistical Graph still asks for chat/token | No host test: `TGNetworkViewController.m`; every request is the one already in `TGClientAppearanceDiagnosticsTests` |
| Storage Usage says Clear Cache and what each slice is | Data and Storage → Storage Usage: the ring paints one slice per kind, the footer explains the slices, Clear Cache is red and confirms the size; clearing one kind or everything still reports the freed bytes | No host test: `TGStorageViewController.m`; `clearCacheOfTypes` is in `TGClientFilesTests` |
| This Device separates software, hardware and gates | Settings → This Device: SOFTWARE names iOS and the app build, HARDWARE the model/chip/memory/tier, FEATURES every gate with "On" or the same reason string other screens use; Log out stays last | No host test: `TGDeviceViewController.m`; gate truth is `TGCapabilities.m` |
| An archived sticker pack can be restored | Settings → Stickers and Emoji: ARCHIVED appears when a pack was removed; tap one → Restore: it leaves the shelf and rejoins MY PACKS ≤ 2 s, and the server's refusal is shown instead of a silent move | No host test: `TGStickerPacksViewController.m`; `getArchivedStickerSets`/`changeStickerSet` are in `TGClientStickerAuthoringTests` |
| The terms sheet reads as a document, not an alert | Sign in on a new account: the sheet shows the one-line instruction, the scrollable text and Accept; Accept sends the update's id and closes the sheet | No host test: `TGTermsViewController.m`; `acceptTermsOfService` is in `TGClientAccountTests` |
| Scan QR Code is reachable from Devices | Settings → Devices → Scan QR Code: the camera opens with the aiming window; a t.me link opens that chat, a non-link shows what was read and resumes the camera | No host test: `TGQRViewController.m` and the row in `TGSessionsViewController.m` |

### Calls connectivity

| Check | Device | Host |
|---|---|---|
| ICE completes on host/srflx candidates, not only relay | Call over 3G: ICE → connected ≤ 15 s in devrun.sh log | `tests/TGCallIceTests.m` — two-component fixture |
| Reflector binding survives call-to-call | Two calls in a row: second keeps the binding | `tests/TGCallReflectorTests.m` |
| Incoming call doesn't crash | Accept from another account: screen opens, holds ≥ 30 s | `tests/TGCallIntegrationTests.m` |
| `library_versions` reflects real compatibility | LegacyTG ↔ LegacyTG works; modern client refusal logged as known boundary | `tests/TGLibTgvoipHooksTests.m` |
| Audio session recovers after a call | Hang up after 30 s, play voice note: sound works | `tests/TGAudioSessionShim.m`: session deactivates on hangup |
| E2EE keys match on both devices | Compare fingerprints in both device logs: equal | `tests/TGCallCryptoTests.m` |
| No iOS 9+ API called in call path on iOS 6/7 | Cold call on 4S iOS 7.1.2: no unresolved selector crash | Host: iOS 9+ selectors only after class-availability check |

### Capability gating

| Check | Device | Host |
|---|---|---|
| Every gate = device tier (Vintage/Legacy/Modern/Full), not iOS version | 3GS and 5s: Settings > This device lists match reality | `TGCapabilities.m` fixture: model id + RAM → expected gate values |
| `canAnimateInline` — 64-bit only | 5s: custom emoji animates; 4S: static glyph, no crash | Unit: model id → `canAnimateInline` |
| Mini App opens | iOS 9+: BotFather > Open App shows its page; iOS 6-8: the TLS error is said in an alert | `tests/TGClientTier3BotsTests.m` `testWebAppEvents_*`; screen alone: `itglegacy://webapp/<address>` |
| `canHoldMultipleAccounts` — ≥ 1 GB RAM | 3GS: no account switcher; This device explains | Unit: RAM < 1 GB → off |
| Emoji glyph guard: missing glyph draws neither box nor hole | 4S iOS 6/7 emoji-heavy chat: no tofu | Font coverage table fixture |
| Gated-off UI has no empty areas | 4S where 5s would show GIF badge: text-only bubble, no gap | Fixture cell both states: height correct |
| This device reasons match features actually hidden | Every hidden feature has a matching reason in This device | Same reason string used in This device and at the hide site |

### Memory and sockets

| Check | Device | Host |
|---|---|---|
| TDLib scheduler doesn't accumulate expired tasks | 4S background 5 min, return: answers; no request pile-up in log | Scheduler test with fake executor: queue doesn't grow |
| Lifetime timer releases wedged request | Offline 5 min, restore: requests resume, no stuck locks | Unit: fake timeout releases lock, next request executes |
| Memory doesn't grow scrolling media on Vintage | 3GS scroll 200 photos: never hits jetsam limit | Image cache: max retained size; far-away pages evict |
| Wi-Fi ↔ 3G handover loses nothing | Toggle Wi-Fi off/on with chat open: feed catches up ≤ 10 s | `updateConnectionState(reconnecting)` handler: auth survives, requests re-queue |
| No socket / request drumbeat in background | Background 1 min, return: updates arrive, no repeated requests in log | Fake network: backgrounding closes socket, return restores it |
| Large file doesn't block small downloads | Request voice note + video: voice note lands first | Download queue priority test in `TGClient+Files.m` |

### File tools, autosave and contact import

| Check | Device | Host |
|---|---|---|
| File Info lists the record, downloads prefix and resolved remote id | Hold a photo → File Info: name, type, size, downloaded, path and remote id fill ≤ 2 s; Copy puts all of them on the clipboard | `TGClientFileToolsTests`: getFile → getRemoteFile → flattened fields |
| File Tools writes a generated file and uploads it | Data & Storage → File Tools → Generate: progress passes "generating" and "uploading", path appears; read-back shows the same text | `TGClientFileToolsTests`: preliminaryUploadFile → updateFileGenerationStart → progress/write/finish |
| Cancel stops a generation before it finishes | Generate, tap Cancel while "Preparing": no result row, no late "Uploading" stage | `TGClientFileToolsTests`: cancelPreliminaryUploadFile carries the file id |
| Autosave switches write the scope and survive reopening the page | Toggle Photos for Groups: reopen Autosave: switch stays as set; clearing exceptions empties the list | `TGClientAutosaveContactsTests`: get/set/clear shapes |
| Imported contact count follows an import | Contacts → Import → Import: alert names the accepted count; footer shows the account total | `TGClientAutosaveContactsTests`: changeImportedContacts + getImportedContactCount |
| Auto-download presets come from Telegram, not a constant | Data & Storage → Presets shows Medium sizes; choose High: Wi-Fi switch follows and the toast names the preset | `TGClientFileToolsTests`: getAutoDownloadSettingsPresets flat shape |
| Autosave follows a change made on another client | With Autosave open, change a scope on a second device: the switch and exception count move ≤ 2 s without reopening | `TGUpdatesTests`: `updateAutosaveSettings` keeps the scope and posts `TGAutosaveSettingsChangedNotification` |
| Active notifications draw, change and remove | Settings → Notifications and Sounds → Active: groups name their chat and count; a new background message adds a row; remove drops it; Clear All empties the list; the spinner shows while TDLib reports pending | `TGUpdatesTests`: the four `updateNotification*` shapes; `TGClientAccountTests`: `removeNotification` / `removeNotificationGroup` ids and cache |
| A language pack change reaches the page | With Language open and Strings read once, change a string on another client: the Strings detail and the sheet follow ≤ 2 s | `TGUpdatesTests`: `updateLanguagePackStrings` names the pack and keeps the change |

### Orders, call diagnostics, websites, bot buttons and poll answers

The screens are UIKit and checked on device; every request shape behind them is in `TGClientMiscTests`. A user account may see Telegram's refusal on the bot-only rows; the refusal itself is the expected screen.

| Check | Device | Host |
|---|---|---|
| Saved order reads, then deletes after a confirm | Privacy and Security → Orders and Payment Data: the row names the saved name ≤ 2 s; Delete → confirm: the row says "None saved" and reopening the page keeps it gone | `testSavedOrderInfo_ReadsTheOrderTelegramKept`, `testDeleteSavedOrderInfo_SendsTheRequestAndKeepsTheRefusal` |
| Card lookup shows the provider's title and links | Type a full card number: the sheet names the card ≤ 3 s and offers the provider's action titles; a short number never sends and says why | `testBankCardInfo_StripsSpacesBeforeTheLookup`, `testBankCardInfo_AShortNumberNeverLeavesTheDevice` |
| An offer names the message and a Stars price | Add an Offer → chat id, message id, 250: either "Offer sent" with the message id or Telegram's refusal, never a silent sheet | `testAddOffer_BuildsEverySendOptionAndTheStarPrice`, `testAddOffer_NoPriceSendsNothing` |
| Order validation reads the order-info id and shipping | Validate an Order → invoice + seven fields: the sheet names `order_info_id` and each shipping option, or Telegram's sentence | `testValidateOrderInfo_BuildsEveryRequiredOrderField`, `testValidateOrderInfo_NoInvoiceNameSendsNothing` |
| A finished call sends its log file | Recent Calls → a call → Send Call Log: "Telegram accepted the call log"; the row then reads "log sent", survives a reopen, and the log shows one `sendCallLog` with a local path that no longer exists | `testSendCallLog_WritesALocalFileForTheCallMessage`, `testSendCallLog_RefusalCarriesTheServersSentence` |
| A finished call sends its debug record | Same card → Send Debug Information: accepted or refused with the server's words; on success the row reads "debug sent" and the request carries the JSON | `testSendCallDebugInformation_NamesTheCallAndCarriesTheJSON`, `testSendCallDebugInformation_EmptyTextNeverLeavesTheDevice` |
| A session's calls switch and the idle timeout are real | Devices → tap a session → Stop Accepting Calls: reopening the row shows the new state; Inactive Session Timeout → 90 days: the row says 90 and survives reopening | `testSessions_CarryTheIdleTimeoutAndCallsSwitch`, `testToggleSessionCanAcceptCalls_SendsTheBooleanAndTheRefusal`, `testSetInactiveSessionTtl_SendsTheDaysAndRefusesOutOfRange` |
| Connected websites list and sign out one or all | Devices → Connected Websites: every site with browser and last use ≤ 3 s; sign one out: the row disappears after the re-read; Disconnect All → confirm: the list empties | `testConnectedWebsites_ReadsEverySite`, `testDisconnectWebsite_NamesTheWebsiteId`, `testDisconnectAllWebsites_SendsTheOneRequest` |
| A prepared keyboard button is saved and read back | Debug → Bot Tools → Save Prepared Keyboard Button: the prepared id appears, Fetch It Back shows the same text, or a user account shows the refusal | `testSavePreparedKeyboardButton_BuildsACompleteTextButton`, `testPreparedKeyboardButton_ReadsTheButtonAndTheRefusal` |
| A poll answer's card names what it still allows | Tap an answer: the card lists delete/reply/another-chat/link flags ≤ 2 s, then Vote is one tap below; a closed poll shows the flags without Vote | `testPollOptionProperties_ReadsEveryFlag`, `testPollOptionProperties_RefusalIsTheServersSentence` |

### Media, search, files and stories chrome

These screens are UIKit lifecycle; there is no host test for the layout. The requests behind them are covered by the client suites, and each row below is checked with `scripts/devrun.sh` on a device (4S for armv7, 5s for arm64).

| Check | Device | Host |
|---|---|---|
| The viewer names the author, counts the page and dates it | `itglegacy://viewer/album`, then a real group album: name and date in the middle of the bar, "2 of 4" under it, the open slice of the strip widened; paging updates all of them; a channel post shows the channel's name. `itglegacy://viewer/video` (needs `/tmp/t.mp4` on the device): plays at once, controls leave after 3.5 s | No host test: UIKit lifecycle |
| Tap zones move pages; the middle shows and hides the chrome | Tap the left third: previous page; right third: next; middle: both bars fade and return; a tap on Back or More never pages | No host test: gesture routing is UIKit-only; `TGMediaViewer` keeps one `gotoPage:animated:` path for the strip and the zones |
| More saves, shares, copies and deletes | Media viewer → More: Save Image or Save Video writes to the Camera Roll; Share opens the system sheet; Copy is there only with a caption; Delete only when `getMessageProperties` allows it. Forward and Delete are also in the bottom bar | No host test: UIKit lifecycle |
| Dragging down dismisses, letting go early restores | Drag the picture down past roughly a third of the screen: the viewer closes; a short drag springs back and the chrome returns | No host test: UIKit gesture state; the threshold and fade reuse the viewer's existing tokens |
| Search scopes narrow the same answer without another request | Search "photo" then tap Media: only photo/video results remain; Files, Music, Voice and Links each show their kind; All puts every section back; switching is instant and the log shows no second `searchMessages` | No host test: scope classification is a filter over the flattened `kind` the parser tests already pin |
| Recent searches survive a relaunch and clear on request | Search a word, open a result, Cancel, reopen Search: the word is under Recent Searches; hold it to remove one, or Clear Recent Searches to empty the section; relaunch keeps the remaining log | No host test: stored with `NSUserDefaults`, outside the account |
| A matched word is highlighted and an empty scope says so | Search "kyiv": the matched part of a chat name and of a message snippet is drawn in the accent colour; search a word with no hits in Files: "No files for …" fills the list | No host test: attributed labels |
| File Info leads with the icon, name and size, then actions | Hold a photo → File Info: the icon, file name and size sit above the record; Share File, Save to Photos, Copy File Info and Delete from Device appear only when the bytes are here; Share opens the system sheet and Delete asks first | `TGClientFileToolsTests` covers the record; the hero and actions are UIKit-only |
| A pack list previews stickers and keeps install state | Settings → Stickers: My Packs rows carry Archive; Archived carries Restore; Recently Used and Favourites open a grid of real sticker images; a tap offers favourite, unfavourite and copy file id | No host test: grid draws `TGStickerStore` files; the store calls are the ones in `TGStickerAuthoringTests` |
| The story header carries the author, time and info entry | Open a story: the progress row is above an avatar, the name, "2 of 5 · 3h", the close cross and More; tapping the views line opens Story Info; the rail still reacts | No host test: UIKit lifecycle; `openStory` / `closeStory` / reaction calls are covered in `TGClientStoriesTests` |
| A story dragged down closes; left third goes back | Pull the story down past the viewer threshold: it leaves and the chat returns; a short pull springs back and the timer resumes; tap the left third for the previous story, the rest for the next | No host test: gesture state is UIKit-only |
| The composer leads with the picked media | Add Story → choose a photo: the preview fills the first row with Change Media over it; a video adds its duration; caption, privacy, Active For, Post As and Album IDs stay below and post with the same request | `TGClientStoriesTests` covers `postStory`; the preview is UIKit-only |
### Emoji status, profile audio, text styles, direct messages, dice and ephemeral content

The screens are UIKit and need a device pass; every request shape behind them is in `TGClientTier2Tests`. A user account may see Telegram's refusal on the emoji-status, direct-message and ephemeral rows; the refusal itself is the expected screen.

| Check | Device | Host |
|---|---|---|
| Emoji status picker draws real custom-emoji stickers and clears the recent list | Settings → Profile Extras → Emoji Status: six-column grid fills ≤ 2 s; tap one: the alert says set or shows Telegram's refusal; Clear Recently Used empties the shelf | `testThemedEmojiStatuses_ReadsTheCustomEmojiIds`, `testRecentEmojiStatuses_FlattensTypedStatuses`, `testClearRecentEmojiStatuses_SendsTheBareRequest` |
| The same picker targets a user and a chat, with the chat's refused list greyed out | Open a profile → More → Emoji Status: the grid sets that user's badge; a group → Chat Emoji Status: refused tiles do not send | `testSetUserEmojiStatus_NamesTheUser`, `testSetChatEmojiStatus_NamesTheChat`, `testDisallowedChatEmojiStatuses_ReadsTheRefusedIds` |
| Profile audio lists, plays, reorders and removes | Profile → More → Profile Audio: tracks and totals appear ≤ 2 s; tap plays in the music player; hold → Move to Beginning reorders, Remove takes it off and the list re-reads | `testProfileAudios_ReadsThePageAndTheTotal`, `testSetProfileAudioPosition_SendsBothIds`, `testRemoveProfileAudio_SendsTheFileId`, `testIsProfileAudio_ReadsOkAndTheServersRefusal` |
| A track is added from Saved Messages and arrives at the top | + → pick a track sent to Saved Messages: "Playing" is not shown; reopen Profile Audio: the track leads the list | `testAddProfileAudio_SendsALocalInputAudio` |
| Text styles list, preview, create, edit, delete and search | Settings → Text Styles: the list is Telegram's; Preview shows source and result rows; New asks title and prompt; Find returns the named style or the refusal; Delete removes the row | `testCreateTextCompositionStyle_SendsThePromptAndReadsTheAnswer`, `testTextCompositionStyleExample_ReadsBothSides`, `testDeleteTextCompositionStyle_RemovesTheRowFromTheList`, `testSearchTextCompositionStyle_SendsTheNameAndReadsTheStyle` |
| Direct message topic list and detail act on the topic | Open an administered channel with direct messages → More → Direct Messages: topics appear ≤ 3 s; open one: history and five info rows; Mark as Unread, Read All Reactions, Unpin All and Delete by Date answer and the screen re-reads | `testLoadDirectMessagesChatTopics_SendsTheChatAndLimit`, `testDirectMessagesTopicUpdate_LandsInTheList`, `testDirectMessagesHistory_ReadsTheWindowOldestFirst`, `testMarkDirectMessagesTopicUnread_PatchesTheCachedRow` |
| Stake dice reads the state and the prize table | Attach → Stake Dice: hash, last stake, streak and six face prizes fill ≤ 2 s; Refresh moves the state; Settings → Stake Dice shows the same | `testStakeDiceState_ReadsTheHashAndThePrizeTable`, `testStakeDiceUpdate_ReplacesTheCachedState` |
| Ephemeral composer sends and follows up | Attach → Ephemeral Message: type text, Send: a user account shows Telegram's refusal; Edit, Caption, Delete and Strip send their requests and print the answer | `testSendEphemeralText_SendsTheFullRequest`, `testSendEphemeralText_ReplyCarriesTheEphemeralId`, `testEditEphemeralMessage_SendsTheNewText`, `testEditEphemeralMessageCaption_SendsTheCaption`, `testDeleteEphemeralMessage_SendsBothIds`, `testDeleteMessageEphemeralContent_SendsTheMessage` |

---

## TDLib version

`tdlib/td` at `61f2c63ee` (TDLib 1.8.73, 25 December 2026), up from
`13dc0eb12` (1.8.72). Schema: one newsfeed for all folders (`chat_folder_id`
left `getNewsfeed`, `readNewsfeed` and `updateNewsfeedReadPosition`; the choice
of folders moved to `newsfeedSettings`), `newsfeedActionHideChat` removed (never
sent here), three `payload`/`hash` fields from string to bytes (not read here).
New and without a screen: `updateSimBindingState`, see `docs/STATUS.md`; the
newsfeed settings got theirs on 28 December 2026 (News Settings). The four patches in `scripts/tdlib_patches` apply unchanged, one
after another: the third needs the second, so checking them one by one fails.
armv7 `__TEXT` 0xecc000 → 0xee4000, 1.1 MB below 16 MB. On the iPod touch 4 (iOS
6.1.6, 27 December 2026) over the database of 1.8.72: signed in 1 s after launch,
`connectionStateReady`, chats, history and new messages arrive. `getNewsfeed`
answers 403 `PREMIUM_ACCOUNT_REQUIRED` to the free account there, so the feed's
rows were not seen on 1.8.73. arm64: the dev build links; not run on a device.

### 1.8.70

`tdlib/td` at `03220f6` (TDLib 1.8.70, 16 November 2026), up from `9d92b49`
(1.8.69). Schema: `inputStoryAreaTypeFoundVenue` removed (never sent here);
the TON wallet amounts (`messageTonWalletTransfer.amount`, `tonWallet*.gram_amount`,
`tonWalletTransaction.fee_amount`, …) moved from int53 to int64, so the JSON now
carries them as strings: `TGServiceMessageText` reads them with `longLongValue`,
which takes either, and `testTonWalletTransfer` feeds the string form.
`replyToCallbackQueryWithEphemeralMessage` answers a `message` instead of `ok`;
the dev store only checks for `error`. `toggleSupergroupIsForum` gained
`has_forum_sidebar`, left out (false). The 38 new fields are triaged in
`scripts/tdlib_fields.txt`.

The kinds of each union the app tells apart are kept the same way by
`scripts/lint_kinds.sh` in `scripts/tdlib_kinds.txt`: on 18 December 2026 every
kind is triaged (62 `todo`, 194 `skip`, none `open`), and four unions (InternalLinkType, LinkPreviewType,
StarTransactionType, PollMedia) are read through shared fields.

`scripts/lint_tdtypes.sh` also fails on a key inside a literal request
(`@{@"@type" : @"name", ...}`) that the scheme's `name` does not have. TDLib
drops unknown keys without an error, which is how sends into a forum topic
(`message_thread_id` after the move to `topic_id`) and drafts
(`input_message_text` after `content`) broke without a trace; 24 such keys
were found on 18 December 2026.

Checked on 18 November 2026: host suite 2643/2643, every `scripts/lint_*.sh`,
`check_release.sh`, `make -j8`, `make -j8 DEV=1`; `scripts/emu.sh test` reaches
`authorizationStateReady` and `connectionStateReady` and draws the chat list.
Not yet run on a real device.

The armv7 dylib's `__TEXT` grew from 0xfb4000 to 0xfec000: 80 KB left under
the 16 MB Thumb branch limit `build_tdlib_dylib.sh` enforces. The next TDLib
update will likely not fit without trimming the build.

### armv7 dylib size

TDLib ships as the armv7
`libtdjson.dylib` from `scripts/build_tdlib_dylib.sh`. Its `__TEXT` has to stay
under 0x1000000: a Thumb BL reaches ±16 MB and the armv7 linker inserts no branch
islands. The script refuses a larger candidate.

`-dead_strip` and the `td_*` export list were already on (TDLib's own CMake on
Apple). What was not: `CMAKE_BUILD_TYPE=MinSizeRel` appends `-Os` after
`CMAKE_CXX_FLAGS`, so the flags the script passed never decided the level. The
per-config flags now carry only `-DNDEBUG`, the script passes `-Oz`, and
`-ffile-prefix-map` drops the checkout path from the 569 `__FILE__` strings, so
the size no longer depends on where the tree lives.

| Build | `__text` | `__cstring` | `__TEXT` vmsize | Below 16 MB |
|---|---|---|---|---|
| `-Os` (before) | 15 022 264 | 1 196 090 | 0xfbc000 | 272 KB |
| `-Oz` + prefix map | 12 927 760 | 1 126 026 | 0xdac000 | 2.3 MB |

Measured on 1.8.69 (`9d92b49`), before the 1.8.70 merge: 0xfec000 was
reported for 1.8.70 at `-Os`, a clean `-Os` build of 1.8.69 measured 0xfbc000.
1.8.70 at `-Oz`, built after the merge: 0xdd4000, 2.2 MB below 16 MB.

The default build since 18 November 2026 cuts further (TDLib 1.8.70, armv7 `__TEXT`):

| Build | `__TEXT` | Below 16 MB |
|---|---|---|
| `-Os` everywhere | 0xfec000 | 80 KB |
| `-Oz` | 0xdd4000 | 2.2 MB |
| `-Oz`, `STRIP_LOG=1`, ThinLTO | 0xc10000 | 3.9 MB |
| that, hot libraries at `-O2` | 0xf1c000 | 0.9 MB |
| that, hot libraries at `-Os` (default) | 0xc98000 | 3.4 MB |

`STRIP_LOG=1` compiles TDLib's logs above ERROR out (594 KB with `STRIP_LOG=2`
alone); the app runs TDLib at verbosity 1, so nothing printed is lost, but the
dev "verbose" switch now shows errors only. ThinLTO (`TD_ENABLE_LTO`) took
1.23 MB. The hot libraries (`scripts/tdlib_hot.cmake`: tdutils, tdactor,
tdnet, tddb, sqlite, mtproto, the JSON API) go back to `-Os` for speed through
`CMAKE_PROJECT_INCLUDE`, so the submodule is not patched; tdcore (12.5 MB of the
16 MB of code before dead stripping) stays at `-Oz`. On the iPod touch 4, two
bench runs each on the same chat: warm chat scroll 26% and 55% dropped frames
with the default build, 37% and 79% with `-Os` everywhere; opening the chat 43%
and 51% against 44% and 66%. TDLib's threads use 0.2-0.6 s of a 9 s scroll, so
the level shows in size, not in frames; the run-to-run spread on one build is
twice the difference between builds. Signed in, `connectionStateReady` and the
history loaded on the iPod with the default build. `scripts/emu.sh test` with the `-Oz` dylib in the
IPA: `authorizationStateReady`, signed in, `connectionStateReady`, no crash in
the syslog. Not yet checked on a real device; `-Oz` may cost CPU on the A4.
`TD_OPT=-Os scripts/build_tdlib_dylib.sh` builds the old level for comparison.

---

## Testing: feature × device matrix

Run `scripts/devrun.sh` for device-side checks. Host suite: `make -f tests/Makefile test`.

---

## Host tests on Linux

`scripts/linux_setup.sh` builds GNUstep with clang's runtime into `build/gnustep`
(about 15 min, once). `python3 scripts/linux_test.py [TestFile.m …]` then compiles
the `tests/Makefile` client sources against it plus the shims in `tests/linux`,
links one binary per test file and runs it under its own Xvfb. Second runs rebuild
only what changed. The Mac `make -f tests/Makefile test` stays the reference: a
red file that is green on the Mac is a platform gap, not an app bug.

Current state: 102 of 115 test files pass, and every file builds.
`main_client.mm` is one translation unit, so a file that leans on a stand-in an
earlier file declared is rebuilt with every file before it, in the Mac order,
and run alone through `TG_TEST_CLASS`. Without the private `tg_config.h` the
example's values stand in and `tg_api_key.h` is generated from them. The 13
that fail do so on GNUstep behaviour, not app logic: NSJSONSerialization number
types (TGJson, TGClientTier3Audit), binary plist writing (TGLocalization), Opal
bitmap rendering (TGPattern, TGMediaVeilBlur, TGMessageCellFactory custom emoji
rects), ICU-less diacritic folding (TGUIFormat, TGScreenLogic country search),
a main-queue notification observer that GNUstep runs later and Apple runs inline
(TGCustomEmojiStore), URL parsing of `socks` links (TGClientFolders), the
account data root (TGClientAccountSlots), `phoneNumberInfoSync`
(TGClientAuthFunctions) and a weak-reference timing under libobjc2
(TGObservers).

UIKit itself does not run here. Chameleon (UIKit over AppKit) type-checks 90 of
its 112 files against GNUstep and libs-quartzcore, but its window bridge needs
layer-backed NSViews, which GNUstep's AppKit does not have; UIKit behaviour
stays with the emulator (`scripts/emu.sh`) and the device.

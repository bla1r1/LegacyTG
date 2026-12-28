# LegacyTG Feature Status Matrix
Unified status of Telegram feature parity on legacy iOS (iOS 6.0–12.5.7).
States: `done` (matches official client), `partial` (partially implemented), `missing` (not yet implemented), `dev-only` (gated under `TG_DEV`), `n/a` (cannot be built in a third-party client).

### Overall Summary
- **TDLib version:** `1.8.73` (`61f2c63ee`) — `1029 / 1147` `td_api` functions called (90%), `162 / 207` updates acted on (78%)
- **Done:** 958
- **Partial:** 2
- **Missing:** 14
- **Dev-only:** 13
- **n/a:** 132
- **Total tracked features:** 1119

---

## Chat List & Folders

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| First paint from a saved snapshot | `done` | ``Features/ChatList/TGChatListViewController.m`` | `loadChatSnapshot` draws the previous list before `loadChats` answers. |
| `loadChats` retry | `done` | ``Core/Client/Chats/TGClient+Chats.mm`` | Up to 12 attempts, then the cached list stays. |
| Live list update | `done` | ``src/Features/ChatList/Core/TGChatListLifecycle.m`` | `onChatsChanged` reloads and re-sorts using TDLib order. |
| Row count and title | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Header rows (Saved Messages, archive) plus visible chats. |
| Unread count badge | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Compact "99+"; muted chats use the muted colour. |
| Mention badge | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Separate "@" badge. |
| Blank badge for marked unread | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | A marked-read chat with zero messages shows an empty badge. |
| Reaction badge | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `unreadReactions` and the last message reaction summary feed the compact trailing badge. |
| Poll-vote badge | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `unreadPollVotes` and the poll total draw as "Poll · N". |
| Compact counts ("99+") | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `TGChatListStore compactBadgeTextForCount:` caps at 99+. |
| Pinned mark beside a badge | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Pin and unread count both draw; geometry keeps them apart. |
| Pinned row tint | `done` | ``src/UI/Rows/TGChatRowCell.m`` | A pinned row keeps the card plate behind it; the theme repaint follows the row flag. |
| Secret chat row | `done` | ``src/UI/Rows/TGChatRowCell.m`` | Green padlock and green name, as official. |
| Muted speaker | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Mute icon after the title. |
| Online dot on the row | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Shown when the chat row says the peer is online. |
| Emoji status after the title | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Custom emoji picture, skipped for Saved Messages. |
| Verified and Premium marks beside the title | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `TGChatRowCell` draws verified badge and premium star badge. |
| Story ring on every row avatar | `done` | ``src/UI/Rows/TGChatRowCell.m`` | TGChatRowStoryRingImage draws accent/gray ring around avatar when storyRing is set. |
| Avatar or initials | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Downloaded photo, Saved Messages glyph, or stable initials. |
| Preview text | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `previewText`, sender prefix, two lines. |
| Draft preview | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Draft wins over the last message and is coloured destructive. |
| Typing preview with sender name | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | A group action is prefixed with the sender name from `updateChatAction`. |
| Delivery ticks on your last message | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Sent/read ticks, or the failed mark from `TGSendStore`; a pending last message still has no clock. |
| Photo/video thumbnail in the preview | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `TGChatListStore` downloads and caches the smallest preview file; the cell draws it or falls back to the kind glyph. |
| Content-type glyph in the preview | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Photo/video/voice/sticker/file/poll/location/contact/call/gift map to a TGIcons glyph. |
| Date of the last message | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | `TGChatDate` keeps today as a clock. |
| Folder tags on the row | `done` | ``Core/Client/Chats/TGClient+ChatFolders.mm`` | `chat_lists`/`folderIds` are copied and the folder names ride in the compact trailing badge. |
| Forum row names its latest topics | `done` | ``Features/ChatList/Core/TGChatListTable.m`` | Forum rows lazily fetch top 3 topics via `forumTopicsForChat:` and display their names (`Topic 1 · Topic 2 · Topic 3`) as the preview line. |
| Archive row with unread and story states | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Archive row lists titles, muted unread count (`TGChatListArchiveUnread`), and archived-story ring (`TGChatListArchiveStoryRing` -> `TGRowChatStoryRing`). |
| Archive screen with its own More menu | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Archive navigation bar shows `TGBarRoleMore` (`archiveMoreTapped`): Select Chats, Mark All as Read, Archive Settings; Done while editing. |
| Stories strip | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Horizontal story rings above the first chat. |
| My Story first tile | `done` | ``src/UI/Rows/TGStoryStripRowCell.m`` | Draws an accent/seen story ring around the own avatar when active own stories exist (`TGStoryTileShowsRing`), or the plus badge when none exist. |
| Story tile hold menu | `done` | ``src/Features/ChatList/Core/TGChatListReload.m`` | Hide from row / move to main. |
| Collapsed story beside the title | `done` | ``src/Features/ChatList/Core/TGChatListLifecycle.m`` | First active story appears once the strip scrolls off. |
| Edit mode selection | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Checkmarks, Select All, count. |
| Bulk pin / read / mute / archive / delete | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Toolbar actions apply to every selected chat. |
| Drag pinned chats | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Only pinned rows get a move handle; writes the whole pinned list. |
| Hold menu | `done` | ``Features/ChatList/TGChatListViewController+Actions.m`` | `TGChatListHoldMenuItems`: Add to Contacts (non-contact private), Pin/Unpin (+ Move Up/Down), Mute/Unmute, Mark as Read/Unread, Add to / Remove from Folder, Select, Archive/Unarchive, Delete/Leave. |
| Swipe actions on iOS 8+ | `done` | ``Features/ChatList/TGChatListViewController+Actions.m`` | Trailing swipe shows 3 buttons (Delete/Leave, Mute/Unmute, Pin/Unpin/Unarchive); leading swipe on iOS 11+ shows Read/Unread. |
| Delete with undo window | `done` | ``Features/ChatList/TGChatListViewController+Actions.m`` | Row returns if the snackbar is not committed. |
| Compose sheet | `done` | ``src/Features/ChatList/Core/TGChatListCompose.m`` | The pencil opens New Message with New Group and New Channel above the contacts and their search. |
| Join a chat or folder by link | `done` | ``src/Features/ChatList/Core/TGChatListCompose.m`` | Resolves invite links and folder links. An invite link shows the chat's card first (`UI/Overlays/TGJoinSheet.m`); paid subscription links are not supported. |
| Saved Messages row | `done` | ``src/Features/ChatList/Core/TGChatListReload.m`` | `headerRows` adds the Saved Messages row and the tap opens it. |
| Empty state | `done` | ``src/Features/ChatList/Core/TGChatListReload.m`` | "You have no conversations yet", or "All of your chats are archived." when only the archive has chats. |
| Network state as the title subtitle | `done` | ``src/Features/ChatList/Core/TGChatListLifecycle.m`` | Connection state draws under the title with an animated `TGSpinnerMake()` indicator (`TGChatListShouldShowSpinner`) and disappears on ready. |
| Proxy and lock marks in the title row | `done` | ``src/Features/ChatList/Core/TGChatListLifecycle.m`` | Passcode lock and enabled-proxy mark (`TGChatListHasEnabledProxy`, taps to `TGSettingsPageProxy`) sit beside the title. |
| Header hierarchy | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Expanded stories and search bar sit in `tableHeaderView` and park above the fold via `TGChatListParkOffset`; folder strip pins in section 0 header. |
| Unread badge on the Chats tab | `done` | ``App/RootViewController.m`` | `TGChatListStoreChangedNotification` updates the Chats tab badge. |
| Folder list on the title chevron | `done` | ``Features/ChatList/TGChatListViewController+Actions.m`` | Lists folders plus "Mark All Read". |
| Folder tabs with counts | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Folder pills show per-folder unread counts (`TGChatListFolderUnreadCount`, `TGChatListFolderPillTitle`), keep scroll (`TGFolderStripOffset`), and hold opens Edit/Delete Folder. |
| Folder bar stays pinned and capsule-selected | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Folder pill strip lives in sticky `viewForHeaderInSection:0` so it stays pinned above the scrolling list. |
| Title stays "Chats" | `done` | ``src/Features/ChatList/Core/TGChatListLifecycle.m`` | Title remains "Chats" (or "Archived Chats") across folder switches. |
| Long-press folder reorder | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Drags the strip and persists the order. |
| Create / rename / delete folders | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Create, rename, add/remove chats, counts, icons, delete. |
| Folder edit/delete in the strip | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Stationary long-press on a folder pill opens `showFolderMenuForId:title:fromView:` with Edit Folder and Delete Folder. |
| Recommended folders | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Suggested folders can be created. |
| Archive appears once | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | No Archived pill: the archive is only the row at the top of All, as official. |
| Pull-down search field | `done` | ``src/Features/ChatList/Core/TGChatListFolders.m`` | Opens on the stories row; the field appears on pull. |
| Local title search | `done` | ``Features/ChatList/TGChatListViewController+Search.m`` | Case-insensitive title match, instant. |
| Message search from the field | `done` | ``Features/ChatList/TGChatListViewController+Search.m`` | `searchMessages:` results are appended below title hits. |
| Global search screen | `done` | ``Features/ChatList/TGChatListViewController+Search.m`` | All, Chats, Channels, Apps, Posts, Messages, Media, Links, Files, Music, Voice and Downloads (`TGSearchScope`). |
| Search results use real rows | `done` | ``src/Features/ChatList/TGSearchViewController.m`` | Chat hits render as full `TGChatRow` / `TGChatRowCell` rows with preview, date, avatar and unread badge; messages use `TGMessageResultRow`. |
| Search filter bar at the bottom | `done` | ``Features/ChatList/TGSearchViewController.m`` | Scope `UIToolbar` (`TGBarSegments` + Filters) pins at the bottom of the navigation view with matching bottom table inset. |
| Search tokens for archive, folder, peer and date | `done` | ``Features/ChatList/TGSearchViewController.m`` | Search Filters sets archive, folder, peer and date (today / 7 / 30 days) tokens; the query honours them. |
| Downloads shortcut in search | `done` | ``Features/ChatList/TGSearchViewController.m`` | Downloads scope pill routes to Downloads page in Settings. |
| Header notice panel | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | `TGChatListNotice` puts the first suggested action (Protect Your Account, Premium expiring) above the list, with hide. |
| Real peek on hold | `done` | ``UI/Controllers/TGPresent.m``, ``Features/ChatList/TGChatListViewController+Actions.m`` | Holding a chat row shows a themed peek preview card (title + latest message) directly above the action menu via `TGPresent showChatPeekMenu:`. The card gives way to a long menu, down to its title row (`TGChatPeekHeight`). |
| Group preview with an author prefix stays one line | `done` | ``src/UI/Rows/TGChatRowCell.m`` | The author takes the first preview line and the text the second (`TGChatRowPreviewPrefix`), so the text never wraps back under the name. |
| Archive intro pages | `done` | ``Features/ChatList/Core/TGChatListReload.m`` | Dedicated Archived Chats empty state with explanatory subtitle (no Start Messaging button). |

## Chat & Composer

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Composer above the keyboard and panels | `done` | ``Features/Chat/Core/TGChatViewLayout.m`` | Every layout pass places the bar from `composerLift` (keyboard, emoji panel or bot keyboard height); the keyboard's height is what it covers of the view, so landscape is right too. On iOS 7 a later layout pass had put the bar back behind the keyboard. Checked turning an iPhone 4S (iOS 7.1) with each open. |
| History load, 60 messages | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | `historyForChat:limit:60` fills the table on open. |
| Older paging | `done` | ``src/Features/Chat/Core/TGChatViewDocumentDelegate.m`` | Scrolling up prepends 60-message pages and keeps the offset. |
| New messages live | `done` | ``src/Features/Chat/Core/TGChatViewLayout.m`` | `onNewMessage` appends and reloads when away from the bottom. |
| Date separators | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | One separator row per calendar day, formatted by `TGDayTitle`. |
| Unread divider | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | Captured once on open and inserted at the first unread message. |
| Album grouping | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Albums collapse to one row with a 2×2 collage and `+N` for the rest. |
| Jump to bottom / unread | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | The down arrow with the unread count, and above it one button each for unread mentions, reactions and poll votes with their own badges; each goes to the oldest unread one (`searchMessagesFilterUnread*`). |
| Jump to date | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Calls `messageAtDate:` and scrolls there. |
| Scroll to replied / pinned message | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Loads history around the id when outside the window and flashes the row. |
| Floating date while scrolling | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | Shows the day of the top visible row and fades it. |
| Group sender name and avatar | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | Name is colour-mapped per sender; avatar follows the run start. |
| Member tag under the sender | `done` | ``src/Features/Chat/Rendering/TGMessageRowLayout.m`` | At the end of the name line: a purple pill for the owner, a green one for an administrator, a grey word for a member's tag. |
| Incoming/outgoing bubble colours | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | Fill comes from `bubbleMineColour` / `bubbleTheirsColour`; tails are always hidden. |
| Time and "edited" stamp | `done` | ``Features/Chat/Rendering/TGChatViewController+Layout.m`` | `TGMessageStamp` puts "edited" after the clock. |
| Sent/read ticks | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | `TGTickKindFor`: read when the id is at or below the chat's last read outbox id, Saved Messages always read; the baked sticker stamp is keyed on the same kind. |
| Sending clock | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | `sending` replaces the ticks with a clock. |
| Failed delivery mark | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | Error glyph from `TGSendStore`; tap on the bubble resends and the hold menu keeps Retry. |
| Reply block and swipe-to-reply | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | Quote strip draws author and text; pan on a bubble starts a reply. |
| Reply with a chosen quote | `done` | ``Core/Client/Messages/TGClient+Messages.m`` | Quote action in hold menu pre-fills compose banner and passes `inputTextQuote`. |
| Forward attribution line | `done` | ``Features/Chat/Rendering/TGChatViewController+Layout.m`` | "Forwarded from …" is drawn above the body. |
| Link preview card | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | The picture comes from `type.photo` (articles, apps, chats), an embedded player's `thumbnail`, a video's `cover`, else the video, GIF, document or round-video thumbnail; ≤ 640 px side. Video, GIF and player links had none before. Test: `TGMessageParserTests.testLinkPreview_PictureFromThumbnailsAndCovers`. Not checked on a device. |
| Spoiler text reveal | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | Per-message reveal set drives `TGAttributedMessageTextRevealing`. |
| Reaction chips under a bubble | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | One reactor shows their face; more show emoji and count. Under an own message they sit at the bubble's right edge (`TGReactionChipsShift`). |
| Reaction picker and send | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Bar sends `addMessageReaction`; holding a reaction makes it default. |
| Custom emoji in text | `done` | ``Features/Chat/Views/TGMessageLayout.mm` (`TGCustomEmojiSpacer`, `TGCustomEmojiRectsCoreText`)` | Picture inline on iOS 7+; on iOS 6 a clear "@" holds the place and the picture is drawn over it from CoreText's layout. Fixed 18 November 2026 on the iPod touch 4, Paul Durov's channel: pictures sat lines above or below their places in long posts. Three causes: the body frame was up to 18 pt wider than the width the text was measured at (UILabel centred the shorter text), CoreText got the label's UIFont, which iOS 6 does not bridge, and laid the text out in 12 pt, and the em space that stood in for the emoji hung past the margin in UIKit but wrapped in CoreText. Animated through the sticker pipeline where stickers animate, up to 3 per bubble; animation not yet checked on the 4S. Tests: `TGMessageRowLayoutTests.testWideBubble_BodyKeepsTheWidthItWasMeasuredAt`, `TGMessageCellFactoryTests.testCoreTextFonts_TurnsAForeignFontIntoACTFont`, `testCustomEmojiSpacer_IsNotWhitespace`; the line agreement between UIKit and CoreText is device-only, checked by screenshot. |
| Composer text field and send | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Trimmed text goes through `TGSendStore sendFormattedText:…`; the store owns the send and its state. |
| Markdown send | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | `markdownParsed:` keeps the typed markup as entities and the store sends the formatted record. |
| Formatted send/edit interface | `done` | ``Core/Stores/TGSendStore.mm`` | `sendFormattedText:…schedulingState:` and `editMessageText:…formattedText:` own the request and track the result. |
| Send custom emoji ids | `done` | ``Core/Model/TGComposerText.m`, `Features/Chat/Composer/TGChatViewController+Input.m`` | `TGComposerText` keeps the ids; Send goes through `parseMarkdown` and `sendFormattedText`; seen on the 4S in Saved Messages on 7 November 2026. |
| File and music picker | `done` | ``Features/Chat/Views/TGAttachSheet.h`` | File uses `UIDocumentPicker` on iOS 8+, music uses `MPMediaPickerController` and exports to .m4a; both send through `TGSendStore` with `inputMessageDocument` / `inputMessageAudio`. |
| Attach sheet | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Gallery, camera, location, contact, checklist, quick reply, dice, ephemeral. |
| Pick photo / video / album | `done` | ``Features/Chat/Actions/TGChatViewController+Attachments.m`` | Picker accepts images and movies; multi-select sends an album. |
| Voice recording and send | `done` | ``src/Features/Chat/Composer/TGChatAudioVoice.m`` | Hold-to-record, pause, waveform, `sendVoiceAtPath:`. |
| Round video note record/play | `done` | ``src/Features/Chat/Composer/TGChatAudioVoice.m`` | `TGVideoNoteRecorder` writes the file; bubble plays it in a circle. |
| Sticker and GIF send | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Panel picks send `sendStickerWithFileId:` / `sendAnimation:`. |
| GIF caption | `done` | ``Core/Stores/TGSendStore.mm`` | `sendAnimation:caption:` sends the composer text as `inputMessageAnimation.caption`. |
| Custom emoji in the emoji panel | `done` | ``Features/Chat/Views/EmojiPanel/TGEmojiPanelTabs.m`` | As official, no tab of their own: the installed packs follow the standard emoji groups (Smileys, Animals, Food, …; Telegram's emotion categories are for search only, not the feed) in the Emoji tab's one feed, and the strip carries each pack's first emoji after the category icons. Without Premium only Saved Messages takes them. |
| Reply | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Sets reply target and opens the composer. |
| Forward | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Single and batched forwards through `TGForwardPicker`. |
| Forward options and hide author/caption | `done` | ``Features/Chat/TGForwardPicker.m`` | Options sheet in forward picker: toggle hide sender name (`send_copy`) and remove media captions (`remove_caption`). |
| Share into a forum topic | `done` | ``Features/Chat/TGForwardPicker.m`` | Picker prompts for forum topic (`topic_id`) when forwarding to a forum supergroup. |
| Edit text | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Prefills with `getMarkdownText` result, then `editMessage:text:`. |
| Edit caption | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | `editCaption:ofMessage:inChat:` when the original has a photo or document. |
| Replace photo | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Picks a new image and keeps the message id. |
| Delete for me / for everyone | `done` | ``Features/Chat/Selection/TGChatViewController+Selection.m`` | One sheet chooses revoke or local delete. |
| Copy text and copy link | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Copy uses the flattened caption/text; Copy Link uses the t.me link. |
| Multi-select mode | `done` | ``Features/Chat/Selection/TGChatViewController+Selection.m`` | Checkboxes, count title, Delete and Forward toolbar. |
| Copy in multi-select | `done` | ``Features/Chat/Selection/TGChatViewController+Selection.m`` | Three buttons: Delete, Copy, Forward. Copies joined text to generalPasteboard with snackbar notice. |
| Pin / unpin a message | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | `pinChatMessage` / `unpinChatMessage`. |
| Pinned banner and Unpin All | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Banner loads the pinned message; hold offers `unpinAllMessagesInChat`. |
| Pinned message list | `done` | ``src/Features/Chat/TGPinnedMessagesViewController.m`` | Pinned messages sheet with jump to message, individual swipe-to-unpin and Unpin All. |
| Search in chat | `done` | ``Features/Chat/Search/TGChatViewController+Search.m`` | Text, media, sender, and date filter chips with `searchChatMessages`. |
| Search result opens the message | `done` | ``Features/Chat/Core/TGChatViewTaps.m`` | Tapping a search result exits search and scrolls to the message via showMessageId:. |
| Scheduled send | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Long-press Send offers a time or "When Online". |
| Scheduled queue screen | `done` | ``Features/Chat/TGScheduledViewController.m`` | Lists, reschedules and deletes scheduled messages; each row has its send time or "Scheduled until online" and its repeat, and a new time keeps the repeat. |
| Repeated scheduled message | `done` | ``Core/Stores/TGMessageStore.m`` | `scheduledAtDate:repeatPeriod:` and the composer's Repeat row carry the period. |
| Silent send | `done` | ``Core/Stores/TGSendStore.mm`` | `sendText:...silent:` and the hold sheet's Send Without Sound build `messageSendOptions`. |
| Drafts | `done` | ``src/Features/Chat/Core/TGChatViewLayout.m`` | Typed text is written with `setDraft:` and restored on reopen. |
| Suggest a post | `partial` | ``src/Features/Chat/TGSuggestPostViewController.m`` | In a channel's direct messages: price in Stars and time, kept in the draft. An administrator suggests from the topic's page. Sending one is not checked on a device. |
| Remote "draft stopped" | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Shows a snackbar and clears the field when TDLib names the same text. |
| Send typing action | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | One `sendChatAction` per 4 s. |
| Show typing in header | `done` | ``src/Features/Chat/Core/TGChatViewLayout.m`` | `onChatAction` drives the subtitle and an animated dot cycle. |
| Translate a message | `done` | ``Features/Chat/Actions/TGChatViewController+MessageSheets.m`` | `translateText` result is shown in a sheet. |
| Translate the whole chat | `done` | ``Features/Chat/Rendering/TGChatViewController+Translation.m`` | When TDLib marks the chat `is_translatable`, the bar over the history says "Translate to <language>"; on, every text message is swapped for `translateMessageText` in the reader's language until "Show Original"; the X calls `toggleChatIsTranslatable` off and says the bar is hidden. Translated text loses its entities. |
| Message Info / statistics | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Info sheet plus per-message interaction graph. |
| Viewed by / who read | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | "Viewed by N" opens the reader list or Telegram's refusal. |
| Protected content | `done` | ``Features/Chat/Selection/TGChatViewController+Selection.m`` | Copy/Forward disabled in a protected chat and the viewer checks `can_be_saved`. |
| View-once and timer media | `done` | ``Features/Chat/Composer/TGChatViewController+MediaCells.m`` | Blurred veil, one open, `openMessageContent`, no save/share. |
| Paid media preview | `done` | ``Features/BotsPayments/TGStarsCheckout.m`` | Tapping the veil asks getPaymentForm, then official's "Confirm Your Purchase" ("Do you want to unlock 2 photos in X for N Stars?", Confirm and Pay) and sendPaymentForm; too few Stars shows "N Stars Needed" with Get Stars to the Stars page. A card (non-Stars) invoice is refused with a sentence: its provider form needs TLS iOS 6-8 lacks. Host-tested; not paid on a device. |
| Polls | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Vote, multi-answer, quiz, retract, voters, close, statistics. The latest voters' pictures stand after "Public Poll" and beside each answer. |
| Poll creation | `done` | ``Features/Chat/TGPollComposeViewController.m`` | Attach menu → Poll opens official's New Poll as a modal form: question and description, growing options with the count footer, Show Who Voted, Multiple Answers, Adding Options, Revoting, Shuffle, Set Correct Answer with an explanation, Limit Duration (Duration from 1 h, 3 h, 8 h, 1 day, 3 days or a Custom "Poll Ends" date; Hide Results until it closes); "Discard Poll?" on Cancel. Add Media on the question and on each option offers Gallery (photo or video), File (iOS 8+, otherwise the row says so) or Location (one fix through `TGOneShotLocation`), with Replace / Delete; in a channel, Restrict to Subscribers and Limit by Country with Allowed Countries. The right answer is picked in a row of checks, not a circle inside the option field. Sent a poll and a quiz from the iPod touch 4. |
| Quiz explanation media | `done` | ``Core/Model/TGMessageContentInteractive.m``, ``Features/Chat/Rendering/TGChatViewController+ServiceCells.m`` | `pollTypeQuiz.explanation_media` is preserved and tappable from the quiz explanation. |
| Poll option links | `done` | ``Core/Model/TGMessageContentInteractive.m`` | Option entities are preserved and rendered via `TGAttributedMessageText`. |
| Poll vote timestamps | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | The voter sheet shows each vote time. |
| Checklists | `done` | ``Features/Chat/Rendering/TGChatViewController+ServiceCells.m`` | Tasks toggle and `+ Add a Task` appends inline from the bubble via `addChecklistTasks`. |
| Cards (invoice/gift/game/story/group call) | `done` | ``Features/Chat/Rendering/TGChatViewController+Payments.m`` | Card draws with its button: an invoice's Pay goes to the Stars checkout, a video chat's Join opens the group call screen, Play asks for the game. |
| Bot reply keyboard | `done` | ``Features/Chat/Composer/TGChatViewController+Bots.m`` | Keyboard rows/one-time/placeholder are drawn and send text. |
| Bot inline buttons | `done` | ``Features/Chat/Composer/TGChatViewController+Bots.m`` | Web App keys open the Mini App screen; Buy goes to the Stars checkout, a game button asks for the game's page (callbackQueryPayloadGame), a password button asks for the 2-Step Verification password and sends callbackQueryPayloadDataWithPassword. |
| Inline bot mode (`@bot query`) | `done` | ``Features/Chat/Composer/TGChatViewController+Bots.m`` | Debounced `@bot query` queries inline results via `getInlineQueryResults`, presents floating strip and sends via `sendInlineQueryResult`. |
| Bot Web Apps | `done` | ``src/Features/BotsPayments/TGWebAppLauncher.m``, ``src/UI/Controllers/TGWebAppViewController.m`` | Mini Apps open on their own screen (`TGWebAppViewController`) and route through `TGWebTLSProtocol` (OpenSSL 1.1.1w TLS 1.2/1.3 + Mozilla CA bundle) on iOS 6-8, system TLS on iOS 9+. Verified on iPod touch 4 (iOS 6.1.6): `webappcontent.telegram.org/demo` loaded with HTTP 200, TTFB 156-691 ms, JS bridge + Main/Secondary buttons active. |
| In-app web browser | `done` | ``src/UI/Controllers/TGBrowserViewController.m``, ``src/Core/Network/TGWebTLSProtocol.m``, ``src/Core/Network/TGWebTLSClient.m``, ``src/Core/Network/TGHTTPParser.c``, ``src/Core/Network/TGWebCompatCSS.c``, ``src/Core/Network/TGWebCompatJS.c`` | Scoped `NSURLProtocol` over OpenSSL 1.1.1w (TLS 1.2-1.3, SNI, `X509_VERIFY_PARAM_set1_host`, bundled Mozilla CAs via `scripts/update_cacert.sh`), HTTP/1.1 keep-alive pool, chunked/Content-Length, gzip/deflate, redirects (max 10), `NSHTTPCookieStorage`, `HTTPBodyStream` POST, cancellation. Includes a pure-C CSS/HTML/JS compatibility layer (`TGWebCompat`: unwraps `@layer`, resolves `var(--x, fallback)`, rewrites `clamp()`/`inset:`/modern `rgb()`, adds `-webkit-` flexbox/transform prefixes + grid fallback, injects ES5 polyfills for `Promise`/`fetch`/`URLSearchParams`/`IntersectionObserver`/`ResizeObserver` into `<head>`, strips SRI `integrity=`, and downlevels `const`/`let`, template literals, arrow functions, numeric separators and trailing commas). Enabled on iOS 6-8 by default; optional on iOS 9-12 via Settings > Data and Storage > Web Browser ("Modern JS & CSS"). Screen has Close, title/host, progress bar, vector `TGIcons` Back/Forward/Reload/Share/Open in Safari toolbar, More menu (Reload, Share, Copy Link, Open in Safari, font size), optional bottom Browser tab with address/search bar, Clear Cookies, and respects TDLib `getLinkWebBrowserType`. Missing: Bookmarks and Reading List. Verified on iPod touch 4 (iOS 6.1.6): `letsencrypt.org` (200, TTFB 691 ms, 65.6 MB RAM), `telegram.org` (200, TTFB 161-476 ms, 46 ms keep-alive reuse, 55.5-73.0 MB RAM), `www.wikipedia.org` (200, TTFB 601 ms, 78.7 MB RAM), and `webappcontent.telegram.org/demo` (200, TTFB 156 ms, themed blue buttons via resolved CSS variables); `arm64` IPA builds cleanly (iPhone 5s not connected on USB during run). |
| Ephemeral bot replies | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | `ephemeral_content` replaces the content and markup; the stamp says "Only you". |
| Rich message | `done` | ``Core/Model/TGMessageFlatten.m`` | Headings, paragraphs, lists and checklists, quotes, code, bold/italic/underline/strike/spoiler/link/mention entities, tables as "A \| B" rows with a bold header, the first photo or video still, related articles as button rows. |
| Rich text editor | `done` | ``Features/Chat/TGArticleComposeViewController.m`` | Attach menu → Article opens one editing surface (`TGRichEditorView`): Aa over the keyboard sets the paragraph's style from official's menu (Heading, Text, Quote, Pullquote, Code, Formula, Table with `\|` between cells, Bulleted, Numbered, Checklist), Add Media puts a photo or video between paragraphs, Link wraps the selection in a URL; ** __ ~~ \|\| ` and $formula$ work inside a line; Return continues a list and ends it on an empty item. Sent as inputMessageRichMessage (`TGRichComposer`); a Premium refusal offers "Remove Formatting?" / Send Without Formatting. Opens, types and shows the style menu on the iPod; a send needs Premium and is host-tested only. |
| AI Compose from composer | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | The AI button appears in the composer once the text is long enough (`TGChatComposerShowsAIEntry`) and opens the compose screen; Create with AI also sits in the Send hold menu. |
| Message effects | `done` | ``Features/Chat/Rendering/TGChatViewController+Effects.m`` | Holding Send in a private chat offers "Add an animated effect" (effect_id). A received or sent message's effect plays once over its bubble per chat visit; gated to the Full tier like premium sticker effects, so the iPod and other tiers show the message without it. |
| Time and date entities | `done` | ``UI/Format/TGUIFormat.m`` | `TGApplyDateEntities` swaps a `textEntityTypeDateTime` for the date in the reader's time at the sender's precision, or "in 5 minutes" for relative ones, drawn in the link colour. |
| Coloured bot buttons | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | Button style colours and the custom-emoji icon are drawn. |
| Secret chat | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | `use_secret_chats` is on. Padlock in the title; official's "invited you" panel with the four "Secret chats:" lines while empty; the composer hides while pending or closed. Checked on the iPod touch 4 against Telegram for macOS on 23 November. |
| Secret chat encryption key | `done` | ``Features/Profile/Core/TGProfileFields.m`` | Encryption Key row on the secret chat's profile, as official, with the 12x12 picture, hex and official sentence; the header menu keeps it too. |
| Secret chat self-destruct timer | `done` | ``Features/Chat/Rendering/TGChatViewController+Chrome.m`` | A timer button inside the secret chat's input field offers official's values (Off, 1-15 s, 30 s, 1 min, 1 h, 1 day, 1 week) through `setChatMessageAutoDeleteTime`; the profile's Auto-Delete row stays. |
| Secret chat screenshot notice | `done` | ``Core/Client/TGClient+Secret.m`` | iOS 7+ marks the messages on screen viewed with `messageSourceScreenshot` on `UIApplicationUserDidTakeScreenshotNotification`, which is how TDLib sends the notice. Until 7 December 2026 it sent `sendChatScreenshotTakenNotification`, which the scheme no longer has, so nothing reached the other side. iOS 6 has no screenshot event, so nothing is sent there. |
| Auto-delete timer | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Per-chat TTL from the profile menu. |
| Read on open and scroll | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Batched `viewMessages` marks what is visible. |
| Message links open in-app | `done` | ``Features/Chat/Actions/TGChatViewController+Attachments.m`` | `tg://` and `t.me` links route to a chat, message, profile, gift, setting or business chat, also when another app opens them. |
| Delete/forward from the list | `done` | ``Features/Chat/Selection/TGChatViewController+Selection.m`` | Local removal plus `deleteMessages:revoke:`. |
| Formatting menu | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Format sheet: Bold, Italic, Monospace, Strikethrough, Underline, Spoiler, Quote, Code. Markup is what `parseMarkdown` reads (`**`, `__`, `` ` ``, `~~`, `\|\|`, ```` ``` ````; italic and strikethrough used to insert single `*` and `~`, which stayed literal); Underline and Quote have no markup and ride as entities in `TGComposerText`, so the field does not show them before sending. |

## Message Types & Cards

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| messageText | `done` | ``Core/Model/TGMessageFlatten.m`` | Text with entities, spoiler reveal and custom emoji attachments is drawn by the bubble body. |
| messageRichMessage | `done` | ``Core/Model/TGRichMessageFlatten.m`` | Bubble keeps bold/italic/code/links/mentions and the first photo; a part ends in "Show more", which loads `getFullRichMessage` into the same bubble, as official. |
| messageAnimation | `done` | ``Core/Model/TGMessageFlatten.m`` | GIF bubble with cover, disc, autoplay gate and the media viewer. |
| messageAudio | `done` | ``Core/Model/TGMessageFlatten.m`` | Track bubble with artwork, waveformless row and the music player queue. |
| messageDocument | `done` | ``Core/Model/TGMessageFlatten.m`` | As official: a 44 pt disc, or a 74 pt picture when there is a preview, with the name and size. A tap downloads (the disc shows progress and the size reads "x / y"), a second one stops it, and a tap on a file that is here opens it. |
| messagePaidMedia | `done` | ``Core/Model/TGMessageFlatten.m`` | Blurred preview and "Unlock for N Stars"; a tap on the media or Unlock opens the Stars checkout. |
| messagePhoto | `done` | ``Core/Model/TGMessageFlatten.m`` | Sized thumbnail, caption above/below, spoiler veil, album collage, viewer. |
| messageSticker | `done` | ``Core/Model/TGMessageFlatten.m`` | WebP still, TGS/WebM playback, emoji fallback while the file loads. |
| messageVideo | `done` | ``Core/Model/TGMessageFlatten.m`` | Thumbnail, disc, inline player and viewer; Vintage uses the software decoder. |
| messageVideoNote | `done` | ``Core/Model/TGMessageFlatten.m`` | Round bubble, record/play, mute toggle. Under the circle: duration with the unplayed dot in one plate on the left, time and ticks on the right; plates rounded on iOS 7+ too. |
| messageVoiceNote | `done` | ``Core/Model/TGMessageFlatten.m`` | Waveform, duration, play/pause, speed, transcription line. |
| messageExpiredPhoto | `done` | ``Core/Model/TGServiceMessageText.m`` | "The photo has expired" service line; no tile remains. |
| messageExpiredVideo | `done` | ``Core/Model/TGServiceMessageText.m`` | Service sentence. |
| messageExpiredVideoNote | `done` | ``Core/Model/TGServiceMessageText.m`` | Service sentence. |
| messageExpiredVoiceNote | `done` | ``Core/Model/TGServiceMessageText.m`` | Service sentence. |
| messageLiveLocation | `done` | ``Features/Chat/Rendering/TGChatViewController+ServiceCells.m`` | Map card with time left, rotated heading arrow on pin, and 60 s foreground refresh (background updates gated to `Modern`+). |
| messageLocation | `done` | ``Core/Model/TGMessageFlatten.m`` | Static map card with coordinates and Open in Maps. |
| messageVenue | `done` | ``Core/Model/TGMessageFlatten.m`` | Map card with title and address. |
| messageContact | `done` | ``Core/Model/TGMessageFlatten.m`` | Contact card with name and phone; official MESSAGE / ADD / ADD CONTACT / VIEW CONTACT buttons by whether the user is on Telegram and in contacts. |
| messageAnimatedEmoji | `done` | ``Core/Model/TGMessageFlatten.m`` | Drawn through the sticker path; TGS/WebM animates, WebP stays still. |
| messageDice | `done` | ``Core/Model/TGMessageFlatten.m`` | The throw plays as its sticker animation; slot-machine reels and lever are not drawn. A lone emoji from `updateDiceEmojis` is sent as a dice, except in a secret chat. |
| messageGame | `done` | ``Core/Model/TGMessageFlatten.m`` | Attached content as official: a link-preview block, media first, title and description; Play comes from the bot keyboard. |
| messagePoll | `done` | ``Core/Model/TGMessageFlatten.m`` | Question, options, share bars, quiz marks, retract, voters, close, statistics. |
| messageStakeDice | `done` | ``Core/Model/TGMessageFlatten.m`` | The dice with the TON stake in its time plate and official's "X won / lost N TON" line under it. |
| messageStory | `done` | ``Core/Model/TGMessageFlatten.m`` | Forwarded story: "Forwarded Story / From: …" header over the story picture, a tap plays it. A mention is official's centred card with View Story. |
| `messageWidget` | `done` | ``Features/Chat/Rendering/TGChatViewController+RichMessages.m``, ``Core/Stores/TGStarsStore+Gifts.m`` | Card renders caption and Open; opening fetches `getWidgetPublicData`, injects `window.__tgWidgetPublicData`, and displays the HTML in `TGWebAppViewController`. |
| messageChecklist | `done` | ``Core/Model/TGMessageFlatten.m`` | Title, tasks and completed count; tapping toggles, Add Task appends. |
| messageInvoice | `done` | ``Core/Model/TGMessageFlatten.m`` | Link-preview block as official ("$X INVOICE (Test)" with no photo); Pay from the bot keyboard. Paid media stays a card. |
| messageCall | `done` | ``Core/Model/TGMessageFlatten.m`` | Official titles (Incoming / Outgoing / Missed / Cancelled, Video), status line "time, N minutes"; a call is startable from the call screen. |
| messageGroupCall | `done` | ``Core/Model/TGMessageContentInteractive.m`` | Card with state and duration; Join gated by device tier. |
| messageVideoChatScheduled | `done` | ``Core/Model/TGMessageCard.m`` | Card shows "Scheduled" with formatted `startDate`. |
| messageVideoChatStarted | `done` | ``Core/Model/TGMessageContentInteractive.m`` | Card "Ongoing"; Join gated by device tier. |
| messageVideoChatEnded | `done` | ``Core/Model/TGMessageContentInteractive.m`` | Card with "Ended" and the call duration. |
| messageInviteVideoChatParticipants | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming who was invited. |
| messagePollOptionAdded | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the option text. |
| messagePollOptionDeleted | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the option text. |
| messageBasicGroupChatCreate | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the creator and title. |
| messageSupergroupChatCreate | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the creator and title. |
| messageChatChangeTitle | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the old and new title. |
| messageChatChangePhoto | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | Sentence plus circular thumbnail of the new chat photo below the plate. |
| messageChatDeletePhoto | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChatOwnerLeft | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the departing owner. |
| messageChatOwnerChanged | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the new owner. |
| messageChatHasProtectedContentToggled | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence says whether protection is on. |
| messageChatHasProtectedContentDisableRequested | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence names the request state. |
| messageChatAddMembers | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the added names. |
| messageChatJoinByLink | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the joiner and link. |
| messageChatJoinByRequest | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChatJoinFromCommunity | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChatDeleteMember | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming who left or was removed. |
| messageChatAddedToCommunity | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChatRemovedFromCommunity | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChatUpgradeTo | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence about the supergroup upgrade. |
| messageChatUpgradeFrom | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the old group title. |
| messagePinMessage | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence; tapping jumps to the pinned message via `showMessageId:gone:`. |
| messageScreenshotTaken | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChatSetBackground | `done` | ``Core/Model/TGMessageCard.m`` | Official's centred card with the round preview (the colour itself for a colour wallpaper); View Wallpaper confirms and applies it for me. |
| messageChatSetTheme | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the theme emoji or name. |
| messageChatSetMessageAutoDeleteTime | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the new TTL. |
| messageChatBoost | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the boost count. |
| messageForumTopicCreated | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the topic name. |
| messageForumTopicEdited | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the rename or icon change. |
| messageForumTopicIsClosedToggled | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence says closed or reopened. |
| messageForumTopicIsHiddenToggled | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence says shown or hidden. |
| messageSuggestProfilePhoto | `done` | ``Core/Model/TGMessageCard.m`` | Official's centred service card with the round photo and View Photo; the "Set Photo" confirmation sets it. |
| messageSuggestBirthdate | `done` | ``Core/Model/TGMessageCard.m`` | Official's centred card with the date and View; the "Date of Birth" alert adds it. |
| messageCustomServiceAction | `done` | ``Core/Model/TGServiceMessageText.m`` | Draws the bot-supplied text as a service line. |
| messageGameScore | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the score and the game. |
| messageManagedBotCreated | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the bot. |
| messagePaymentSuccessful | `done` | ``Features/BotsPayments/TGPaymentReceiptViewController.m`` | Tap opens the Receipt: price parts, Tip, Total, Payment Method, Shipping Method, order info, Date (Stars: Total Paid, To, Transaction ID). |
| messagePaymentSuccessfulBot | `done` | ``Features/BotsPayments/TGPaymentReceiptViewController.m`` | Tap opens the same Receipt screen. |
| messagePaymentRefunded | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the amount. |
| messageGiftedPremium | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming giver, recipient and period. |
| messagePremiumGiftCode | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the code and period. |
| messageGiveawayCreated | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the prize and date. |
| messageGiveaway | `done` | ``Core/Model/TGMessageCard.m`` | Bubble with centred prize, who takes part, the channels to join (each opens), countries, winners count and date as official; Learn More reads the giveaway. |
| messageGiveawayCompleted | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with winner count. |
| messageGiveawayWinners | `done` | ``Core/Model/TGMessageCard.m`` | Card with winner count and a button for each of the first ten winners, the rest counted. |
| messageGiftedStars | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the star count. |
| messageGiftedGrams | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the Gram amount. |
| messageGiveawayPrizeStars | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the prize. |
| messageTonWalletTransfer | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with amount and sender. |
| `messageTonConnectRequest` | `n/a` | ``Core/Model/TGMessageCard.m`` | Card renders for display; TON Connect / external wallet signing is intentionally not supported on iOS 6 for security reasons. |
| messageGift | `done` | ``Core/Model/TGMessageCard.m``, ``Features/Chat/Views/TGMessageCardView.m`` | Official's centred service card: "Gift from / for …", animated artwork, the note or what became of the gift; View opens `TGGiftViewer`. |
| messageUpgradedGift | `done` | ``Core/Model/TGMessageCard.m``, ``Features/Chat/Views/TGMessageCardView.m`` | Centred service card with title and number, model, symbol, backdrop, and animated `modelStickerFileId` artwork. |
| messageRefundedUpgradedGift | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageUpgradedGiftPurchaseOffer | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the offer amount. |
| messageUpgradedGiftPurchaseOfferRejected | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messagePaidMessagesRefunded | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with message and star counts. |
| messagePaidMessagePriceChanged | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the new price. |
| messageDirectMessagePriceChanged | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the new price. |
| messageUnpaidMessagesAllowedByLink | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageChecklistTasksDone | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the completed count. |
| messageChecklistTasksAdded | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the added tasks. |
| messageSuggestedPostApprovalFailed | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the refusal. |
| messageSuggestedPostApproved | `done` | ``Core/Model/TGServiceMessageText.m`` | Tap opens the post. |
| messageSuggestedPostDeclined | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageSuggestedPostPaid | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with price; tap opens the post. |
| messageSuggestedPostRefunded | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageContactRegistered | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageUsersShared | `done` | ``Core/Model/TGMessageCard.m`` | Card with one user or a name list; Open goes to the profile. |
| messageChatShared | `done` | ``Core/Model/TGMessageCard.m`` | Card with chat title, username and photo; Open goes to the chat. |
| messageBotWriteAccessAllowed | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming the bot and the reason. |
| messageWebAppDataSent | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the button text. |
| messageWebAppDataReceived | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence with the button text. |
| messagePassportDataSent | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence listing the document types. |
| messagePassportDataReceived | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence. |
| messageProximityAlertTriggered | `done` | ``Core/Model/TGServiceMessageText.m`` | Sentence naming both people and the distance. |
| messageUnsupported | `done` | ``Core/Model/TGServiceMessageText.m`` | "This message is not supported by this app" service line. |
| Live and motion photos | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Media/TGMediaViewer.h`` | `content.video` reaches the row as `docId` with `livePhoto`; the viewer opens a live photo as its clip, played once over the full photo (`TGMediaViewerItem`). The bubble has no LIVE mark. Test: `TGMessageParserTests.testLivePhoto_ViewerPlaysTheClipOverTheStill`. Not checked on a device. |
| GIF caption | `done` | ``Core/Stores/TGSendStore.mm`` | Incoming captions draw and outgoing animations carry the composer caption. |
| Inline documents in rich text | `done` | ``Core/Model/TGRichMessageFlatten.m`` | `pageBlockDocument`/`Audio`/`VoiceNote` draw as the file name line in the bubble and reader. |
| Buttons inside rich messages | `done` | ``Core/Model/TGRichMessageFlatten.m`` | `pageBlockButtonRow` and `richTextButton` become inline button rows. |
| Links in poll options | `done` | ``Core/Model/TGMessageFlatten.m`` | Option entities are kept; links open on tap. |
| Poll option media | `done` | ``Features/Chat/Rendering/TGChatViewController+ServiceCells.m`` | Thumbnail for photo/video/animation/sticker, glyph for document, audio, location, link. |
| Poll vote timestamps | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | The voter list carries each vote's date from `pollVoter.date`. |
| Ephemeral bot replies | `done` | ``Core/Model/TGMessageFlatten.m`` | `ephemeral_content` replaces the regular content and keyboard, as TDLib asks. |
| Signed gift note | `done` | ``Core/Client/Account/TGClient+AccountSupport.m`` | The note reads the right text key. |
| AI summary block | `done` | ``Features/Chat/Rendering/TGChatViewController+RichMessages.m`` | Summarize turns the post into "AI Summary" with "Tap to see original text"; a tap restores it. |
| DateTime entity | `done` | ``Features/Chat/Views/TGMessageLayout.mm`` | `textEntityTypeDateTime` draws as a link and shows the local date. |
| Coloured bot buttons | `done` | ``Core/Model/TGMessageFlatten.m`` | Primary, danger and success styles colour the button. |

## Media, Stickers & Audio

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Emoji on iOS 7 | `done` | ``Core/Support/TGEmojiPictures.m`` | iOS 7's ImageIO crashed drawing the bundled emoji face through CoreText under load (the panel turned on a 4S), though each of its 3844 glyphs draws alone. There the face is read as bytes: `scripts/build_emoji_map.m` maps every Unicode 15.1 sequence to its glyph with macOS CoreText (flags, keycaps, skin tones, ZWJ), and messages, labels and the emoji panel show the glyph's PNG as a picture. The panel grid draws cached pictures, so a rotation no longer redraws hundreds of emoji. iOS 6 uses the same pictures and no longer measures through the face (B53); iOS 8 and later keep it. |
| Bundled emoji face | `done` | ``scripts/build_emoji_font.py`` | Apple's 'flip' glyphs (right-facing people) are stored as real mirrored PNGs and every PNG keeps only its drawing blocks; `TGEmojiFontTests` checks both. |
| Photo viewer | `done` | ``src/Features/Media/Core/TGMediaViewerChrome.m`` | Official layout: Back, name and date, More; below the caption, the album strip, Forward and Delete (Delete only when TDLib allows it). "2 of 5" under the bar. iOS 6 gets the system's black gloss bars, bevelled Back, metal knob and ringed play disc; iOS 7+ flat bars inside the safe area. Double-tap zoom, drag to close. |
| Video playback | `done` | ``src/Features/Media/Core/TGMediaViewerVideo.m`` | Starts on open; play, back 15 s and forward 15 s in the middle, a thin scrubber with both times; the controls leave after 3.5 s. `AVPlayer`, with `TGSoftVideoPlayer` on Vintage. |
| Video cover and scrub preview | `done` | ``src/Features/Media/Core/TGMediaViewerVideo.m`` | Dragging the scrubber shows the frame above the finger (not with the software decoder). |
| GIF playback | `done` | ``src/Features/Media/Core/TGMediaViewerPresenting.m`` | `messageAnimation` loops with one `AVPlayer`, gated by Power Saving. |
| Voice notes | `done` | ``Features/Chat/Composer/TGChatViewController+AudioCells.m`` | Waveform, play/pause, speed and transcription text. |
| Music player | `done` | ``Audio/TGMusicPlayer.m`` | Queue, next/previous, seek, repeat, shuffle, volume, lock-screen info. |
| Music streaming | `done` | ``Audio/TGMusicStreamer.m`` | `AudioFileStream` + `AudioQueue` play the growing local file while it downloads; m4a with a trailing header falls back to the finished file. |
| Document preview | `done` | ``src/Features/Chat/Core/TGChatViewTaps.m`` | `UIDocumentInteractionController` opens the downloaded file. |
| Save to camera roll | `done` | ``src/Features/Media/Core/TGMediaViewerMoreSheet.m`` | Save appears only when `can_be_saved` allows it. |
| Protected content in the viewer | `done` | ``src/Features/Media/Core/TGMediaViewerMoreSheet.m`` | Menus check `can_be_saved`; one-time and protected media hide the actions. |
| Add to Downloads / delete local copy | `done` | ``src/Features/Media/Core/TGMediaViewerSaving.m`` | Hold menu adds to Downloads, deletes the local file or shows its info. |
| Download progress | `done` | ``Features/Chat/Composer/TGChatViewController+Media.m`` | Progress plate with a percentage. |
| Cancel a download | `done` | ``Features/Chat/Composer/TGChatViewController+Media.m`` | Tap sends `cancelDownloadFile`; snackbar confirms. |
| Downloads manager | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Per-file pause, resume, info, remove, clear all. |
| Photo attachments | `done` | ``Features/Chat/Actions/TGChatViewController+Attachments.m`` | Picker accepts images and movies; multi-select sends an album. |
| Document and audio attachments | `done` | ``Features/Chat/Views/TGAttachSheet.h`` | File and music are in the attach sheet and send as documents/audio through `TGSendStore`. |
| File information | `done` | ``Features/Media/TGFileInfoViewController.m`` | `getFile`, `getRemoteFile`, downloaded-prefix size and name helpers. |
| Link preview picture | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Chat/Rendering/TGChatViewController+Cells.m`` | The picture comes from `type.photo` (articles, apps, chats), an embedded player's `thumbnail`, a video's `cover`, else the video, GIF, document or round-video thumbnail; ≤ 640 px side. Video, GIF and player links had none before. Test: `TGMessageParserTests.testLinkPreview_PictureFromThumbnailsAndCovers`. Not checked on a device. |
| Forward options and hide author/caption | `done` | ``Features/Chat/TGForwardPicker.m`` | Options sheet in forward picker: toggle hide sender name (`send_copy`) and remove media captions (`remove_caption`). |
| Share into a forum topic | `done` | ``Features/Chat/TGForwardPicker.m`` | Picker prompts for forum topic (`topic_id`) when forwarding to a forum supergroup. |
| Sticker pack preview | `done` | ``Features/Media/TGStickerPacksViewController.m`` | A trending or found pack opens as its stickers in the gallery grid, Add on the bar while it is not installed. The gallery crashed on any list of four or more stickers: the fourth tile's tag was the emoji label's (`-[UIButton setTextColor:]`). Checked on the iPod touch 4 (Duck, 40 stickers); not host-testable (UIKit grid). |
| Sticker pack search by keyword | `done` | ``Features/Media/TGStickerPacksViewController.m`` | Words go to `searchStickerSets`; a t.me/addstickers link or short name still finds its pack, listed first. One hit opens its preview, several a list. Test: `TGChatToolsStickerRowsTests.testStickerPackSearch_WordsAndLinks`. |
| Sticker install and archive | `done` | ``Features/Media/TGStickerPacksViewController.m`` | Owned, trending, custom emoji, recent, archived; create/edit/search/clear. |
| Sticker authoring | `done` | ``Features/Media/TGStickerEditorViewController.m`` | Rename, short name, type, add/remove/reorder stickers, delete pack. |
| Animated stickers | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m`, `src/Media/TGTLottie.m`, `src/Media/TGLottieRender.mm`` | `TGLottieView` for TGS and the WebM decoder for VP9 alpha. TGS goes to tlottie first, the official client's renderer (`third_party/tlottie`, no_std static libraries from `scripts/build_tlottie.sh`; armv7 is Thumb-2 Cortex-A8 for iOS 6 with Apple's softfp calls): it draws every feature official stickers use. On the iPhone 4 emulator it drew the same 18 frames 2-6x faster than `TGLottieRender` (slot reels 113-129 ms against 589-690 ms at 256 px). A file tlottie refuses goes to `TGLottieRender`, which lays the layer tree out once in C++ and draws shape and precomp layers, skips merge paths as both official renderers do, and keeps the still for trim paths, mattes and solid/image/text layers; past that the still. Frames are flipped to Lottie's y-down, without which every TGS was upside down. A tlottie crash is an app crash (panic = abort, as official; unwinding needs std, which iOS 6 armv7 does not have): `TGCrashGuard` writes the file being drawn to `Caches/tlottie/tlottie.crashed` from the signal handler, and from the next launch that file goes to `TGLottieRender` (`tlottie.refused`); host test `TGCrashGuardTests` aborts a forked child and faults in one. The handler puts the system's handler back and returns instead of raising again: with the raise every crash report of the app was a SIGSEGV on an idle dispatch thread without the faulting stack (three such on the iPod touch 4 on 18 November 2026, none in four runs after). Slot machine verified on the emulator; not checked on a device. |
| Custom emoji images | `done` | ``Features/Chat/Views/TGMessageLayout.mm`, `Core/Stores/TGCustomEmojiStore.m`` | Static on iOS 6 fallback / iOS 7+ picture; tgs and webm animate through the sticker pipeline under its budget. |
| Live and motion photos | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Media/TGMediaViewer.h`` | `content.video` reaches the row as `docId` with `livePhoto`; the viewer opens a live photo as its clip, played once over the full photo (`TGMediaViewerItem`). The bubble has no LIVE mark. Test: `TGMessageParserTests.testLivePhoto_ViewerPlaysTheClipOverTheStill`. Not checked on a device. |
| GIF caption | `done` | ``Core/Stores/TGSendStore.mm`` | Outgoing animations carry the composer caption. |
| Sticker/emoji custom tab | `done` | ``src/Features/Chat/Views/EmojiPanel/TGEmojiPanelTabs.m`` | Tabs are Emoji, Stickers, GIFs, and Custom. |
| Album collage | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Albums collapse to one row with a 2×2 collage and `+N` for the rest. |
| Photo strip on a profile | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Wrapping grid, tap opens the viewer. |
| Video tile marks | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Video tiles carry formatted duration badges (`TGGridItemCaption`). |
| Calendar for media | `done` | ``Features/Profile/TGMediaCalendarViewController.m`` | Show Calendar in the media pane's menu: days with media from `getChatMessageCalendar`, by month, with their count; a day restarts the grid at that day (`searchChatMessages` offset -1) and it pages older from there. A list of days, not official's month grid with thumbnails. Test: `TGProfileRowsTests.testCalendarDays_ReadTheDayAndItsMessage`. Not checked on a device. |
| Media multi-select | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Select on every message tab (media, files, music, voice, links, GIFs): grid tiles take the check mark, list rows a tick; Forward (forward picker) and Delete for the picked messages. Not host-testable (UIKit rows); not checked on a device. |

## Stories

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Stories strip on the chat list | `done` | ``src/Features/ChatList/Core/TGChatListTable.m`` | Horizontal story rings above the first chat. |
| Story ring on every chat row avatar | `done` | ``Features/Chat/Views/TGChatCell.m`` | Chat rows draw the story ring from `storyRing` (`TGChatRowCell`). |
| My Story first tile | `done` | ``src/UI/Rows/TGStoryStripRowCell.m`` | Draws an accent/seen story ring around the own avatar when active own stories exist (`TGStoryTileShowsRing`), or the plus badge when none exist. |
| Story tile hold menu | `done` | ``src/Features/ChatList/Core/TGChatListReload.m`` | Hide from row / move to main. |
| Collapsed story beside the title | `done` | ``src/Features/ChatList/Core/TGChatListLifecycle.m`` | First active story appears once the strip scrolls off. |
| Story viewer | `done` | ``Features/Stories/TGStoryViewerViewController.m`` | Viewer sends `openStory` / `closeStory` and scores progress per story. |
| Pause on hold | `done` | ``Features/Stories/TGStoryViewerViewController.m`` | Hold pauses, release resumes. |
| Story music | `done` | ``Features/Stories/TGStoryViewerViewController.m`` | The track is named under the caption; a tap offers to save it to the profile or Saved Messages, as in official, and the story waits meanwhile. |
| Story reactions | `done` | ``Features/Stories/TGStoryViewerViewController.m`` | Rail from `getStoryAvailableReactions`; `setStoryReaction` sends or clears. |
| Story info | `done` | ``Features/Stories/TGStoryInfoViewController.m`` | Reads `getStoryInteractions`, `getStoryPublicForwards` and `getStoryStatistics`. |
| Report a story | `done` | ``Core/Client/Stories/TGClient+StoriesInteractions.m`` | `reportStory` on the shared report page; the story waits while it is open. |
| Edit a story | `done` | ``Core/Client/Stories/TGClient+StoriesPosting.m`` | `editStory`, `editStoryCover`, `setStoryPrivacySettings`, `toggleStoryIsPostedToChatPage`. |
| Delete a story | `done` | ``Core/Client/Stories/TGClient+StoriesPosting.m`` | `deleteStory`. |
| Pin a story to the chat page | `done` | ``Core/Client/Stories/TGClient+StoriesFeed.m`` | `setChatPinnedStories`. |
| Post a photo story | `done` | ``Features/Stories/TGStoryComposerViewController.m`` | Photo, caption, privacy, period, albums and the two flags; `postStory`. |
| Post a video story | `done` | ``Features/Stories/TGStoryComposerViewController.m`` | Imported and camera video post with their duration. |
| Story camera video | `done` | ``Features/Stories/TGStoryCameraViewController.m`` | `AVCaptureMovieFileOutput` records video in the story camera. |
| Story period | `done` | ``Features/Stories/TGStoryComposerViewController.m`` | Period picker; paid periods explain the Premium lock. |
| Story privacy | `done` | ``Features/Stories/TGStoryComposerViewController.m`` | Four privacy choices and a selected-user list. |
| Story albums | `done` | ``Features/Stories/TGStoryAlbumsViewController.m`` | `getChatStoryAlbums`, `getStoryAlbumStories`, create/rename/delete/reorder. |
| Album story order | `done` | ``Features/Stories/TGStoryAlbumsViewController.m`` | `reorderStoryAlbumStories` and add/remove story calls. |
| Archive | `done` | ``Features/Stories/TGStoryArchiveViewController.m`` | `getChatArchivedStories` fills the archive. |
| Story Archive and albums on the profile | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Archive is a tab on the own profile (`TGProfileTabs.m`); the Stories tab loads `storyAlbumsForChat:` (`TGProfileData.m`) and draws an album strip (`TGStoryAlbumTabs`, `innerStripForKind:`) that filters by album and opens `TGStoryAlbumsViewController` on hold. |
| Own-profile Stories tab | `done` | ``Core/Model/TGProfileTabs.m`` | Own public profile always gets Stories; the empty action posts one. |
| Story ring around the profile avatar | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | One arc a story, unseen ones in the accent colour; a tap opens the stories, a hold the photos. |
| Story notifications | `done` | ``Features/Stories/TGStorySettingsViewController.m`` | `getStoryNotificationSettingsExceptions` and the per-chat switch. |
| Stealth mode | `done` | ``Core/Client/Stories/TGClient+StoriesDiscovery.m`` | `activateStoryStealthMode`; the server's answer is shown. |
| Public stories search | `done` | ``Core/Client/Stories/TGClient+StoriesDiscovery.m`` | `searchPublicStoriesByTag`, `ByLocation`, `ByVenue` open in the same viewer. |
| Reply to a story with a message | `done` | ``Features/Stories/TGStoryViewerViewController.m`` | Reply in the viewer sends a message that replies to the story. |
| Reposted story | `done` | ``Features/Stories/TGStoryRepostPanel.m`` | Whose story it is and its first words over the caption; a tap opens the original. An edited story says so after its time. |
| Share or repost a story | `done` | ``Features/Stories/TGStoryViewerViewController.m`` | Share in the viewer's menu sends the story to a chat. |
| Story in a message bubble | `done` | ``Core/Model/TGMessageCard.m`` | Forwarded story card with the story's photo or thumbnail and "From: …"; a mention draws the round card with View Story. |
| Live story screen | `done` | ``Features/Stories/TGLiveStoryViewController.m`` | Live video stage header, viewer/streamer status, SFU watch/broadcast controls, speaker/mute/camera switch, pinned paid comments, live comments, donors, Star reactions and RTMP settings. |
| Live story playback | `done` | ``CallEngine/GroupCall/TGGroupCallEngine.mm``, ``CallEngine/GroupCall/TGStreamSegmentPlayer.m``, ``Features/Stories/TGLiveStoryViewController.m`` | Joins SFU live stories with real `join_parameters` (Opus audio + H.264/VP8 video decode into the stage header); falls back to `TGStreamSegmentPlayer` (`getGroupCallStreams` / `getGroupCallStreamSegment` via `AVQueuePlayer`) with tier-appropriate quality (`thumbnail`/`medium`/`full`) for RTMP broadcast streams. |
| Live story host | `done` | ``CallEngine/GroupCall/TGGroupCallEngine.mm``, ``Features/Stories/TGLiveStoryViewController.m`` | Starts and broadcasts live stories over SFU (`TGCallVideoEngine` H.264/VP8 + Opus audio, camera switch, mute, end stream) on devices with `canEncodeVideoCall`, with audio-only / RTMP fallback on Vintage without hardware H.264. |
| Story comments and paid pins | `done` | ``Features/Stories/TGLiveStoryViewController.m``, ``CallEngine/GroupCall/TGStreamSegmentPlayer.m`` | Observes `TGGroupCallMessagesChangedNotification`, displays pinned paid comments sorted by `paidStarCount` above live comments, sends regular comments and Star-pinned comments (`sendGroupCallMessage:inCall:paidStarCount:`), chooses message sender, and supports copy/delete/report. |
| Business stories | `dev-only` | ``Features/Stories/TGStoryViewerViewController.m`` | Rows exist and show Telegram's refusal; no business connection is modelled. |

## Profiles & Contacts

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Profile header | `done` | ``src/Features/Profile/Core/TGProfileLifecycle.m`` | Name, marks and status line draw from the full-info answer. |
| Tapping the avatar | `done` | ``src/UI/Controls/TGProfilePhotoPager.m`` | The first tap opens the photos in the header, where a swipe or a tap on an edge pages them; the next one opens the viewer. |
| Verified mark | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Badge beside the name from `is_verified`. |
| Emoji status | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Custom emoji picture beside the name. |
| Multiple usernames | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | One Username row with "also @a, @b" under it. |
| Bio row | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | Four lines, then "more" unfolds it; a tap on the unfolded text opens its first link. |
| Birthday row | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | Date, year and today state; on the day a gift button stands beside it. |
| Business location row | `done` | ``src/Features/Profile/Core/TGProfileData.m``, ``src/Features/Profile/Core/TGProfileTable.m`` | Address, business hours (`TGBusinessHoursRow`) and tap-to-open Apple Maps at `latitude`/`longitude`. |
| Personal note | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Labelled "notes · only visible to you"; folds after four lines like the bio. |
| Add to Contacts row | `done` | ``src/Features/Profile/Core/TGProfileData.m`` | Shown for a stranger who is not a bot. |
| Personal channel row | `done` | ``src/Features/Profile/Core/TGProfileData.m`` | Opens the channel; until 7 November 2026 a `> 0` check on the (negative) channel id kept it from ever loading. |
| Common groups pane | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Pane appears when `self.commonGroupCount > 0`. |
| Action tiles | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Tiles build per profile kind; own profile has Saved, Story, More. |
| Own profile hides Message/Call | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | `own` branch builds Saved, Story and More only. |
| Video call tile | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Starts a video call; shown where `canEncodeVideoCall` holds. |
| Call tile | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | `canCall` from `can_be_called` now gates the tile. |
| Mute tile | `done` | ``Core/Client/Chats/TGClient+ChatMembers.mm`` | `isChatMuted:` reads per-chat `mute_for` and falls back to `scopeMuteByType` when `use_default_mute_for` is set. |
| Share contact | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Opens the share sheet. |
| Copy profile link | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Own and other profiles. |
| Start secret chat | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Official's "Are you sure you want to start a secret chat with %@?", then the new chat; the profile opened from it gets the person's user id. |
| Personal note / suggest photo / suggest birthday | `done` | ``src/Features/Profile/TGEditPeerViewController.m`` | In a contact's Edit with their name, the photo only you see, and Delete Contact, as in official; no longer in the More menu. A rename keeps the note (it used to be wiped). |
| Personal photo | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Set, change and remove. |
| Share theme | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Sends a theme link. |
| Block / unblock | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Confirm sheet, then `setUser:blocked:`. |
| Report | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | One report page (`TGReportViewController`) for a profile, a message and a story: reasons, narrower reasons, a comment. When Telegram wants messages named, the chat opens with them to select. No report has been sent from a device. |
| Delete contact | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Only when the person is a contact. |
| Clear history | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Per-chat history clear. |
| Auto-delete messages | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | TTL applies to new messages. |
| Leave / delete group or channel | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Owner sees Delete, everybody else Leave. |
| Own profile actions | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Story Archive, Copy Profile Link, Add Local Note. |
| Own profile Edit | `done` | ``src/Features/Profile/Core/TGProfileLifecycle.m`` | Bar button opens Edit Profile. |
| My Profile preview | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | `openMyProfile` is wired from Settings and the My Profile row. |
| Edit profile fields | `done` | ``Features/Profile/TGEditProfileViewController.m`` | Photo, names, bio with counter, date of birth, number, username, colour, channel, Chat Automation, photo history, accounts. |
| Bio character count and limit | `done` | ``Features/Profile/TGEditProfileViewController.m`` | Counter driven by `bio_length_max`. |
| Birthday privacy line | `done` | ``Features/Profile/TGEditProfileViewController.m`` | Row opens the three-choice privacy sheet. |
| Birthday without a year | `done` | ``src/UI/Controls/TGBirthdayPicker.m`` | Day, month and year wheels unfold under the row; "—" is no year. |
| Save validation | `done` | ``Features/Profile/TGEditProfileViewController.m`` | First name required; requests are sequential and failures stay on screen. |
| Edit screen order and wording | `done` | ``Features/Profile/TGEditProfileViewController.m`` | Fields are grouped by Name/Bio/Account/Profile with Profile Colour and Photo History rows. |
| Premium star badge | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Header draws verified check, premium star and emoji status. |
| Profile cover / accent gradient | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | A straight gradient fills the whole header: the worn gift's backdrop and symbol first, else `profile_accent_color_id` (background colours of the current theme) with `profile_background_custom_emoji_id`, the order of `PeerInfoCoverComponent`. |
| Profile colour screen | `done` | ``Features/Profile/TGProfileAppearanceViewController.m`` | Profile tab previews the real profile header (cover colours and icon pattern); Name tab previews the name and a reply. Swatches are discs split between the palette's colours. "Add Icons to Profile" / "Add Icons to Replies" open the default background icons, then every installed and trending emoji pack that takes a colour (needs_repainting), painted in the accent as official, with a pinned strip of pack icons over the one long feed (a tap jumps to the pack, scrolling lights the current one); the grid tiles draw their own emoji while on screen, so hundreds of icons never sit in memory at once. The chosen icons are saved with the colour (they were dropped before). The profile colour needs Premium: a free account gets the server's refusal. |
| Profile rating | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Star level badge in header opens Rating screen. |
| Third-party verification note | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Verifier icon and note parsed and displayed. |
| Unofficial app warning | `done` | ``src/Features/Profile/Core/TGProfileData.m`` | `uses_unofficial_app` warning row shown in details. |
| Collectible username info | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | A tap on a collectible name (users, channels, groups) asks getCollectibleItemInfo and says where, when and for how much it was bought, with Learn More (Fragment) and Copy Link. Test: `TGProfileInfoRowsTests.testCollectibleUsername_SaysWhereAndForHowMuch`. The tap was not made on a device. |
| Personal channel picker | `done` | ``src/Features/Profile/TGPersonalChannelViewController.m`` | A page with the suitable channels and Hide Channel; the row is left out when there is nothing to choose. |
| Profile photo editor | `done` | ``src/UI/Controllers/TGAvatarPicker.m`` | Camera, library or an emoji/sticker on a coloured ground ("Use an Emoji": the default emoji then every installed emoji pack, Recently Used stickers then every installed sticker set, one long feed under a pinned strip of pack icons; tiles load their picture only on screen); circle crop; a movie plays under the circle with a strip to trim it (10 s at most) and pick the cover. Upload fills a ring. The same picker serves groups, contacts, bots, public photos and sign-up (no emoji there). Official's drawing and filters are not offered. |
| Own photo history | `done` | ``Features/Profile/TGEditProfileViewController.m``, ``Features/Profile/TGProfilePhotosViewController.m`` | History screen reachable from Edit Profile → Photo History. Any of our photos opened in the viewer has Set as Main Photo and Delete in the More menu; the grid and the profile pager re-read the list after. |
| New name and photo everywhere | `done` | ``src/Core/Client/TGUpdateHandlers+Core.m``, ``src/Core/Stores/TGPeerStore.m`` | updateUser refreshes our own record (Settings, Edit), an open profile and a private chat's title; the avatar cache drops a peer's old picture, and the disk copy is named by file id. A list change compares the photo the way a load finds it (a private chat's is on the user), and a known photo skips a lookup still pending from launch, which had left every row without a picture. |
| Grouped cards after a theme switch | `done` | ``Core/Style/TGTheme+Drawing.m`` (`styleGroupedCardBackground:`) | On iOS 6 the dark theme draws its own card under each grouped row; switching to the light theme, which leaves cards to UIKit, returned early and left that dark card under black text in Settings and every grouped screen. A drawn card is now redrawn light (the stock iOS 6 card it imitates), and the dark pressed card is dropped. Checked on the iPod touch 4: dark, light, dark again with Settings open, and against a cold light launch. No host test: cell backgrounds are UIKit, which the host suite does not build. |
| TDLib bridge layout check | `done` | ``Core/Client/TGTransport.m`` (`TGNativeLayoutMatches`) | `gen_td_bridge.py` writes a CRC32 of the generated structs, ids and `TGNativeBridge.h` as `TG_NATIVE_LAYOUT_HASH`; `libtdjson.dylib` answers it from `tg_td_layout_hash`. The dylib also carries the hash as the string `tg-bridge-layout:0x…u`, and `scripts/build.py` stops packaging armv7 when it is missing or different, so a stale dylib never reaches a phone. One that gets there anyway (or has no symbol) is refused at start with "bridge X, app Y - rebuild it with scripts/build_tdlib_dylib.sh --install" instead of a segfault in `TGNativeDictFrom_*` on the first update. Checked on the iPod touch 4 with the old dylib (refused) and the rebuilt one. On arm64 the bridge is linked into the app and `-dead_strip` dropped `tg_td_layout_hash`, so the 5s refused its own TDLib ("bridge 00000000"); `build.py` now keeps it with `-Wl,-u` and rebuilds `TGNativeBridge.o` when `TGNativeTypes.h` changes; ninja's package step now depends on `build.py` and `TGNativeTypes.h`, so a link-flag change repackages instead of "no work to do"; it also depends on every file in `resources/`, so a version bump in `Info.plist` reaches all three IPAs. `build_all.sh` reads dependencies from `build/deps` and writes to `build/out`. Checked on the 5s (iOS 10.2.1): `TGClient: started`, login screen. No host test: the strip only happens in the device link. Test: `TGClientReceiveLoopTests.testNativeBridge_RefusesDylibFromAnotherLayout`. |
| Emoji status picker | `done` | ``Features/Profile/TGEmojiStatusViewController.m`` | Themed, default and recent statuses, then every installed emoji pack, under a pinned strip of pack icons. It was empty since the C-ABI bridge: the generator packed only functions written as a literal `@"@type" : @"name"`, so `getThemedEmojiStatuses`, `getDefaultEmojiStatuses`, the chat status lists, `addFavoriteSticker`/`removeFavoriteSticker`, `addSavedAnimation`/`removeSavedAnimation` and `searchSecretMessages` were never sent. Any quoted function name now counts. |
| Emoji-status timer | `done` | ``Features/Profile/TGEmojiStatusViewController.m`` | Duration picker passes `expirationDate` to `setEmojiStatus:` / `setUserEmojiStatus:` / `setChatEmojiStatus:`. |
| Header scale | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | 100 pt avatar, 28 pt medium name, 17 pt status (PeerInfoHeaderNode); the Settings header uses the same three. Checked on the iPod touch 4. |
| Action row shape | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | Up to six equal plates across the whole row, 58 pt high and 8 pt apart, a 22 pt glyph over an 11 pt word in lower case (PeerInfoHeaderButtonNode). Checked on the iPod touch 4. |
| Info card typography | `done` | ``src/UI/Rows/TGRowCell.m`` | A 14 pt label over a 17 pt value (PeerInfoScreenLabeledValueItem); the card's height is measured with the same fonts. |
| Tabs | `done` | ``src/Core/Model/TGProfileTabs.m`` | Official order (PeerInfoData): Preview, Stories, Members, Gifts, Media, Files, Music, Voice, Links, GIFs, Polls, Groups, Similar; the main tab moves in front of all of them, Members and Preview included. Test: `TGPlaybackQueueTests.testProfileTabs_MembersAndPreviewsComeFirstPollsAfterMedia`. |
| Main profile tab honoured | `done` | ``Core/Model/TGProfileTabs.m`` | `main_profile_tab` moves the chosen pane first; unmapped kinds fall back. |
| Empty panes hidden | `done` | ``Core/Model/TGProfileTabs.m`` | A tab is added only when its category has content (own profile uses Stories/Archive). |
| Panes load on open | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Each tab fetches when selected; `thumbnailsRequested` is cleared per switch. |
| Tab counts | `done` | ``src/Features/Profile/Core/TGProfileDetails.m`` | `mediaCounts` prints a count after each tab title. |
| GIF pane | `done` | ``Core/Model/TGProfileTabs.m`` | `searchMessagesFilterAnimation` grid pane. |
| Polls pane | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | Polls and quizzes by question and date; a tap opens the message. |
| Photo grid | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Wrapping grid, tap opens the viewer. |
| Photo / video split | `done` | ``Features/Profile/TGProfileViewController+Media.m``, ``Core/Model/TGProfileTabs.m`` | Filter toggle in Media tab splits All / Photos Only / Videos Only. |
| Month sections and calendar | `done` | ``Features/Profile/TGMediaCalendarViewController.m`` | Show Calendar in the media pane's menu: days with media from `getChatMessageCalendar`, by month, with their count; a day restarts the grid at that day (`searchChatMessages` offset -1) and it pages older from there. A list of days, not official's month grid with thumbnails. Test: `TGProfileRowsTests.testCalendarDays_ReadTheDayAndItsMessage`. Not checked on a device. |
| Video tile marks | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Video tiles carry formatted duration badges (`TGGridItemCaption`). |
| Multi-select in media | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Select on every message tab (media, files, music, voice, links, GIFs): grid tiles take the check mark, list rows a tick; Forward (forward picker) and Delete for the picked messages. Not host-testable (UIKit rows); not checked on a device. |
| Pane search | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | Search bar in media panes (`ec1284a`). |
| Files rows | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | Tap opens document interaction controller / preview. |
| Voice rows | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | Tap plays/pauses voice message inline. |
| Links rows | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | Tap opens URL in browser. |
| Stories grid | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Tiles with poster face and video mark; tap opens the viewer. |
| Own-profile Stories tab | `done` | ``Core/Model/TGProfileTabs.m`` | Own public profile always gets Stories; Add a story is the empty action. |
| Story Archive tab | `done` | ``Core/Model/TGProfileTabs.m`` | Own profile appends the archive tab. |
| Music strip | `done` | ``src/Features/Profile/Core/TGProfileLifecycle.m`` | First profile-audio track starts playback. |
| Profile audio player | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | Play/pause from the strip; opens the full audio list. |
| Music tab | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | Music pane pages `searchChatMessages` with the audio filter. |
| Audio tab rows | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | The playing track wears the accent title and the play/pause disc over its cover, and the tab redraws when the player changes. Not checked on a device. |
| Add / remove from profile | `done` | ``Features/Profile/TGProfileAudioViewController.m`` | Add from the last 100 Saved Messages, remove from the hold menu, drag to reorder under Edit. |
| Profile audio paging | `done` | ``Features/Profile/TGProfileAudioViewController.m`` | Pages of 100 load as the list nears its end, up to the total. |
| Gifts pane | `done` | ``Features/Profile/TGProfileViewController+Media.m`` | The gift's sticker thumbnail (a collectible's model), number or price, and further pages as the grid scrolls. |
| Common groups as rows | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | The Groups tab, a tap opens the group. |
| Similar channels / bots | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | A Similar tab on a channel and on a bot. |
| Bot info card | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Bio, Open App with its terms footer, Report, Add to Group or Channel with its footer, the managing bot. Commands are only in the chat. "Invite to Bot" (up to 10 people) shows on a bot the account can edit, and server refusals map to the official texts (`TGBotInviteErrorText`: already started, privacy, more than 10, owner only, flood). Not sent from a device, since it messages real people; the request and its errors are host-tested. |
| Premium row | `done` | ``src/Features/Settings/TGPremiumViewController.m`` | A page: the state text, the plans from getPremiumState with their discount and price, and What's Included from getPremiumFeatures. A plan opens its payment link, the Premium bot's /start, as official builds outside the App Store do. Nothing was bought from a device. Test: `TGProfileInfoRowsTests.testPremiumPlans_ReadThePriceAndTheBotLink`. |
| Settings profile area | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Header, My Profile and Edit are separated; the header still opens Edit. |
| Settings account header | `done` | ``src/UI/Rows/TGProfileHeaderRowCell.m`` | 100 pt avatar in a 196 pt grouped cell, 28 pt name, phone and @username in 17 pt. Checked on the iPod touch 4. |
| Settings QR and Edit bar | `done` | ``Features/Settings/TGSettingsViewController.m`` | QR on the left, Edit on the right of the root bar. Checked on the iPod touch 4. |
| Account rows inline | `done` | ``Features/Settings/TGAccountsViewController.m`` | Settings shows the other accounts as rows (avatar, Premium star, unread badge; tap switches, swipe Log Out with the confirmation) plus Add Account under the four-slot limit, built by `accountRowsWithActive:host:done:`, the same builder as the Accounts page. The section only appears with a second account signed in; the bench iPod has one. |
| Four account slots | `done` | ``Core/Client/TGClient+Accounts.m`` | Four accounts for everyone; each slot has its own TDLib directory. Official keeps a free account at three, but only in the client (maximumNumberOfAccounts), and a Premium limit Telegram's server does not check is open here. Test: `TGClientAccountSlotsTests.testSlotLimit_FourWithoutPremium`. |
| Profile header name wraps | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | As many lines as the name needs, with the marks after the last one. Once it scrolls off, the bar shows the name. |
| Scam and Fake plates | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | Red plate after the name in place of the status and the star. |
| Hidden last seen | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | "when?" after the status offers to show our own last seen; the Premium way around it is not offered. The privacy change itself was not sent from a device. |
| Marks and gifts beside the name | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | A collectible status and a pinned gift open their page, our own status the picker; another status or the star opens a sentence, not the Premium page. |
| Forum picture | `done` | ``src/UI/Controls/TGProfileHeaderView.m`` | Rounded square in the profile; chat lists still draw a circle. |
| Opening hours row | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Open or closed state with the week unfolding under it; "my time / local time" switches the zone when the two differ. |
| Phone row | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | Grouped number; a tap offers Telegram Call, Video Call, Phone Call and Copy Number. A +888 number is labelled anonymous and opens Fragment. |
| Scam and fake warning | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Official text in place of the bio or description, for people, bots, groups and channels. |
| Open App row | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | A bot's main Mini App on its own screen, after the terms question the first time; row, footer and alert match official. What a Mini App can do inside is the platform's limit (no AES-GCM TLS before iOS 9), tracked under Bot Web Apps. |
| Balance row | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | A bot's TON and Stars in two rows of a Balance section; a channel's or group's total in one. |
| Encryption key row | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | Last row of a secret chat's card, with the key picture. |
| Story ring on the avatar | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | Seen and unseen ring; a tap opens the stories, a hold opens the photo. |
| Gift status tap | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | A collectible emoji status opens its gift. |
| GIFs and Similar Bots tabs | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | Shown only when there is something in them. |
| Story albums strip | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | All Stories plus the albums; both page as the grid is scrolled. |
| Edit in place | `done` | ``src/Features/Profile/TGEditProfileViewController.m`` | Edit takes the place of the profile with a fade and gives it back, for yourself, a contact, an owned bot, a group and a channel. |
| Bio privacy line | `done` | ``src/Features/Profile/TGEditProfileViewController.m`` | Edit Profile says who sees the bio and the birthday; "Change >" opens the rule. |
| Edit a bot you own | `done` | ``src/Features/Profile/TGEditPeerViewController.m`` | As official: photo, name and description, then Username and the three @BotFather rows under one footer. The affiliate program stays on the profile; Verify Accounts shows only for a verifier bot. Checked on the device with a bot that is not ours, so nothing was saved. The description is cut at 255 like official (was bio_length_max, 70); the @BotFather rows open the chat at once. An owned bot's profile has "Bot Settings" (opens Edit) as official; "…" shows Settings and Help only when the bot has /settings and /help, and Privacy Policy. A bot's username screen shows the name locked with "This username cannot be edited.", as official. |
| Chat Automation | `done` | ``src/Features/Business/Pages/TGChatAutomationViewController.m`` | The bot that answers for the account: live search by username, accessible chats, fourteen permissions. Also behind Chatbots in Telegram Business. |
| QR code of the username | `done` | ``src/Features/Profile/TGAccountQRViewController.m`` | QR screen reachable from Profile More menu and Settings, drawn over the card theme. On your own the brush button sets it: Default, Colors, Collectibles. |
| Gift shop, resale store, auctions, crafting | `done` | ``src/Features/BotsPayments/TGGiftShopViewController.m``, ``src/Features/BotsPayments/TGGiftCraftViewController.m`` | Prices in Stars only: the store asks for gifts sold for Stars. Buying, bidding and crafting were not run against the server. |
| Public / fallback photo | `done` | ``src/Features/Settings/TGPrivacyRuleViewController.m`` | Set, Update and Remove Public Photo under Privacy > Profile Photos. |
| Gift collections | `done` | ``src/Features/Profile/Core/TGProfileGiftCollections.m`` | The strip under Gifts; the owner creates, renames, reorders, shares and deletes collections and adds or removes gifts. |
| Stars and gifts rows | `done` | ``src/Features/BotsPayments/TGStarsViewController.m`` | Settings > Telegram Stars with the balance on the row opens the balance and every transaction, paged. Buying Stars needs the App Store and is not offered; the old console stays `TG_DEV`. |
| Username availability while typing | `done` | ``src/Features/Settings/TGUsernameSettingsViewController.m`` | Official's local checks first (a digit or "_" first, "_" last, other characters, under 5), then checkChatUsername against the chat with ourselves; taken and for-sale names say so. The case typed is kept. Saved only by Done, which waits for "available", as official. |
| Tabs stay under the bar | `done` | ``src/Features/Profile/Core/TGProfileScrolling.m`` | A copy of the strip is pinned under the bar; a short tab keeps its place. |
| Tab bar stays stable while loading | `done` | ``src/Features/Profile/Core/TGProfileScrolling.m`` | The strip waits for counts, stories, gifts, details, members and the similar list (3 s at most), then draws all tabs at once; Similar used to arrive later and append itself. |
| Allow Access To | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | Emoji status, geolocation and biometry, each once the Mini App asked. Camera and microphone are never asked: UIWebView on iOS 6-12 has no getUserMedia, so official would not list them either. |
| Bot Preview tab | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | The bot's preview pictures and videos in the story grid. |
| Calls in the profile | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Opened from Calls, the profile starts with the last ten calls with that person. |
| Opened from a reaction | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | Delete Reaction and Ban and Report rows, as the rights on that message allow. |

## Contacts & User Search

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Contacts list | `done` | ``Features/Contacts/TGContactsViewController.m`` | `contactsWithCompletion:` fills the list; avatars load from the member store. |
| Presence on every row | `done` | ``Features/Contacts/TGContactsViewController.m`` | `TGStatusTextFromTDStatus` fills the subtitle and online uses the accent colour. |
| Sort by last seen or name | `done` | ``Features/Contacts/TGContactsViewController.m`` | "Sort" bar button offers By Last Seen / By Name and persists the choice. |
| Contact order | `done` | ``Features/Contacts/TGContactsViewController.m`` | Presence order when sorting by last seen; A-Z sections and the index rail when by name. |
| Search inside Contacts | `done` | ``Features/Contacts/TGContactsViewController.m`` | Merges local contact matches with server `searchContactsForQuery:` hits (`TGContactsMergeSearchResults`) and appends an Add Contact row. |
| Invite Friends | `done` | ``Features/Contacts/TGContactsViewController.m`` | First Contacts row shares the account's `t.me` link; AddressBook permission & import supported. |
| Contacts permission banner | `done` | `TBD` | Contacts asks for address-book access and says "Contacts Access Denied" with the way to Settings when refused. |
| Import a phone book | `done` | `TBD` | Sync Contacts sends the phone book through `importPhoneBookContacts`. |
| Import footer | `done` | ``Features/Contacts/TGContactsViewController.m`` | `updateImportedFooter` shows the localized plural contact count (`TGLocalizedPluralValue`) or "Contacts". |
| Add a contact | `done` | ``Features/Contacts/TGNewContactViewController.m`` | Three fields; Done runs `importContacts` / `addContact`. |
| Live phone resolution | `done` | ``Features/Contacts/TGNewContactViewController.m`` | New Contact resolves the number 0.4 s after typing stops and shows the Telegram name or "Not on Telegram yet". |
| Country code and formatted phone | `done` | ``Features/Contacts/TGNewContactViewController.m`` | Country row with code before the phone field. |
| Note, sync-to-phone and QR add | `done` | ``Features/Contacts/TGNewContactViewController.m`` | Includes Notes field (`TGContactFormattedNote`), Save to Phone switch (writes to `ABAddressBook` when authorized), Scan QR Code and Share My Phone Number. |
| Delete a contact | `done` | ``src/Features/Profile/TGEditPeerViewController.m`` | At the bottom of the contact's Edit. |
| Block a person | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Confirm sheet, then `setUser:blocked:`. |
| Share a contact | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Opens the share sheet. |
| Start a secret chat | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Confirms and creates the secret chat. |
| Groups in common | `done` | ``Core/Model/TGProfileTabs.m`` | User profiles with `commonGroupCount > 0` offer the Groups tab (`TGProfileTabKinds`), loading `groupsInCommonWithUser:`. |
| Contact rows: name and status typography | `n/a` | ``Features/Contacts/TGContactsViewController.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Verified, Premium, emoji-status, scam and fake labels | `done` | ``Features/Contacts/TGContactsViewController.m`` | Contact rows set `TGRowVerified`, `TGRowPremium`, and `SCAM`/`FAKE` subtitle prefix. |
| Own profile: no header actions | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Own profile builds Saved, Story and More only. |
| Info card wording | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Title-case card labels (Mobile, Username, Birthday, Bio, Location, Link, Description) and QR accessory button on Username and Link (`TGProfileTable.m`). |
| Premium and private states as badges | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | No separate detail rows for personal photo or share theme; Premium, emoji status and verification render as badges in `TGProfileHeaderView`. |
| Rows do what the value means | `done` | ``src/Features/Profile/Core/TGProfileTable.m`` | `openDetailKind:` runs phone call menu/Fragment, collectible username sheet, gift on birthday, URLs in bio/note, Maps on location, hours unfold, and chat/key opens. |
| Sort is the left navigation item | `done` | ``Features/Contacts/TGContactsViewController.m`` | The left item is "Sort"; the old Import button is gone. |
| Block and Delete Contact are profile rows | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Block is a profile row; Delete Contact is a red row on Edit. |
| Profile music strip | `done` | ``src/Features/Profile/Core/TGProfileLifecycle.m`` | First profile-audio track starts playback from a strip. |
| Add to Contacts row | `done` | ``src/Features/Profile/Core/TGProfileData.m`` | Shown for a stranger who is not a bot. |
| New Call row | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | New Call row with contact picker and Active Group Calls section above Recent Calls. |
| All / Missed filter | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | `recentCallsFilter` filters the list; the empty state says "No missed calls". |
| Call row shape | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | `TGPeerRow` with avatar, kind and date at the trailing edge and an info button. |
| Tap a call redials | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Tap redials; the info button opens the profile with that person's recent calls. |
| Missed calls say "Missed" | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | `typeLabel` is "Missed" and the row is destructive. |
| Call history paging | `done` | ``Core/Stores/TGSettingsStore+Privacy.m``, ``Features/Settings/Pages/TGSettingsPagesCore.m`` | `recentCallsFromOffset:completion:` follows `next_offset` with a Load More row in Recent Calls. |
| Empty call list | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Official's "Your recent calls will appear here" / "You have no missed calls". |
| Optional Calls tab | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Switch in Recent Calls; the root builds the tab when enabled. |
| Active group calls above Recent Calls | `done` | `TBD` | ACTIVE GROUP CALLS section above the list (`TGActiveGroupCallsFromChats`). |
| New Group full form | `done` | ``Features/Contacts/TGContactsViewController.m`` | After the pick, official's New Group form: Group Name, the people picked, Create in the bar. No photo at creation; Set Group Photo is on the new group's edit page. |
| New Channel form | `done` | ``src/Features/ChatList/Core/TGChatListCompose.m`` | `openNewChannelFormFrom:` opens a `TGPageKindForm` with Channel Name, optional Description, Set Channel Photo picker, and Create bar button. |
| Compose rows over the contact list | `done` | ``src/Features/ChatList/Core/TGChatListCompose.m`` | New Message shows New Group and New Channel above the contacts, with search. |
| Username in the profile header | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Official shows none there either: the username is the first row of the card. |
| Contact picker for groups and channels | `done` | ``Features/Contacts/TGContactsViewController.m`` | Contact picker with group mode sends `createNewBasicGroupChat`. |
| Contacts tab | `done` | ``App/RootViewController.m`` | Contacts is a tab in the root tab bar. |

## Groups & Forums

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Create a basic group | `done` | ``Features/Contacts/TGContactsViewController.m`` | Contact picker with group mode sends `createNewBasicGroupChat`. |
| Create a supergroup | `done` | ``src/Features/Groups/Core/TGGroupMembers.m`` | Upgrade path from a basic group. |
| New Group full form | `done` | ``Features/Contacts/TGContactsViewController.m`` | After the pick, official's New Group form: Group Name, the people picked, Create in the bar. No photo at creation; Set Group Photo is on the new group's edit page. |
| Group profile summary | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Description, member count, invite link, linked chat, community. |
| Verified check beside a name | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Users, groups and channels. |
| Group subtitle "N members, M online" | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | The online count joins once the server sends it. |
| Member list | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | Up to 50 people stand in the profile under Add Member; a bigger group gets a Members tab that pages by 50. |
| Member search with sections | `done` | ``src/Features/Groups/TGMemberListViewController.m`` | Search in the list asks `searchChatMembers`; the list splits CONTACTS IN THIS GROUP and OTHERS MEMBERS once both exist. |
| Add members | `done` | ``src/Features/Groups/Core/TGGroupMembers.m`` | Contact picker respects the invite right. |
| Find member | `done` | ``src/Features/Groups/Core/TGGroupMembers.m`` | Search by name or @username. |
| Member actions sheet | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Info, details, message, promote, tag, clear, remove, ban, ownership. |
| Promote to admin | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Opens the rights editor with official's preset for a new admin. |
| Dismiss as admin | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Returns the member to plain member status. |
| Ban a member | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Permanent ban with message revoke off. |
| Temporarily restrict a member | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Restrict in the member menu and Add Exception on Permissions: official's exception editor with every permission and Duration (Forever, 1 day, 1 week, 1 month). No custom date. |
| Set member tag | `done` | ``Features/Groups/TGGroupMemberActions.m`` | `setChatMemberTag`. |
| Clear their reactions | `done` | ``Features/Groups/TGGroupMemberActions.m`` | `deleteAllReactionsOfSender`. |
| Clear their messages | `done` | ``Features/Groups/TGGroupMemberActions.m`` | `deleteChatMessagesBySender` with revoke. |
| Remove from group | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Sets status left. |
| Hand over ownership | `done` | ``Features/Groups/TGGroupMemberActions.m`` | 2FA password and `canTransferOwnership` pre-check. |
| Per-admin rights editor | `done` | ``Features/Groups/TGGroupMemberActions.m`` | Reads the admin's rights from `getChatMember`; official order (`TGGroupAdminRightSpecs`), Custom Title, Transfer Group Ownership for the owner, Dismiss Admin. |
| Default admin rights | `done` | ``Features/Groups/TGAdminRightsViewController.m`` | Group and channel presets. |
| Granular member permissions | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Official's Permissions page: every flag in order with "n/total" on the edit row, link previews tied to text, Slowmode, Exceptions, Removed Users, Convert to Broadcast Group. |
| Slow mode | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | On Permissions: Off, 10s, 30s, 1m, 5m, 15m, 1h, as official. |
| Slow mode once | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Only on Permissions: Off, 10s, 30s, 1m, 5m, 15m, 1h. |
| Sign messages | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Switch writes `sign_messages`. |
| Join to send | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Switch writes `join_to_send_messages`. |
| All history visible | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Chat History Settings page: Visible / Hidden with the official footers. |
| Hidden members | `done` | ``src/Features/Groups/TGMemberListViewController.m`` | Hide Members switch under the member list with the official footers. |
| Aggressive anti-spam | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Switch with allow flag and the server's refusal. |
| Anti-spam false positive | `done` | ``Features/Groups/TGAntiSpamViewController.m`` | Report a message deleted by mistake. |
| Join by request | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Switch plus the requests screen. |
| Join requests row and screen | `done` | ``src/Features/Groups/Core/TGGroupPermissions.m`` | Member Requests page: face, bio, date; a tap offers Add to Group or Dismiss. |
| Invite links screen | `done` | ``src/Features/Groups/Core/TGGroupInvites.m`` | Invite Links page: the permanent link, Additional Links with Create a New Link, Revoked Links with Delete All; each line says who joined, how many can, expired or "expires in". A link opens Copy, QR, details, edit, revoke. |
| Forum mode | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | `is_forum` switch. |
| Topics list | `done` | ``src/Features/ChatList/Core/TGChatListSelection.m`` | `isForum` routes the row to `TGTopicsViewController`. |
| Create a topic | `done` | ``Features/Groups/TGTopicsViewController.m`` | Name plus custom emoji icon picker. |
| Rename a topic | `done` | ``Features/Groups/TGTopicsViewController.m`` | `renameForumTopic`. |
| Change topic icon | `done` | ``Features/Groups/TGTopicsViewController.m`` | `setForumTopicIcon`; General topic refusal explained. |
| Close / reopen a topic | `done` | ``Features/Groups/TGTopicsViewController.m`` | Hold menu toggles closed. |
| Pin / unpin a topic | `done` | ``Features/Groups/TGTopicsViewController.m`` | Hold menu plus the pinned-topics manager. |
| Delete a topic | `done` | ``Features/Groups/TGTopicsViewController.m`` | Confirmed delete of the topic and its messages. |
| Topic info | `done` | ``Features/Groups/TGTopicsViewController.m`` | Topic Info list with counts and settings. |
| Topic notifications | `done` | ``Features/Groups/TGTopicsViewController.m`` | Mute/sound for one topic. |
| Pinned topics manager | `done` | ``Features/Groups/TGTopicsViewController.m`` | Reorder and unpin from one list. |
| Hide the General topic | `done` | ``Features/Groups/TGTopicsViewController.m`` | Toggle from the topic menu. |
| Topic read state and badges | `done` | ``Features/Groups/TGTopicsViewController.m`` | Mentions, polls and reactions badges; clears reactions. |
| Broadcast group | `done` | ``src/Features/Groups/Core/TGGroupPermissions.m`` | Convert with confirmation. |
| Welcome messages | `done` | ``src/Features/Groups/Core/TGGroupPermissions.m`` | Welcome Message row on the group's edit page; a page to create, edit, swipe away and Delete All. Text only. |
| Automatic translation | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Switch writes the automatic-translation field. |
| Group usernames | `done` | ``src/Features/Groups/Core/TGGroupUsernames.m`` | Editable, active, disabled; remove and disable all. |
| Subscription links | `done` | ``src/Features/Groups/Core/TGGroupInvites.m`` | Paid invite link creation. |
| Discussion group row | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Linked Channel row on the edit page with the channel's name. |
| Editable header | `done` | ``src/Features/Groups/Core/TGGroupIdentity.m`` | Name and description are edited in the header of the edit page. |
| Public link row | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Group Type page: Public / Private, the t.me link and who can send. |
| Recent actions | `done` | ``src/Features/Groups/Core/TGGroupActions.m`` | Search in the list and Filter: official's kinds by section and the admins, Apply Filter; asks `getChatEventLog` with those filters. |
| Statistics with graphs | `done` | ``src/Features/Chat/TGStatisticsViewController.m`` | Overview and every graph drawn once into a picture; a Boosts row opens the boosts. |
| Boosts | `done` | ``src/Features/Chat/TGStatisticsViewController.m`` | OVERVIEW (Level, Premium Members, Existing Boosts, Boosts to Level Up), the boosters, LINK FOR BOOSTING. One row away from Statistics, not official's second tab; no Get Boosts via Gifts. |
| Bot info card | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | See Profiles; commands are only in the chat. |
| Affiliate program row | `done` | ``Features/BotsPayments/TGAffiliateSetupViewController.m`, `Features/Profile/TGEditPeerViewController.m`` | Bot owner's Edit has "Affiliate Program" with N% or Off before the @BotFather rows; it opens official's setup page (COMMISSION and DURATION stops that only grow on a running program, View Existing Programs, Start/Update behind the Warning alert, End Affiliate Program behind End Anyway). A channel's More menu and a visitor's badge row open Affiliate Programs: MY PROGRAMS with Open Bot / Copy Link / Leave, PROGRAMS from searchAffiliatePrograms with Join Program. The raw console is `TG_DEV` only. |
| Statistics and recent actions as settings rows | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Recent Actions on the edit page and Administrators; Statistics in the chat's avatar menu, as official. |
| Available-reactions label | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | All Reactions / the count / Disabled (`TGGroupReactionsLabel`). |
| Reactions settings | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | All Reactions, Some Reactions with a free choice, No Reactions. |
| Member rows | `done` | ``src/Features/Groups/TGMemberListViewController.m`` | Presence line ("online" in the accent colour or last seen), the tag, a swipe to Remove for an admin. |
| Member counts | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Group Settings shows Members, Permissions, Administrators from `administrator_count`, Member Requests and Removed Users counts, as official. |
| Member count is a disclosure | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Members row with the count opens the member list. |
| Join request rows | `done` | ``src/Features/Groups/Core/TGGroupPermissions.m`` | Face, name, bio and the date. |
| Invite-link rows | `done` | ``src/Features/Groups/Core/TGGroupInvites.m`` | Permanent, additional and revoked links in their own sections (`TGInviteLinkSubtitle`). |
| Group history screen | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Visible / Hidden page. |
| Group call entry | `done` | ``Features/Chat/Core/TGChatViewPinned.m`` | The strip under the chat's bar and the card in the chat open `TGGroupCallViewController`, which joins at once; the profile header's voice tile for owners and video-chat admins. |
| Video chat setup | `done` | ``src/Features/Groups/Core/TGGroupIdentity.m`` | Create/schedule, RTMP, recording, screen sharing, participants. |
| Group-call audio | `done` | ``CallEngine/GroupCall/TGGroupCallEngine.mm``, ``Features/Calls/TGGroupCallViewController.m`` | SFU join payload (`TGGroupCallSignaling`), ICE + DTLS-SRTP multi-SSRC demux (`TGGroupCallSrtp`), bounded Opus mixer (`TGGroupCallMixer`: 6 slots on Vintage/Legacy, 12 on Modern/Full), `VoiceProcessingIO` AudioUnit, local VAD speaking indicator, and per-participant mute/volume. SRTP leaves the RTP header extension clear (RFC 3711); muted sends silence, or the SFU stops forwarding the others. |
| Leave group | `done` | ``src/Features/Groups/Core/TGGroupSwitches.m`` | With confirmation. |
| Delete group for everyone | `done` | ``src/Features/Groups/Core/TGGroupActions.m`` | Owner-only path. |
| Clear history by date | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | Date picker, then `deleteChatMessagesByDate`. |
| Group sticker set | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | Pack picker for group stickers or custom emoji. |
| Group location | `done` | ``Features/Chat/TGChatToolsViewController.m`` | `setLocation` with map point. |
| Chat Tools | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | Event log, statistics, similar chats, moderation and appearance. |
| Group calls tab entry | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Removed: official has no Calls row in the group profile. |
| View with Topics entry | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | "View with Topics" pushes the topic list. |
| Import migration history | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | Reads a Telegram export from Documents. |
| Communities | `done` | ``Features/Groups/TGCommunitiesViewController.m`, `src/Features/Groups/Core/TGGroupEditPages.m`, `Features/Profile/TGProfileViewController.m`` | Group Settings has "Add Group to a Community", which opens Community: Create Community, then ADD TO AN EXISTING COMMUNITY with the communities this account may add to ("N chats"). A group already in one shows the community and the red "Remove Group from Community". The profile shows the community and "added to a community" draws as a card with View. |
| Scam / fake warning | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Official warning text and the Scam/Fake plate for groups and channels too. |
| Members tab / row with total | `done` | ``src/Features/Profile/TGProfileViewController+Media.m`` | A Members tab over 50 people, a section with the total under that. |
| Administrators row and screen | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Recent Actions, Aggressive Anti-Spam with the official info, the admins with their titles, Add Admin. |
| Removed / banned users screen | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Remove User, then REMOVED USERS with "Removed by"; a tap offers View User Info, Add To Group, Delete. |
| Linked channel row | `done` | ``src/Features/Groups/Core/TGGroupEditPages.m`` | Linked Channel row with the channel's name. |
| Verification note and verifier tools | `done` | ``src/Features/Profile/TGEditPeerViewController.m`` | Verification note in the header; Verify Accounts on a verifier bot's edit page, as official. |

## Channels & Comments

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Create a channel | `done` | ``src/Features/ChatList/Core/TGChatListCompose.m`` | New Channel form validates input (`TGNewChannelSanitizedInput`), calls `createSupergroupNamed:description:isChannel:YES`, uploads optional photo and opens the channel. |
| Post as an administrator | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Composer is enabled only with `can_send_basic_messages` or `can_be_edited`. |
| Read-only channel for subscribers | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Composer is replaced by a "Join" or "Mute" stand-in. |
| Join a channel | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | `joinChat` from the bottom bar. |
| Mute the channel | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Bottom-bar button toggles mute and redraws. |
| Subscriber count | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Header reads "N subscribers". |
| Verified check | `done` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Read from the channel's `verification_status`. |
| Channel header actions | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | Live Stream, Message or Discuss, Mute, Search, Leave and More, in the order of `peerInfoHeaderButtons`. |
| Channel Settings entry | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Managers open `TGGroupSettingsViewController` in channel mode. |
| Channel photo / name / description | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Editable through the same identity section as a group. |
| Public / private channel type | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Editable username switches the type. |
| Channel username management | `done` | ``src/Features/Groups/Core/TGGroupUsernames.m`` | Editable, active, disabled names; remove and disable all. |
| Public link on the profile | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | `TGProfileGroupInfoRows` puts the `t.me/<username>` (or invite) Link row with extra active usernames and QR accessory first on group/channel profiles. |
| Invite links | `done` | ``src/Features/Groups/Core/TGGroupInvites.m`` | The same Invite Links page as a group: dates, limits, QR, a revoked section. |
| Subscription invite links | `done` | ``src/Features/Groups/Core/TGGroupInvites.m`` | Creates a paid subscription link. |
| Sign messages | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | `sign_messages` switch in Permissions and Behaviour. |
| Post author signature | `done` | ``Features/Chat/Rendering/TGChatViewController+Layout.m` (`stampFor:`)` | Signed posts print the signature before the views in the stamp. |
| View count on a bubble | `done` | ``Features/Chat/Rendering/TGChatViewController+Cells.m` (`placeViewsEyeIn:`)` | Eye glyph and compact count (`TGCompactCount`) before the time on every post kind; checked on the 4S on 7 November 2026. |
| Forward count | `done` | ``Core/Model/TGMessageFlatten.m`` | `forwardCount` is flattened and drawn in the bubble's meta (`TGMessageMetrics`). |
| Message-level view statistics | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Views and reaction graphs in the Message Info sheet. |
| Channel statistics screen | `done` | ``Features/Chat/TGChatToolsViewController.m`` | See Groups & Forums: Statistics with graphs. |
| Event log | `done` | ``Features/Chat/TGChatToolsViewController.m`` | See Groups & Forums: Recent actions (search, filters). |
| Affiliate program | `done` | ``Features/BotsPayments/TGAffiliateProgramsViewController.m`` | See Groups & Forums: Affiliate program row. |
| Comments / discussion thread | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Resolves `linked_chat_id` and message thread, pushes the thread. |
| Comment count on a post | `done` | ``src/Features/Chat/Actions/TGChatActionsHoldMenu.m`` | "Leave a Comment" / "Show N Replies". |
| Linked discussion group row | `done` | ``src/Features/Profile/Core/TGProfileData.m`` | Shown as "discussion" on a channel. |
| Create a discussion group | `done` | ``Features/Chat/TGChatToolsViewController.m`` | `chooseDiscussionGroup` links or creates one. |
| Discussion row with the peer name | `done` | ``Features/Chat/TGChatToolsViewController.m`` | See Groups & Forums: Discussion group row. |
| Channel Direct Messages | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | Enables/manages the channel's DM tab and topics. |
| Direct Messages profile row | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | The "message" tile opens the channel's DM chat; the chat's bottom bar has the same button. |
| Channel admin rights | `done` | ``Core/Client/TGClient+Groups.m`` | See Groups & Forums: Per-admin rights editor. |
| Default admin rights presets | `done` | ``Features/Groups/TGAdminRightsViewController.m`` | Group and channel defaults chosen from Telegram's presets. |
| Granular member permissions | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | See Groups & Forums: Granular member permissions. |
| Slow mode | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | 0 to 1 hour presets. |
| Protected content | `done` | ``Features/Chat/TGChatToolsViewController.m`` | Toggle plus "answer protected-content request". |
| Translatable channel | `done` | ``Features/Chat/TGChatToolsViewController.m`` | Toggle and automatic translation setting. |
| Aggressive anti-spam | `done` | ``src/Features/Groups/Core/TGGroupSections.m`` | Switch plus false-positive report. |
| Channel reactions setting | `done` | ``Features/Chat/TGChatToolsViewController.m`` | See Groups & Forums: Reactions settings. |
| Channel sticker set | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | `groupStickers` / custom emoji pack selection. |
| Channel accent / theme / background | `done` | ``Features/Chat/TGChatToolsViewController.m`` | Accent, profile accent, theme, background, reset. |
| Sponsored messages | `done` | ``Features/BotsPayments/TGSponsoredMessagesViewController.m`` | Channel managers can enable and inspect ads. |
| Affiliate program | `done` | ``Features/BotsPayments/TGAffiliateProgramsViewController.m`` | See Groups & Forums: Affiliate program row. |
| Similar channels | `done` | ``src/Features/Profile/Core/TGProfileData.m`` | Row plus a list from `getChatSimilarChats`. |
| Revenue / star statistics | `dev-only` | ``src/Features/Settings/Pages/TGSettingsPagesPayments.m`` | The Premium, Stars and Gifts console is inside the `TG_DEV` debug section. |
| Channel post scheduling | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Same scheduled-send path as any chat. |
| Send As | `done` | ``src/Features/Groups/Core/TGGroupTools.m`` | Chooses the sender identity for a channel's messages. |
| Delete or leave a channel | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Owner deletes; others leave. |
| Clear channel history | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Per-chat clear with confirmation. |
| View a channel as a reader | `done` | ``src/Features/Chat/Core/TGChatViewData.m`` | Non-managers get the reader chrome and no composer. |
| Channel auto-delete timer | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | TTL applies to new messages. |
| Channel location | `done` | ``Features/Chat/TGChatToolsViewController.m`` | `setLocation` with a map point. |
| Post statistics on the bubble | `done` | ``Core/Model/TGMessageFlatten.m`` | View count draws in the bubble's meta (`TGChatViewController+Cells`). |
| Scam / fake warning | `done` | `—` | See Groups & Forums: Scam / fake warning. |
| Administrators screen | `done` | ``src/Features/Profile/Core/TGProfileFields.m`` | Administrators, Subscribers and Member Requests rows with counts for a channel's administrators; each opens its list. |
| Removed users screen | `done` | `—` | See Groups & Forums: Removed / banned users screen. |
| Boosts | `done` | `—` | See Groups & Forums: Boosts. |

## Voice & Video Calls (tgcalls)

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Start a 1:1 call | `done` | ``CallEngine/TGCall.mm`` | `createCall` with the supported protocol. |
| Call and video tiles respect the peer's permissions | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Call is gated by `can_be_called`; Video also needs `canEncodeVideoCall` (A5 or later, any iOS). |
| Incoming call ring | `done` | ``App/AppDelegate.m`` | `onIncomingCall` presents the call screen. |
| Incoming call over the lock screen and other apps | `partial` | ``extras/tweak/TGCallTweak.m``, ``App/TGTweakCalls.m`` | Jailbreak only, the LegacyTG Calls package: SpringBoard keeps the app running and draws the call with Accept and Decline. Checked on iOS 6.1.6; not yet run on iOS 7-12. |
| Accept a call | `done` | ``CallEngine/TGCall.mm`` | `acceptCall` then key exchange and media. |
| Hang up | `done` | ``CallEngine/TGCall.mm`` | `discardCall` with duration and connection id. |
| Call audio | `done` | ``CallEngine/Media/TGCallAudioEngine.mm`` | Incoming calls ring (`TGCallRinger`: a bundled 8 kHz mu-law ring, vibration every 2 s, the mute switch honoured) and outgoing ones play a ringback once the peer's phone rings; behind another app an incoming call is a local notification with the same ring. `TGCallAudioRoute` restarts the unit after a GSM call or an alarm and hands the speaker to headphones or Bluetooth; the proximity sensor darkens the screen in an audio call at the ear. `VoiceProcessingIO` AudioUnit, Opus encode/decode. The unit's thread only copies: Opus, SRTP and sending run on an encode thread, decoding on a decode thread kept ~80 ms ahead (on the iPod touch 4 doing it all in the callback skipped 60% of the unit's cycles both ways - the crackle; now 48000 samples/s, 0 skipped). Opus complexity 3 on the A4 (29% of it), 5 elsewhere. The playout target ignores the first second of a stream (the packets queued while connecting). Incoming packets go through a playout buffer (`TGCallJitter`: target from the 95th percentile of transit spread, 40-400 ms) and are decoded on the audio thread, so a lost packet is rebuilt from the next one's in-band FEC; what FEC cannot cover is filled by `TGCallExpand` (last pitch period repeated, full level for 20 ms then -3 dB per 20 ms, 20 ms blend back). Outgoing packets are 60 ms like the official client's, FEC share follows the peer's loss reports (2-25%). Dropouts per 20 s on the stand at 8% loss, 120+100 ms, 300 kbit/s: 40 ms, against 175 ms with Opus concealment alone, 1170 ms for decode-on-arrival and 5 ms for official NetEq. |
| Echo cancellation | `done` | ``CallEngine/Media/TGCallAudioEngine.mm`` | Uses `kAudioUnitSubType_VoiceProcessingIO`. |
| Mute microphone | `done` | ``CallEngine/TGCall.mm`` | Flag stops outgoing Opus frames. |
| Speaker / earpiece | `done` | ``CallEngine/TGCall.mm`` | `setSpeaker:` on the audio engine. |
| Call screen | `done` | ``Features/Calls/TGCallViewController.m`` | Avatar, name, status, timer, controls. |
| Minimise / return to call | `done` | ``Features/Calls/TGCallViewController.m`` | Shrinks to a bar and restores. |
| Call emoji key | `done` | ``Features/Calls/TGCallViewController.m`` | Shows the four-emoji key and its card. |
| Call rating after a call | `done` | ``Features/Calls/TGCallViewController.m`` | 1-5 stars, optional comment and problem list. |
| Call duration and status | `done` | ``Features/Calls/TGCallViewController.m`` | Clock plus TGCall state text. |
| Private video calls | `done` | ``Core/Platform/TGCapabilities.m``, ``CallEngine/Media/TGCallVideoEngine.mm`` | In release on Legacy+ and Vintage with hardware H.264: VideoToolbox on iOS 6–12 (checked on an iPod touch 4 with 6.1.6), VP8 through libvpx when the peer has no H.264. `stopCapture` drains the capture queue before invalidating VideoToolbox/VP8, `switchCamera` keeps the tier frame-rate cap, and `resetRemoteVideo` clears stale frames when the peer turns its camera off. `scripts/call_bench.sh` with `CALL_BENCH_VIDEO=1` passes both ways against tgcalls 9.0.0 (~378 of 400 frames decoded each side). |
| Video call engine | `done` | ``CallEngine/Signaling/TGCallV2Session.m`` | Video channel in NegotiateChannels (FID group; H.264 constrained baseline then VP8, VP8 alone without VideoToolbox), its own SRTP context, RTCP receiver reports, PLI and NACK both ways (last 128 sent packets kept; a hole in the peer's stream waits 2.5 round trips, 0.3-1 s, measured from NACK to resend, and is asked for again after 1.2 round trips; PLI repeats while a keyframe is awaited), keyframe on PLI and when the channel opens. Send rate follows the peer's loss reports (WebRTC's loss rule, 80 kbit/s to the tier ceiling); resends are one per packet per round trip and at most half the first sends. The decoder is asked for IOSurface only, not a pixel format: official iOS sends full-range H.264, and asking for 420v had every frame converted (55-85 ms on the iPod touch 4, now ~3 ms outside a call and 15-40 inside one); the NV12 shader takes the range as a parameter. One picture at most waits for the main thread. The peer's video is assembled on a thread of its own (`TGCallVideoIntake`), not the reader thread, which dropped audio behind it; a backlog past ~300 packets is skipped to the next keyframe, and the REMB ceiling sent with each report (400/700/1500 kbit/s by tier, a quarter less while the queue grows) keeps old phones from being sent 720p. P2P where `allow_p2p` (`Network/TGCallDirectPath.m`): host and STUN candidates beside the reflector's, direct ICE, the reflector again after 3 s without the direct path. A network change survives on the reflector path: 3-20 s with nothing through and a new address recover both ways on the stand, the reader waits out socket errors instead of ending, and the screen says Connecting... after 2 s without the peer's audio. libvpx's `clock_gettime` (iOS 10+) is answered by `Compat/clock_compat.c`: without it the first VP8 frame branched to 0 on iOS 6-9. |
| Local/remote video layout | `done` | ``Features/Calls/TGCallViewController.m`` | Full-screen remote once the peer's MediaState says its camera is on and a frame is decoded; own camera in the corner, also while an outgoing video call rings. |
| Switch camera | `done` | ``Features/Calls/TGCallViewController.m`` | Corner button in the call, Front/Back Camera in the preview. |
| Video preview before the camera goes out | `done` | ``Features/Calls/TGCallViewController.m`` | Official's "Video Preview" with Cancel and Continue; no Phone Screen choice, screen sharing cannot run here. Denied camera access gets official's alert with Settings. |
| MediaState over the data channel | `done` | ``CallEngine/Signaling/TGCallSctp.c`` | Minimal SCTP over DTLS answers dcsctp's INIT and opens or acks the "data" channel; mute and camera state go both ways, so the far side now shows our mute icon. |
| Video call from the profile and incoming video calls | `done` | ``CallEngine/TGCall.mm`` | `createCall is_video`; an incoming one says "Incoming Video Call" and starts with the camera on; video calls go to the speaker. |
| Call message in the chat | `done` | ``Core/Model/TGMessageFlatten.m`` | Direction, video flag, duration and missed state. |
| Call back from a call message | `done` | ``src/Features/Chat/Core/TGChatViewPinned.m`` | The call button on a call row starts a new call. |
| Recent calls list | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | `TGPeerRow` with avatar, kind, trailing date and info button. |
| All / Missed filter | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | `recentCallsFilter` filters the list; the empty state says "No missed calls". |
| Tapping a call redials | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Tap redials; the info button opens the profile with the recent calls. |
| Missed calls labelled "Missed" | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | `typeLabel` is "Missed" for a missed call and the row is destructive. |
| Call history paging | `done` | ``Core/Stores/TGSettingsStore+Privacy.m``, ``Features/Settings/Pages/TGSettingsPagesCore.m`` | `searchCallMessages` follows `next_offset` via `recentCallsFromOffset:completion:` and Load More row. |
| Empty call list | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Official "Your recent calls will appear here" / "You have no missed calls" empty state. |
| Optional Calls tab | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Switch in Recent Calls; `RootViewController` builds the tab when enabled. |
| Call log and debug diagnostics | `dev-only` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Inside `#if TG_DEV`; the release list has no diagnostics. |
| Clear call history | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Account-wide `clearAllCallMessages`. |
| Group call screen | `done` | ``Features/Calls/TGGroupCallViewController.m`` | Official VideoChatScreen layout: video tiles over the people in one scrolling page, 56 pt speaker / video / mic / leave, participant context menu with a volume slider, Video Preview before the camera, closes when the call ends; Start Now only with the right to manage video chats. Others' video is not shown (no SCTP data channel). |
| Join / leave a group call | `done` | ``Features/Calls/TGGroupCallViewController.m`` | Join returns the payload; Leave clears it. |
| End a group call | `done` | ``Features/Calls/TGGroupCallViewController.m`` | Confirmed end for the owner/admin. |
| Group-call participant list | `done` | ``Features/Calls/TGGroupCallViewController.m`` | Avatars, speaking, hand, mute, video, volume state. |
| Participant mute / volume / message / remove | `done` | ``Features/Calls/TGGroupCallViewController.m``, ``Features/Calls/TGGroupCallParticipantCell.m`` | Official's context menu on the row: volume slider 0–200%, Mute / Allow to Speak, Mute for Me, Send Message or Open Group/Channel, Remove; gated by TDLib's can_* flags. The separate participants page is gone. |
| Invite participants | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | `inviteVideoChatParticipants`, one or many. |
| Invite link and revoke | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Get, copy, revoke. |
| Decline an invitation | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Takes the invitation message id. |
| Group-call messages | `done` | ``Features/Calls/TGCallMessagesViewController.m`` | Send, list, delete one, delete all from a sender. |
| Group-call audio | `done` | ``CallEngine/GroupCall/TGGroupCallEngine.mm``, ``Features/Calls/TGGroupCallViewController.m`` | Builds the SFU join payload (`audio_source_id`, ICE ufrag/pwd, DTLS SHA-256 fingerprint), connects ICE + DTLS + multi-SSRC SRTP + Opus mixer (`TGGroupCallMixer`) over `VoiceProcessingIO`, syncs per-participant mute and volume (25–200%), and reports local speaking state. |
| Create a video chat | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Title, start date, video or RTMP. |
| Create a standalone group call | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | `createGroupCall` without a chat binding. |
| Schedule a video chat | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Start Scheduled before the call begins. |
| Default participant | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Server-provided sender list. |
| Video-chat title / messages / mute-new / start notification | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Each switch sends its own flag and reads back. |
| Start / end recording | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Audio, video landscape, video portrait, then stop. |
| RTMP URL get / replace | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Shows and copies URL plus key; replace asks first. |
| Screen sharing start / pause / resume / stop | `done` | ``Features/Calls/TGVideoChatSetupViewController.m`` | Sends the join payload and audio source. |
| Stream channels and segments | `done` | ``Features/Calls/TGVideoChatStreamViewController.m`` | Lists streams, fetches bytes, encrypt/decrypt samples. |
| Encrypt / decrypt group-call payload | `done` | ``Core/Client/TGClient+GroupCalls.m`` | Through `encryptGroupCallData` / `decryptGroupCallData`. |
| Mark myself speaking | `done` | ``Core/Client/TGClient+GroupCalls.m`` | `setGroupCallParticipantIsSpeaking`. |
| Group-call join payload | `done` | ``Core/Client/TGClient+GroupCalls.m`` | `joinGroupCall` returns TDLib's payload; nothing decodes it. |
| Video-chat participants in the chat profile | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | Calls row opens the call screen. |
| Phone-to-phone call acceptance | `done` | ``CallEngine/TGCall.mm`` | Calls use the 9.0.0 protocol and modern Telegram iOS accepts them. |
| New Call row | `done` | `—` | "New Call" add row opens the contact picker. |
| Active group calls above Recent Calls | `done` | `—` | ACTIVE GROUP CALLS section above Recent Calls. |
| Calls tab rows | `done` | `—` | The Calls tab uses the same peer rows as Recent Calls. |

## Settings & Appearance

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Tab bar follows an emoji theme | `done` | ``Core/Style/TGTheme.m`` | The tab bar's colour is part of its repaint check: an emoji theme's palette arrives after launch with the same theme id, and the bar had kept the fallback blue. |
| Root list | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Profile card, account rows, app settings, help, This Device, Log out. |
| Settings tab icon is the account photo | `done` | ``App/RootViewController.m`` | `updateSettingsTabAvatar` renders the account photo (24 pt rounded avatar, `UIImageRenderingModeAlwaysOriginal` on iOS 7+) as the Settings tab icon when available. |
| Settings search | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Search bar in root settings header filters pages and actions by title and keywords. |
| Accounts switcher | `done` | ``Features/Settings/TGAccountsViewController.m`` | Switch Account pushes the list: avatar (the file stays in that slot's TDLib directory), name, phone, Premium star, the last unread total each account reported, the active one ticked; a tap switches, a swipe offers Log Out, Add Account while under the limit. Log Out on an account that is not running switches to it and sends `logOut` once it is ready; after any sign-out the slot leaves the list and the next account becomes active instead of the login screen. Inactive accounts show their last known count: only the active slot runs TDLib. Tests: `TGClientAccountSlotsTests`. The list checked on the iPod touch 4 with one account; switching and Log Out not run on a device. |
| Four account slots | `done` | ``Core/Client/TGClient+Accounts.m`` | Four accounts for everyone; each slot has its own TDLib directory. Official keeps a free account at three, but only in the client (maximumNumberOfAccounts), and a Premium limit Telegram's server does not check is open here. Test: `TGClientAccountSlotsTests.testSlotLimit_FourWithoutPremium`. |
| My Profile row | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Opens the account's own profile. |
| Account header | `done` | ``Features/Settings/TGSettingsViewController.m`` | `profileHeaderRow` draws rounded avatar, full name, and `+phone • @username` via `TGProfileHeaderRowCell`. |
| QR and Edit bar items | `done` | ``Features/Settings/TGSettingsViewController.m`` | QR Code on the left and Edit on the right of the Settings root. |
| Top edit block | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Account card has My Profile, Change Profile Photo, Set Username (when unset), and Emoji Status (Premium). |
| Emoji Status | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Gated on Premium (`TGSettingsShowsEmojiStatusRow`), opens `TGEmojiStatusViewController`. |
| Saved Messages | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Opens the saved-messages chat. |
| Recent Calls page | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Filter, New Call, peer rows with info button, active group calls. |
| Devices / sessions | `done` | ``Features/Settings/TGSessionsViewController.m`` | Pushes `TGSessionsViewController`; rows show device model, platform, location and online/last-active date on 2 lines (`TGSessionRowDetail`). |
| Devices row value | `done` | ``Features/Settings/TGSettingsFormatting.h`` | `TGSettingsDevicesValue` returns total session count (`otherSessions + 1`) or "Add Device" when 0. |
| Chat Folders page | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Displays inline per-folder chat counts (`TGFoldersPageModel`), Create New Folder, recommended folders, and full folder editor. |
| Folder rows | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Rows display formatted chat count (N chats). |
| My Stories | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Opens the profile's Stories tab. |
| Proxy | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Add, enable, edit and remove proxies. |
| Proxy row value | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Proxy row is shown only when a proxy is configured (`proxyDetail.length > 0`) with its hostname or On/Off status. |
| Notifications and Sounds | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Official order: category pages with exceptions, Reactions, in-app switches, names on lock-screen, badge counter, New Contacts, reset. |
| Notification warning badge | `done` | ``Features/Settings/Pages/TGSettingsPagesCore.m`` | Red ! on Notifications and Sounds while iOS notifications are off. |
| Privacy and Security | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Security, six rules, messages, close friends, contacts, account status, payments, link. |
| Data and Storage | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Cache, Data Usage, Auto-Download, Save to Photos, Web Browser and Proxy; File Tools and network diagnostics are gated behind `TG_DEV`. |
| Appearance | `done` | ``Features/Settings/TGSettingsViewController+AppearancePages.m`` | Themes (light and dark official files), text size, Message Corners (`bubbleCornerRadius`), Tap to Show Next Media, wallpaper, defaults, emoji themes, Your Color, and Auto-Night Theme. |
| Power Saving | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Master Power Saving Mode switch, Auto-Enable Below battery threshold (`TGPowerSavingThresholdLabel`), plus sticker, wallpaper and GIF controls (Vintage keeps GIFs + master). |
| Language | `done` | ``src/Core/Support/TGLocalization.h`` | Pack picker downloads official Telegram language packs; 1900+ `TGLocalized` / `TGLocalizedPlural` calls translate the app UI. |
| Language row value | `done` | ``Features/Settings/TGSettingsViewController.m`` | Uses the pack's `native_name` ("Русский", etc.) when available. |
| Language pack tools | `dev-only` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | The string editor lives on the dev language page. |
| Stickers and Emoji | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Opens pack management. |
| Telegram Premium | `done` | ``Features/Settings/TGPremiumViewController.m`` | Full Premium screen showing state, plans (with `Upgrade` mark), feature list; tapping a plan warns that payment is not supported on this device and offers opening `@PremiumBot` for checkout on the primary device. |
| Send a Gift | `done` | ``Features/Settings/Pages/TGSettingsPagesCore.m``, ``Features/Profile/TGProfileViewController+Actions.m`` | Release Settings row picks a recipient and opens the gift catalog; profile More > Send a Gift sends via `sendGift`. |
| Telegram Business | `done` | ``Features/Settings/TGSettingsViewController+Tier2.m`` | Opens `TGBusinessViewController`. |
| Business and Premium gating | `done` | ``Features/Settings/Pages/TGSettingsPagesCore.m`` | Business row is gated on `TGSettingsShowsEmojiStatusRow(me)` (active Premium). |
| Help rows | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Official three Help rows: Ask a Question, Telegram FAQ, and Telegram Features (`openTelegramTips`). |
| Ask a Question intro | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | `openSupport` shows the volunteer support intro alert with FAQ and Ask a Volunteer choices before opening support chat. |
| Telegram FAQ in-app | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | `openFAQ` loads `https://telegram.org/faq` in-app via `TGInstantViewController` (with Safari fallback). |
| This Device | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Tier, software, hardware and per-feature availability. |
| Log out | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Confirmation, then `logOut`. |
| Section order | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Header, account card, optional proxy, Saved/Calls/Devices/Folders, Notifications/Privacy/Data/Appearance/Power/Language, Premium/Stars/Business, Help, Device, Log out. |
| No duplicate Chat Themes row | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Settings root has no duplicate Chat Themes row; Chat Themes lives inside Appearance. |
| Appearance preview | `done` | ``src/UI/Rows/TGChatPreviewRowCell.m`` | Draws sender, reply quote, incoming/outgoing bubbles (`TGBubbleBackImage`), timestamps and live wallpaper. |
| Theme list | `done` | ``Features/Settings/TGSettingsViewController+AppearancePages.m`` | Visual theme carousel (`TGThemeCardsRow`) and emoji/custom theme grid (`TGThemeGridRow`). |
| Chat theme picker | `done` | ``Features/Settings/TGSettingsViewController+AppearancePages.m`` | `chatThemesSections` displays emoji and custom themes and applies any selection live via `selectThemeId:`. |
| Accent colour chooser | `done` | ``Features/Profile/TGProfileAppearanceViewController.m`` | Profile and Name tabs with live `TGProfileHeaderView` / reply preview, diagonal swatches, and pattern icon picker. |
| Chat background page | `done` | ``Features/Settings/TGBackgroundsViewController.m`` | Local textures, Telegram's backgrounds and the colour/gradient editor; profile More > Change Wallpaper opens it for one chat ("Choose Wallpaper", from Photos, Remove Wallpaper). Fixed 7 December 2026: the grid stayed empty because it waited on `getBackgrounds`, which TDLib does not have (`getInstalledBackgrounds` already carries the stock set), and every stock background had a check, because TDLib's `is_default` marks the stock set, not the current one. Test: `TGParitySettingsTests.testBackgrounds_OneCheckAndNotEveryStockBackground`; `scripts/lint_tdtypes.sh` now fails on any request type the scheme lacks. |
| Background colour, gradient and pattern | `done` | ``Features/Settings/TGBackgroundEditorViewController.m`` | Full color and linear gradient wallpaper editor with live bubble preview and palette presets. |
| Photo wallpaper crop, blur and motion | `done` | ``src/UI/Controllers/TGWallpaperPreviewController.m`` | Background Preview supports pinch-zoom/pan crop (`cropScroll` 1–3×, `croppedImageIfZoomed`), Blurred, Motion (16 pt parallax, iOS 7+), dimming slider, and Set / Apply for Me / Apply for Me and Name. |
| Your Color row | `done` | ``Features/Settings/TGSettingsViewController+AppearancePages.m`` | One "Your Color" row opens the profile appearance screen. |
| Night Theme and Auto-Night | `done` | ``Core/Style/TGTheme.h`` | Dark themes and Night Blue built-in; Auto-Night scheduled mode with From/To time picker in Appearance settings. |
| Bubble corners editor | `done` | ``Core/Style/TGTheme.m``, ``Features/Settings/TGSettingsViewController+AppearancePages.m`` | `bubbleCornerRadius` (4–22 pt, default 16 pt) persisted in `NSUserDefaults`, editable via Appearance > Message Corners (8/12/16/20 pt), invalidates `TGBubbleBackImage` cache live. |
| Folder editor | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Rename, add/remove chats, Exclude Muted / Read / Archived, Tag Color (`TGFolderColorName`), Share Folder, New Chats, Default Icon and Delete Folder. |
| Sticker and emoji settings | `done` | ``Features/Media/TGStickerPacksViewController.m`` | SETTINGS section with Suggest by Emoji and Loop Animated Stickers toggles alongside packs, archive and custom emoji. |
| Quick reaction setup | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Dedicated Quick Reaction page (`TGPageKindSettings`) showing the current reaction preview and checkmarked picker calling `setDefaultReactionEmoji:`. |
| Reaction notifications | `done` | ``Features/Settings/TGReactionNotificationsViewController.m`` | Messages and stories sources, sender name and sound on their own page. |
| Quick reply list | `done` | ``Features/Chat/TGQuickRepliesViewController.m`` | Prefixes shortcut names with `/` (`TGQuickReplyDisplayTitle`) and places `+ New Quick Reply` at the top of the list. |
| Text size | `done` | ``Core/Style/TGTheme.m`` | `TGTextSizeViewController` slider adjusts `messageFontSize` and updates `TGStyleSetTextScaleDelta` across the entire UI. |
| Sticker pack rows | `done` | ``Features/Media/TGStickerPacksViewController.m`` | Owned, trending and archived pack rows decode and display cover sticker artwork (`TGStickerPackThumbFileId` -> `TGRowTrailingImage`). |
| Root wording | `done` | ``Features/Media/TGStickerPacksViewController.m`` | Sticker page title matches official "Stickers and Emoji". |
| Settings navigation bar | `done` | ``Features/Settings/TGSettingsViewController.m`` | `viewWillAppear:` restores the navigation bar if hidden (`setNavigationBarHidden:NO`). |
| Dark background editing | `done` | ``Features/Settings/TGBackgroundsViewController.m`` | Automatically follows active theme dark/light state. |
| Telegram Defaults presentation | `done` | ``Features/Settings/TGSettingsViewController+AppearancePages.m`` | `TGDefaultBackgroundDetail` shows the background's readable name or "Chat Wallpaper" without raw ids or type names. |
| Design: iOS 7+ navigation bar | `n/a` | ``Core/Style/TGTheme.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Design: iOS 7+ tab bar | `n/a` | ``Core/Style/TGTheme.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Design: accent and values | `n/a` | ``Core/Style/TGTheme+Colours.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Design: text and separators | `n/a` | ``Core/Style/TGThemeInternal.h`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Design: section headers and footers | `n/a` | ``Features/Settings/TGSettingsViewController.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Design: Settings row rhythm | `n/a` | ``Core/Style/TGStyle+Metrics.h`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Design: profile header and actions | `n/a` | ``Features/Profile/TGProfileViewController.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: profile details | `n/a` | ``src/Features/Profile/Core/TGProfileHeader.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: shared-media tabs | `n/a` | ``src/Features/Profile/Core/TGProfileDetails.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: contact rows | `n/a` | ``Features/Contacts/TGContactsViewController.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: avatars | `n/a` | ``Views/Icons/TGIcons+Avatars.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: badges | `n/a` | ``UI/Controls/TGBadge.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: large buttons | `n/a` | ``UI/Controls/TGButton.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: empty state | `n/a` | ``UI/Overlays/TGEmptyView.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat metrics. |
| Design: Settings icons | `done` | ``Views/Icons/TGIcons+Menu.m`` | All 21 Settings root icons resolve to dedicated paths in `TGIconPaths` with no fallback shapes. |
| Design: profile has no "Info" title | `done` | ``src/Features/Profile/Core/TGProfileLifecycle.m`` | The bar is empty until the name scrolls under it. |
| Design: iOS 7+ section insets | `n/a` | ``Core/Style/TGTheme.m`` | Look follows UIKit (skeuomorphic on iOS 6, native UIKit on iOS 7+); not custom iOS 15+ flat chrome. |
| Stars row | `done` | `—` | Telegram Stars row with the balance opens `TGStarsViewController` (balance, All Transactions). |
| Telegram Tips | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Telegram Features row in Help opens `@TelegramTips` (`openTelegramTips`). |
| Language translation controls | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Translate Messages section (`Show Translate Button`, `Translate Entire Chats`, `Do Not Translate`). |
| Show next media on tap | `done` | ``Features/Settings/TGSettingsViewController+AppearancePages.m``, ``Features/Media/Core/TGMediaViewerChrome.m`` | Appearance > Tap to Show Next Media (`TGMediaTapNext`) controls left/right third tap navigation in `TGMediaViewer`. |
| App icon picker | `n/a` | `—` | Alternate app icons (`setAlternateIconName:`) do not exist on iOS 6–10.2. |
| Settings row badges | `done` | ``src/UI/Rows/TGRowCell.m`` | Red `!` badge via `TGRowBadge` (Notifications warning) and device count via `TGSettingsDevicesValue`. |

## Privacy & Security

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Encrypted local database | `done` | ``Core/Client/TGClient.m`` | Every install: a 32-byte key in the keychain (after first unlock) goes to `setTdlibParameters`. A database from an older build answers 401, opens with the empty key and is re-keyed once the account is ready; on the iPod touch 4 the next launch reached ready 1.0 s after the parameters. |
| Data protection on app files | `done` | ``Core/Client/TGClient+Accounts.m`` | `NSFileProtectionCompleteUntilFirstUserAuthentication` on the data root and everything in it, walked on each launch off the main thread because iOS 6 does not pass a directory's class to new files; 3381 files on the first iPod launch, none after. |
| Passcode row at the top of Security | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Passcode Lock is the first Security row; the page has on/off/change and auto-lock. |
| Passcode on / off / change | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | 4-digit code with a confirmation step. |
| Auto-lock timeout | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Immediately, 1 min, 5 min, 1 hour or disabled. |
| Lock icon on the chat list | `done` | ``src/Features/ChatList/Core/TGChatListHeader.m`` | Tap locks immediately; the button exists only when a passcode is set. |
| Lock on launch / foreground | `done` | ``App/AppDelegate.m`` | Unlock sheet after launch and when `shouldLockOnForeground`. |
| Touch ID / Face ID | `done` | ``Core/Platform/TGPasscode.m``, ``Features/Settings/TGPasscodeViewController.m`` | Runtime-loaded `LAContext` biometrics toggle in Passcode Lock and automatic unlock prompt on lock screen. |
| Wrong-passcode data wipe | `done` | ``Core/Platform/TGPasscode.m``, ``Features/Settings/TGPasscodeViewController.m`` | Erase Data toggle in Passcode Lock logs out and clears passcode after 10 consecutive failed unlock attempts. |
| Two-step verification | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | Set, change, recovery address, turn off, forgot password. |
| Two-step screen detail | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | `passwordStateWithCompletion:` loads `hint`, `recoveryPattern` and `pendingResetDate` and displays them via `TGSettingsTwoStepSummaryText` in Two-Step Verification. |
| Login email address | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Set, verify, resend, remove. |
| Login Email row value | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Login Email row shows `passwordState[@"loginEmail"]` when set. |
| Change phone number | `done` | ``src/Features/Settings/TGChangePhoneFlow.m`` | Change Number in Edit Profile; until 5 December 2026 the flow had no row that opened it. |
| Temporary password | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Create a one-time password for another device. |
| Application verification | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Shows required/none and submits the code. |
| Current session | `done` | ``Features/Settings/TGSessionsViewController.m`` | Row detail: device model and platform, TDLib's location (the IP only when it has none), then online for this device or the last-active date for the others, on two lines (`TGMetricSessionRow`). Checked on the iPod touch 4. Test: `TGAccountPrivacyRowsTests.testSessions_DetailAndTtlUseTheirOfficialShape`. |
| Other sessions | `done` | ``Features/Settings/TGSessionsViewController.m`` | Each row opens sign-out and its call/secret-chat switches. |
| Session row detail | `done` | ``Features/Settings/TGSessionsViewController.m`` | `TGSessionRowDetail` displays `model`, `platform`, `location`, and `lastActiveText` (or `online`) on 2 lines (`TGMetricSessionRow`). |
| Terminate one session | `done` | ``Features/Settings/TGSessionsViewController.m`` | Confirms then `terminateSession`. |
| Terminate all other sessions | `done` | ``Features/Settings/TGSessionsViewController.m`` | `terminateAllOtherSessions`. |
| Inactive session timeout | `done` | ``Features/Settings/TGSessionsViewController.m`` | 1 week to 1 year. |
| Connected websites | `done` | ``Features/Settings/TGWebsitesViewController.m`` | Per-site sign-out and sign out all. |
| QR scanner for login links | `done` | ``Features/Settings/TGSessionsViewController.m`` | Camera scanner opens a t.me link. |
| Blocked users list | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Peer rows with avatars and "Block User..." to add. |
| Blocked users count | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Privacy and Security loads `blockedUsersWithCompletion:` and displays the blocked count on the Blocked Users row. |
| Block a person | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | From the profile's More menu. |
| Last Seen privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Everybody / My Contacts / Nobody plus Always / Never share exception lists (`TGPrivacyRuleViewController`). |
| Profile photo privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Three choices with exception lists, and Set Public Photo when not everyone sees the photo (`TGPrivacyOffersPublicPhoto`). |
| Phone number privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Three choices with exceptions; Finding by Phone Number is its own row. |
| Calls privacy | `done` | ``Features/Settings/TGPrivacyRuleViewController.m`` | Three choices with exceptions plus the Peer-to-Peer (`AllowPeerToPeerCalls`) sub-page inside Calls privacy. |
| Group invite privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Group Invites is one of the six three-choice rows. |
| Forwarded-message link privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Forwarded Messages is one of the six three-choice rows. |
| Birthday privacy | `done` | ``Features/Profile/TGEditProfileViewController.m`` | Birthday privacy is chosen in Edit Profile. |
| Bio privacy | `done` | ``src/Features/Settings/TGSettingsViewController.m`` | Bio has its row in Privacy and a line under the field in Edit Profile. |
| Gifts privacy | `done` | ``Features/Settings/TGPrivacyRuleViewController.m`` | Gifts privacy (`AutosaveGifts`) includes Show Gift Button and 5 Accepted Gift Types switches wired to `setGiftSettings`. |
| Voice message privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Voice Messages row (`AllowPrivateVoiceAndVideoNoteMessages`). |
| Added-by-phone privacy | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Finding by Phone Number row (`AllowFindingByPhoneNumber`). |
| Privacy exception lists | `done` | ``Features/Settings/TGPrivacyRuleViewController.m`` | Dedicated privacy rule screen with Always Allow / Never Allow contact pickers and live TDLib sync. |
| Privacy row order and wording | `done` | ``Features/Settings/TGSettingsViewController.m`` | Eleven rows in official order: Last Seen, Photos, Phone, Bio, Birthday, Calls, Voice, Groups, Finding by Phone, Forwards, Gifts. |
| Read receipts | `done` | ``Features/Settings/TGPrivacyRuleViewController.m`` | Hide Read Time switch inside Last Seen & Online (`ShowStatus`), backed by `readDatePrivacySettingsWithCompletion:` / `setReadDateShown:`. |
| Delete messages by default | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Four presets plus Set Custom Time (1–365 days via `TGSettingsAutoDeleteSecondsForDays`). |
| Messages from unknown users | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Messages privacy page (`openMessagesPrivacyPage`) with Allow from Everybody toggle and Charge for Messages Stars price (`setNewChatPrivacyAllowUnknown:paidMessageStars:`). |
| Personal chat | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Choose a personal chat. |
| Inactive groups | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | List and leave. |
| My public chats | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Lists public chats. |
| Close friends | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Picker and count. |
| Close birthdays | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | `showCloseBirthdaysList` shows contacts with upcoming birthdays (tap opens profile) plus Hide Birthdays action. |
| Suggest frequent contacts | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Writes `disable_top_chats`. |
| Delete synced contacts | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Confirmed `clearImportedContacts`. |
| Data sub-screen | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | `openPrivacyDataSettings` offers Delete Synced Contacts, Clear Payment and Shipping Info, Clear All Cloud Drafts, and Secret Chats Link Previews switch. |
| Freeze state | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Dates, appeal link, open appeal. |
| Subscription state | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Reads the account's subscription record. |
| Age verification | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Shows the parameters Telegram sent. |
| reCAPTCHA request | `n/a` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Shows request details; native reCAPTCHA SDK / external web challenge is not supported on iOS 6. |
| Verify an email address | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Send code, enter it, store the address. |
| Orders and payment data | `n/a` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Card/external payments are intentionally disabled on iOS 6 for security; clearing saved payment/shipping data (`deleteSavedOrderInfo`) still works. |
| Delete saved payment credentials | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Account-wide confirmed delete. |
| My link | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Copies the account's t.me link. |
| Protected content flag | `done` | ``Features/Chat/TGChatToolsViewController.m`` | Copy/forward/save are blocked in a protected chat; no screenshot guard. |
| Session secret-chat and call switches | `done` | ``Features/Settings/TGSessionsViewController.m`` | Per-session accept calls / accept secret chats. |
| Storage: KEEP MEDIA options | `done` | ``Features/Settings/TGStorageViewController.m`` | Keep Media options sheet (3 days, 1 week, 1 month, Forever) backed by TDLib option. |
| Storage: maximum cache size | `done` | ``Features/Settings/TGStorageViewController.m`` | Maximum Cache Size options sheet (5 GB, 20 GB, 50 GB, No Limit) backed by TDLib option. |
| Storage: category rows and selection | `done` | ``Features/Settings/TGStorageViewController.m`` | Category rows toggle multi-selection (`toggleKinds:`) and show a Clear Selected button with the selected byte total. |
| Storage: chats view and per-chat exceptions | `done` | ``Core/Stores/TGSettingsStore+Storage.mm``, ``Features/Settings/TGStorageViewController.m`` | CHATS section lists per-chat cache usage from `getStorageStatistics` and clears individual chats via `optimizeStorage` (`chat_ids`). |
| Storage: category split and colours | `done` | ``Core/Stores/TGSettingsStore+Storage.mm`` | Six buckets (Photos, Videos, Files, Music, Voice, Stickers) plus Other (`fileTypeProfilePhoto`, `fileTypeThumbnail`, `fileTypeWallpaper`, `fileTypeUnknown`) with chart palette colours. |
| Clear Cache amount | `done` | ``Core/Stores/TGSettingsStore+Storage.mm`` | Clear Selected sends explicit `file_types` for every chosen category including Other (thumbnails, profile photos, wallpapers). |
| Data & Storage summaries | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Cache row shows `TGBytes(rootCacheBytes)` and Data Usage shows `TGBytes(networkReceived + networkSent)`. |
| Network Usage screen | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | `TGDataUsageViewController` displays Data Received, Data Sent, "Your data usage since …" footer, and Reset Statistics confirm. |
| Per-connection auto-download | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Cellular and Wi-Fi pages edit the medium and high presets, with Reset. |
| Auto-download summary | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Cellular shows the medium preset's photo size, Wi-Fi the high preset's, as TDLib's presets mean. |
| Mobile/Wi-Fi caps | `done` | ``Core/Stores/TGSettingsStore+Storage.mm`` | `setAutoDownloadOverMobile` copies TDLib's medium/high presets; 10 MB is only the fallback when TDLib returns none, and no screen calls it. |
| Autosave per peer type | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Private Chats, Groups and Channels sections with Photos/Videos switches plus Add/Remove Exceptions. |
| Autosave exception rows | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Resolves chat titles (`TGChatNameForId`), supports Add an Exception (`setAutosaveSettingsForChat:`) and per-row Open / Remove (`removeAutosaveExceptionForChat:`). |
| Archive and mute non-contacts | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Automatically Archive switch lives in Privacy and Security (`archive_and_mute_new_chats_from_unknown_users`). |
| Custom sounds assignment | `done` | ``Features/Settings/TGNotificationCategoryViewController.m`` | Category and exception Sound pickers list Default, None, and all `savedNotificationSoundsWithCompletion:` tones and call `setScope:soundId:`. |
| Incomplete login attempts | `done` | ``Features/Settings/TGSessionsViewController.m`` | `INCOMPLETE LOGIN ATTEMPTS` section lists `unconfirmedSessions` (`isUnconfirmed` / `is_password_pending`) above Active Sessions. |
| Saved music privacy | `done` | ``Features/Settings/TGSettingsViewController.m`` | `ShowProfileAudio` ("Saved Music") row in `privacySettings` / `privacyTitles` with full rule and exception editor. |
| Passkeys | `n/a` | `—` | Requires iOS 16+ `ASAuthorizationController` / WebAuthn; unavailable on iOS 6–12. |
| Badge section | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | `BADGE ICON` section has Include Muted Chats and Count Unread Messages switches. |
| In-app notifications | `done` | ``Core/Support/TGInAppAlert.h`` | In-App Sounds, Vibrate and Preview, and Names on lock-screen. |
| Notification permission banner | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | The page says so when iOS notifications are off. |
| Automatic power saving | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Power Saving Mode master switch and Auto-Enable Below battery threshold (`10%–50%`). |
| Contact joined Telegram | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | New Contacts switch in Notifications backed by `setContactJoinedNotifications:`. |

## Notifications & Keep-Alive

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Notification scopes | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Three mute switches under "Show notifications for". |
| Message previews per scope | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Three preview switches in a second card. |
| Category sub-pages | `done` | ``Features/Settings/TGNotificationCategoryViewController.m`` | Private Chats, Groups and Channels push a page with the scope switch, Message Preview, Sound and the exceptions. |
| Notification exceptions list | `done` | ``Features/Settings/TGNotificationCategoryViewController.m`` | Peer rows with the state line; a tap opens the exception page, swipe deletes, Delete All Exceptions asks first. |
| Per-chat notification settings | `done` | ``Core/Client/Chats/TGClient+ChatFolders.mm`` | Muting rewrites all 16 fields from the chat's stored record; both the JSON and the native `updateChatNotificationSettings` paths keep that record whole. |
| Scope settings preserve fields | `done` | ``Core/Stores/TGSettingsStore+Notifications.m`` | `updateScope:` reads the scope back and resends every field, story and mention flags included. |
| Custom sounds list | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Add from bundle or MP3, play, inspect, remove. |
| Assign a custom sound | `done` | ``Features/Settings/TGNotificationExceptionViewController.m`` | The category Sound row and the exception page pick Default, None or a saved sound (TDLib -1 / 0 / id; the picker had -1 and 0 swapped). |
| Message reactions | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Switch, default reaction and clear recent. |
| Reaction source detail | `done` | ``Features/Settings/TGReactionNotificationsViewController.m`` | Notifications > Reactions: messages and stories, each Everyone or My Contacts, Show Sender's Name and Sound. Poll votes have no row in official either. |
| Story notifications | `done` | ``Features/Stories/TGStorySettingsViewController.m`` | Per-chat story notification exceptions. |
| Reset all notifications | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Confirmed `resetAllNotificationSettings`. |
| Active Notifications | `dev-only` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | The screen is reachable only from the `TG_DEV` debug section. |
| In-app notification banner | `done` | ``UI/Overlays/TGInAppNotificationBanner.m`` | Banner with the chat's photo; In-App Sounds, In-App Vibrate and In-App Preview decide sound, vibration and the banner. |
| Notification warning badge | `done` | ``Features/Settings/Pages/TGSettingsPagesCore.m`` | Red ! on Notifications and Sounds while iOS notifications are off. |
| Push registration | `done` | ``Core/Client/TGClient+Auth.m`` | `registerDevice` on sign-in; needs the APNs certificate to deliver. |
| Push opens the chat | `done` | ``Core/Client/TGClient+Auth.m`` | `processPushNotification` and `getPushReceiverId` route to the chat and message. |
| Push payload privacy | `n/a` | ``Core/Client/TGClient+Auth.m`` | Payload encryption is TDLib's and the server's; the client only registers the token. |
| Pinned and mention flags | `done` | ``Core/Client/Chats/TGClient+ChatFolders.mm`` | Muting carries both flags and their `use_default_` pairs over from the stored record. |
| Add an exception | `done` | ``Features/Settings/TGNotificationCategoryViewController.m`` | Add an Exception lists the category's chats and opens the exception page with Add. |
| Notification permission banner | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Permission denial warning shown when notifications disabled in iOS Settings. |
| Badge settings | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Include Muted Chats and Count Unread Messages switches. |
| In-app sounds and vibration | `done` | ``Core/Support/TGInAppAlert.h`` | In-App Sounds, In-App Vibrate and In-App Preview, kept on the device as official keeps them. |
| Display names on the lock screen | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Names on lock-screen; local notifications drop the chat name when it is off. |
| Contact joined Telegram | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | New Contacts writes TDLib's `disable_contact_registered_notifications`. |
| Muted-until wording | `done` | ``Features/Settings/TGSettingsFormatting.h`` | Always On, Always Off, Muted until <time>, then Sound: Custom and Show/Hide Preview, as official. |

## Authentication & Multi-Account

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Sign in by phone and code | `done` | ``Features/Auth/TGLoginViewController+Steps.m`` | Phone, code and password steps are driven by `authorizationStateWait*`. The keyboard closes on a drag or a tap on empty space (`TGKeyboardDismissal`, shared with every TGTableViewController screen); on iOS 6 the phone pad had no way to close. Not host-testable (UIKit gestures). |
| Sign-in error alerts | `done` | ``Core/Support/TGErrorText.m``, ``App/AppDelegate.m`` | Official Login.* wording (Invalid phone number, please try again. / Invalid code, please try again. / Code expired, please start over. / Too many attempts, please try again later. / Invalid password), Login.UnknownError for the rest; TDLib's own text never reaches the alert. Test: `TGErrorTextTests.testLoginErrorsUseOfficialPhrases`. |
| Launch screen | `done` | ``App/TGAuthRoute.m`` | A slot that never reached `authorizationStateReady` starts on a spinner, not the chat list, until TDLib names the step (~1 s); Log Out waits on the same spinner for the next client's phone step. Dev builds keep the showcase chats. B36 covers the signed-out route. |
| Country and phone prefix | `done` | ``Features/Auth/TGCountryPickerViewController.m`` | The Country row pushes official's list: search bar, every country A-Z under letter headers with the index, flag, name and code; it replaced a search alert that listed at most 20 matches. `getCountryCode` preselects; signed out, the guessed country is named from `getCountries`: `getCountry` is 401 before authorization (B38). |
| Sign-up name | `done` | ``Features/Auth/TGLoginViewController+Steps.m`` | `registerUser` with first and last name and the terms text. |
| Terms of service | `done` | ``Features/Auth/TGTermsViewController.m`` | Terms screen; Accept sends `acceptTermsOfService`. |
| Two-step verification password | `done` | ``Core/Client/TGClient+Auth.m`` | `checkAuthenticationPassword`, hint and email recovery steps. |
| Forgot password | `done` | ``Core/Client/TGClient+Auth.m`` | `requestPasswordRecovery`, `checkAuthenticationPasswordRecoveryCode`, `recoverPassword`; hint shown. |
| Email address step | `done` | ``Features/Auth/TGLoginViewController+Steps.m`` | `authorizationStateWaitEmailAddress` / `WaitEmailCode` have steps. |
| QR login | `done` | ``Features/Auth/TGLoginViewController+Steps.m`` | "Log in by QR Code" under the phone step again (official iOS keeps it behind DEBUG; removed in the 8 November parity wave, restored on request); `requestQrCodeAuthentication`, the QR step draws a locally generated code. The QR step no longer offers "QR Code" to paste a link: that is `confirmQrCodeAuthentication`, which TDLib refuses with 401 before sign-in. |
| Scan a QR link | `done` | ``Features/Auth/TGQRViewController.m`` | Camera scanner confirms through `confirmQrCodeAuthentication`. |
| Web login token | `n/a` | ``Core/Stores/TGAccountStore+Auth.m`` | `checkAuthenticationWebToken` is "for official Telegram apps only" (td_api.tl): the server refuses it from a third-party `api_id`, and the official native clients have no screen that opens it. The store call stays; no login row is added. |
| Firebase-delivered SMS code | `done` | ``Core/Client/TGClient+Auth.m`` | `sendAuthenticationFirebaseSms`. |
| Login with Telegram (OAuth) | `dev-only` | ``Core/Client/Audit/TGClient+OAuth.m`` | Only in the `TG_DEV` bot console; `updateNewOauthRequest` has no release screen. |
| Passkeys | `dev-only` | ``Core/Client/TGClient+BotSession.m`` | The calls are in the `TG_DEV` bot console; iOS 6 cannot produce an attestation. |
| Change phone number | `done` | ``Core/Client/TGClient+Auth.m`` | `sendPhoneNumberCode`, `checkPhoneNumberCode`, resend and missing-code report. |
| Temporary password | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | `getTemporaryPasswordState` and `createTemporaryPassword`. |
| Application verification | `done` | ``Features/Settings/TGSettingsViewController+PrivacyPages.m`` | Required/none state and `setApplicationVerificationToken`. |
| Login email | `done` | ``Core/Client/TGClient+Auth.m`` | `setLoginEmailAddress` and `checkLoginEmailAddressCode`. |
| Accounts switcher | `done` | ``Features/Settings/TGAccountsViewController.m`` | Switch Account pushes the list: avatar (the file stays in that slot's TDLib directory), name, phone, Premium star, the last unread total each account reported, the active one ticked; a tap switches, a swipe offers Log Out, Add Account while under the limit. Log Out on an account that is not running switches to it and sends `logOut` once it is ready; after any sign-out the slot leaves the list and the next account becomes active instead of the login screen. Inactive accounts show their last known count: only the active slot runs TDLib. Tests: `TGClientAccountSlotsTests`. The list checked on the iPod touch 4 with one account; switching and Log Out not run on a device. |
| Account slots | `done` | ``Core/Client/TGClient+Accounts.m`` | Three accounts, four once any of them has Premium (official maximumNumberOfAccounts / maximumPremiumNumberOfAccounts); each slot has its own TDLib directory. Premium is read from getMe into the slot list. Test: `TGClientAccountSlotsTests.testSlotLimit_FourWithPremium`. |
| Add Account | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | `Add Account` creates a slot and switches to it; a slot that never signed in opens login, in the dev build too. |
| Switch account | `done` | ``Core/Client/TGClient+Accounts.m`` | `switchToAccountSlot:` restarts the client on that slot's database. Uploads in flight are left to TDLib, not failed; send states are reset; "Request aborted" from the closing client raises no alert. |
| Notifications for inactive accounts | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | The sheet says so explicitly; only the active slot runs TDLib. |
| Log out | `done` | ``src/Features/Settings/Pages/TGSettingsPagesCore.m`` | Confirmation, then `logOut`. |
| Delete account | `done` | ``Features/Settings/TGSettingsViewController+Actions.m`` | Delete Account row with reason and password. |
| Current session | `done` | ``Features/Settings/TGSessionsViewController.m`` | Row detail: device model and platform, TDLib's location (the IP only when it has none), then online for this device or the last-active date for the others, on two lines (`TGMetricSessionRow`). Checked on the iPod touch 4. Test: `TGAccountPrivacyRowsTests.testSessions_DetailAndTtlUseTheirOfficialShape`. |
| Other sessions | `done` | ``Features/Settings/TGSessionsViewController.m`` | Current and other sessions, terminate one or all. |
| Unconfirmed session | `done` | ``Features/Settings/TGSessionsViewController.m`` | Offers Confirm beside Sign Out and sends `confirmSession`. |
| Inactive session timeout | `done` | ``Features/Settings/TGSessionsViewController.m`` | 1 week to 1 year through `setInactiveSessionTtl`. |
| Connected websites | `done` | ``Features/Settings/TGWebsitesViewController.m`` | Per-site sign-out and sign out all. |
| Proxy at sign-in | `done` | ``Features/Settings/TGSettingsViewController+NetworkPages.m`` | Proxy can be added and enabled; TDLib uses it for auth too. |

## Bots, Stars & Payments

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| Bot reply keyboard | `done` | ``Features/Chat/Composer/TGChatViewController+Bots.m`` | Keyboard rows/one-time/placeholder are drawn and send text. |
| Bot inline buttons | `done` | ``Features/Chat/Composer/TGChatViewController+Bots.m`` | Web App keys open the Mini App screen; Buy goes to the Stars checkout, a game button asks for the game's page (callbackQueryPayloadGame), a password button asks for the 2-Step Verification password and sends callbackQueryPayloadDataWithPassword. |
| Inline bot mode (`@bot query`) | `done` | ``Features/Chat/Composer/TGChatViewController+Bots.m`` | Debounced `@bot query` queries inline results via `getInlineQueryResults`, presents floating strip and sends via `sendInlineQueryResult`. |
| Bot Web Apps | `done` | ``src/Features/BotsPayments/TGWebAppLauncher.m``, ``src/UI/Controllers/TGWebAppViewController.m`` | Mini Apps open on their own screen (`TGWebAppViewController`) and route through `TGWebTLSProtocol` (OpenSSL 1.1.1w TLS 1.2/1.3 + Mozilla CA bundle) on iOS 6-8, system TLS on iOS 9+. Verified on iPod touch 4 (iOS 6.1.6): `webappcontent.telegram.org/demo` loaded with HTTP 200, TTFB 156-691 ms, JS bridge + Main/Secondary buttons active. |
| In-app web browser | `done` | ``src/UI/Controllers/TGBrowserViewController.m``, ``src/Core/Network/TGWebTLSProtocol.m``, ``src/Core/Network/TGWebTLSClient.m``, ``src/Core/Network/TGHTTPParser.c``, ``src/Core/Network/TGWebCompatCSS.c``, ``src/Core/Network/TGWebCompatJS.c`` | Scoped `NSURLProtocol` over OpenSSL 1.1.1w (TLS 1.2-1.3, SNI, `X509_VERIFY_PARAM_set1_host`, bundled Mozilla CAs via `scripts/update_cacert.sh`), HTTP/1.1 keep-alive pool, chunked/Content-Length, gzip/deflate, redirects (max 10), `NSHTTPCookieStorage`, `HTTPBodyStream` POST, cancellation. Includes a pure-C CSS/HTML/JS compatibility layer (`TGWebCompat`: unwraps `@layer`, resolves `var(--x, fallback)`, rewrites `clamp()`/`inset:`/modern `rgb()`, adds `-webkit-` flexbox/transform prefixes + grid fallback, injects ES5 polyfills for `Promise`/`fetch`/`URLSearchParams`/`IntersectionObserver`/`ResizeObserver` into `<head>`, strips SRI `integrity=`, and downlevels `const`/`let`, template literals, arrow functions, numeric separators and trailing commas). Enabled on iOS 6-8 by default; optional on iOS 9-12 via Settings > Data and Storage > Web Browser ("Modern JS & CSS"). Screen has Close, title/host, progress bar, vector `TGIcons` Back/Forward/Reload/Share/Open in Safari toolbar, More menu (Reload, Share, Copy Link, Open in Safari, font size), optional bottom Browser tab with address/search bar, Clear Cookies, and respects TDLib `getLinkWebBrowserType`. Missing: Bookmarks and Reading List. Verified on iPod touch 4 (iOS 6.1.6): `letsencrypt.org` (200, TTFB 691 ms, 65.6 MB RAM), `telegram.org` (200, TTFB 161-476 ms, 46 ms keep-alive reuse, 55.5-73.0 MB RAM), `www.wikipedia.org` (200, TTFB 601 ms, 78.7 MB RAM), and `webappcontent.telegram.org/demo` (200, TTFB 156 ms, themed blue buttons via resolved CSS variables); `arm64` IPA builds cleanly (iPhone 5s not connected on USB during run). |
| Bot info card | `done` | ``src/Features/Profile/Core/TGProfileLogic.m`` | See Profiles; commands are only in the chat. |
| Bot commands and menu button | `dev-only` | ``Features/Dev/TGDevBotConsoleViewController.m`` | `getCommands` / `setCommands` / `getMenuButton` are console rows, not a bot settings screen. |
| Owned bots | `done` | ``Features/Profile/TGProfileViewController+Actions.m`` | A bot profile's Bot Settings opens `TGDevBotConsoleViewController`; name, description, photo and similar bots are rows. |
| Guest bots | `done` | ``Core/Model/TGMessageFlatten.m``, ``Features/Chat/Rendering/TGMessageRowLayout.m`` | `guest_bot_caller_id` is parsed into `guestBotCallerId`, rendered on the sender line (`Guest Bot`) and in Message Info. |
| Bot verification | `dev-only` | ``Features/Dev/TGDevBotConsoleViewController.m`` | Debug "Verify A User Or Chat" row only. |
| Invoices | `done` | ``Core/Model/TGMessageContentCommerce.m``, ``Features/BotsPayments/TGStarsCheckout.m`` | Stars invoices pay in-app through `TGStarsCheckout`; card/external web invoices are intentionally blocked on iOS 6 with a prompt to pay on the primary device. |
| Paid media | `done` | ``Features/BotsPayments/TGStarsCheckout.m`` | Tapping the veil asks getPaymentForm, then official's "Confirm Your Purchase" ("Do you want to unlock 2 photos in X for N Stars?", Confirm and Pay) and sendPaymentForm; too few Stars shows "N Stars Needed" with Get Stars to the Stars page. A card (non-Stars) invoice is refused with a sentence: its provider form needs TLS iOS 6-8 lacks. Host-tested; not paid on a device. |
| Paid messages | `done` | ``Features/Chat/Composer/TGChatViewController+Input.m`` | Composer placeholder shows the Star price beforehand via `messagingStateForUser:` / `TGPaidMessagePlaceholder`; refused sends also offer Pay for N Message and resend with Stars. |
| Premium state | `done` | ``Features/Settings/TGPremiumViewController.m`` | Reads `getPremiumState` and `getPremiumFeatures` and renders the full Premium screen with plans and features. |
| Gift catalogue | `dev-only` | ``Core/Client/Audit/TGClient+Gifts.m`` | `getAvailableGifts` is a read-only console row. |
| Gift notes and signatures | `done` | ``Core/Model/TGMessageContentCommerce.m`, `Core/Model/TGGiftFlatten.m`` | The gift card and received gifts read the note from `text`. |
| Giveaways | `done` | ``Features/Chat/Core/TGChatViewData.m``, ``Core/Stores/TGStarsStore+Gifts.m`` | Cards and winner lists draw; tapping an ongoing eligible giveaway offers Join Channel (`joinChat:`), and `launchPrepaidGiveaway` is wired in `TGStarsStore`. |
| Affiliate programs | `done` | ``Features/BotsPayments/TGAffiliateProgramsViewController.m`` | See Groups & Forums: Affiliate program row. |
| Revenue statistics | `dev-only` | ``src/Features/Settings/Pages/TGSettingsPagesPayments.m`` | Read-only rows in the `TG_DEV` Stars console. |
| Saved orders and payment data | `n/a` | ``Core/Client/TGClient+Payments.m`` | Card checkout is intentionally disabled on iOS 6 for security; `getSavedOrderInfo` / `deleteSavedOrderInfo` remain available for cleanup. |
| Bank card lookup | `done` | ``Features/Chat/Core/TGChatViewTaps.m`` | A card number in a message opens a sheet titled with the bank (`getBankCardInfo`) that copies it; a TON address is copied at once. |
| Suggested-post price | `dev-only` | ``Core/Client/TGClient+Payments.m`` | `addOffer` is in the payment dev page. |
| Order validation | `dev-only` | ``Core/Client/TGClient+Payments.m`` | `validateOrderInfo` is a sequence of debug alerts. |
| Pay an invoice | `done` | ``Features/BotsPayments/TGStarsCheckout.m`` | Stars invoices pay in-app via `getPaymentForm` / `sendPaymentForm`; card/external providers are intentionally refused on iOS 6 for security. |
| Paid reactions | `done` | ``Core/Stores/TGStarsStore+Stars.m``, ``Features/Chat/Actions/TGChatActionsHoldMenu.m`` | Channel post menu offers Star Reaction (1/10/50/100 ★) via `addPendingPaidMessageReaction` + `commitPendingPaidMessageReactions`. |
| Stars balance | `done` | `—` | Settings row with the balance; `TGStarsViewController` lists transactions. |
| Star subscriptions | `done` | ``Features/BotsPayments/TGStarsGiftsViewController.m`` | `getStarSubscriptions` lists them; `editStarSubscription` cancels or renews, `reuseStarSubscription` rejoins. |
| Premium purchase | `done` | ``Features/Settings/TGPremiumViewController.m`` | Selecting a plan warns that payments are not supported on this device and offers opening `@PremiumBot` with the plan `startParameter` so checkout can be completed on the primary device. |
| Send a gift | `done` | ``Core/Stores/TGStarsStore+Gifts.m``, ``Features/Profile/TGProfileViewController+Actions.m`` | Profile More > Send a Gift lists `getAvailableGifts`, prompts for an optional note, and sends via `sendGift`. |
| Gift collections | `done` | ``src/Features/Profile/Core/TGProfileGiftCollections.m`` | The strip under Gifts; the owner creates, renames, reorders, shares and deletes collections and adds or removes gifts. |
| Gift auctions and resale | `done` | ``Core/Stores/TGStarsStore+Gifts.m``, ``Features/BotsPayments/TGGiftViewController.m``, ``Features/BotsPayments/TGStarsGiftsViewController.m`` | In-app Stars-only auction bidding (`placeGiftAuctionBid` / `increaseGiftAuctionBid`), buying resold gifts for Stars (`sendResoldGift`), and listing/unlisting owned collectibles (`setGiftResalePrice`). |
| Boosts | `done` | `—` | See Groups & Forums: Boosts. |
| TON wallet | `n/a` | `—` | Intentionally excluded: crypto wallet/signing is unsafe on iOS 6. |
| Passport | `n/a` | `—` | Intentionally excluded: identity document vault is unsafe on iOS 6. |
| StoreKit purchases | `n/a` | `—` | Intentionally excluded: no App Store bundle ID / StoreKit on iOS 6. |
| Refund a Star payment | `done` | ``Core/Stores/TGStarsStore+Stars.m``, ``Features/BotsPayments/TGStarsViewController.m`` | `refundStarPaymentForUser:chargeId:completion:` calls `refundStarPayment`; tapping a refundable transaction in `TGStarsViewController` offers Refund with confirmation. |
| Gift privacy | `done` | ``Features/Settings/TGPrivacyRuleViewController.m`` | Gifts privacy (`AutosaveGifts`) includes Show Gift Button and 5 Accepted Gift Types switches wired to `setGiftSettings`. |


| Spam unmark (`markChatAsNotSpam`, `updateChatIsMarkedAsSpam`) | `done` | ``Core/Stores/TGChatListStore.m``, ``Features/ChatList/TGChatListViewController+Actions.m`` | `updateChatIsMarkedAsSpam` updates chat `markedAsSpam`; chat long-press menu offers Not Spam calling `markChatAsNotSpam`. |
| Channel Newsfeed (`getNewsfeed`, `readNewsfeed`, `getRecommendedNewsfeed`, `searchRecommendedNewsfeed`, `getNewsfeedInterestCategories`, `setNewsfeedInterestCategories`, `setNewsfeedMessageInterest`, `sendNewsfeedEvent`, `getNewsfeedSponsoredMessages`, `viewNewsfeedSponsoredMessage`, `clickNewsfeedSponsoredMessage`, `reportNewsfeedSponsoredMessage`, `toggleChatIsHiddenFromChatLists`, `updateNewsfeedReadPosition`) | `done` | ``Core/Stores/TGChatListStore+Newsfeed.m``, ``Core/Model/TGNewsfeed.m``, ``Features/ChatList/TGNewsfeedViewController.m`` | Added and For You, search, a post's menu with Hide from Chat Lists. The tab, and Channels Feed and Hide from Chat Lists in a channel's menu, follow `is_newsfeed_available`, `need_premium_for_newsfeed` and `is_premium` as official does (`TGNewsfeedIsOffered`): a free account does not see them while News needs Premium. A channel hidden from the lists (`supergroup.is_hidden_from_chat_lists`) has Added to News for its bottom button, with Add to Chats (the channel comes back muted, as in official) and Remove from News (leaves it); once the account has no News the button is Join Channel, and joining brings it back. A refused request shows official's "Couldn't load posts" with Retry. For You reads `newsfeedRecommendations.items`; until 28 December 2026 it looked for `messages` and stayed empty. |
| News Settings (`updateNewsfeedSettings`, `setNewsfeedSources`, `setNewsfeedRecommendedTabSelected`, `setNewsfeedExpandedView`, `setRecommendedNewsfeedTranslationSettings`, `translateNewsfeedMessages`, `getNewsfeedHiddenChats`, `setNewsfeedChatIsHidden`) | `done` | ``Core/Stores/TGChatListStore+Newsfeed.m``, ``Core/Model/TGNewsfeed.m``, ``Features/ChatList/TGNewsfeedSettingsViewController.m`` | The More menu of News: Compact or Expanded posts, and the page with interests, what Added reads (folders with channels, archived channels), the translation of For You and the hidden channels. "Less Like This" offers to hide the whole channel. The server answers the free bench account only with refusals (iPod touch 4, 28 December 2026); the filled pages were checked there with posts of a public channel put in their place. |
| Communities administration & requests (`getCommunityAdministrators`, `getCommunityBannedMembers`, `setCommunityMemberAdministratorRights`, `toggleCommunityMemberIsBanned`, `getCommunityMemberChats`, `getSuitableCommunityChats`, `getCommunityAddChatRequests`, `processCommunityAddChatRequest`, `processCommunityAddChatRequests`, `setCommunityNotificationSettings`, `toggleCommunityAreChatsCollapsed`) | `done` | ``Core/Stores/TGGroupStore+Community.m``, ``Features/Groups/TGCommunityViewController.m`` | Manage section in `TGCommunityViewController` wires admins, banned members, add-chat requests, suitable chats, member chats, collapse chats, and notification settings. |
| Gift, Star & Boost management (27 actions + `gift.is_new` badge) | `done` | ``Core/Stores/TGStarsStore+GiftActions.m``, ``Features/BotsPayments/TGStarsGiftsViewController.m`` | `toggleGiftIsSaved`, `setPinnedGifts`, `toggleChatGiftNotifications`, `setUpgradedGiftColors`, `sellGift`, `deleteGift`, `upgradeGift`, `buyGiftUpgrade`, `craftGift`, `transferGift`, `dropGiftOriginalDetails`, `sendGiftPurchaseOffer`, `processGiftPurchaseOffer`, `getGiftMintingUrl`, `mintGift`, `getUpgradedGiftDepositInfo`, `displayUpgradedGift`, `reorderGiftCollectionGifts`, `getGiftOnChainListingTransaction`, `getGiftOnChainDelistingTransaction`, `editUserStarSubscription`, `getUserChatBoosts`, `removePendingPaidMessageReactions`, `setPaidMessageReactionType`, `getBusinessAccountStarAmount`, `transferBusinessAccountStars`, `setBusinessAccountGiftSettings`; `gift.is_new` draws `[NEW]` badge. |
| Chat text composition update (`updateChatTextCompositionParameters`) | `done` | ``Core/Client/TGUpdateHandlers+Chats.m``, ``Core/Client/Chats/TGClient+ChatFolders.mm`` | Stores per-chat `text_composition_parameters` on chat record and notifies open profiles. |
| `updateSimBindingState` | `missing` | ``Core/Support/TGUpdateType.h`` | Accounts Telegram asks to bind to a SIM card. With `is_restricted` TDLib holds most requests until the SIM is verified on the primary device; the app lets the update through and has no page that says so. |

## Uncalled TDLib 1.8.73 Methods & Dropped Updates

Audit against TDLib `1.8.73` (`61f2c63ee`) via `scripts/tdlib_coverage.sh`: **1147** `td_api` functions (**1029** called / 90%, **118** uncalled) and **207** updates (**162** acted on / 78%, **45** dropped, **0** wanted dropped). Every uncalled function is listed below and enforced by `scripts/lint_tdstatus.sh`.

| Feature | State | Component / Source | Notes |
|---|---|---|---|
| `cleanFileName` | `missing` | `td_api.tl` | Removes potentially dangerous characters from the name of a file. Returns an empty string on failure. Can be called synchronously |
| `editStoryMusic` | `missing` | `td_api.tl` | Changes the music attached to a story. Can be called only if story.can_be_edited == true and the story isn't being edited now. The official iOS client has no place that sets it; the viewer shows and saves the track |
| `getCallPacketRecoveryModel` | `missing` | `td_api.tl` | Returns a model for recovery of lost packets in calls |
| `getChatFolderDefaultIconName` | `missing` | `td_api.tl` | Returns the default icon name for a folder. Can be called synchronously |
| `getFileExtension` | `missing` | `td_api.tl` | Returns the extension of a file, guessed by its MIME type. Returns an empty string on failure. Can be called synchronously |
| `getFileMimeType` | `missing` | `td_api.tl` | Returns the MIME type of a file, guessed by its extension. Returns an empty string on failure. Can be called synchronously |
| `getForumTopicPopularIcons` | `missing` | `td_api.tl` | Returns the list of custom emoji that are most often used as icons of recent topics in a forum supergroup chat. The official iOS client does not ask for it |
| `getSpeechRecognitionLanguages` | `missing` | `td_api.tl` | Returns the 1-3 most probable languages of speech in voice notes |
| `getSpeechRecognitionModels` | `missing` | `td_api.tl` | Returns the newest models for on-device speech recognition supported by the given version of the speech recognition library, including models for speech language and voice activity detection. |
| `getTextEmojiRanges` | `missing` | `td_api.tl` | Returns positions of all emoji found in the text in order of their appearance. Can be called synchronously |
| `parseTextEntities` | `missing` | `td_api.tl` | Parses Bold, Italic, Underline, Strikethrough, Spoiler, CustomEmoji, BlockQuote, ExpandableBlockQuote, Code, Pre, PreCode, TextUrl, MentionName, and DateTime entities from a marked-up text. |
| `recognizeSpeechInFile` | `missing` | `td_api.tl` | Recognizes speech in an audio file and returns the recognized text; for Telegram Premium users only, unless a speech recognition trial is available; must not be used in secret chats. |
| `searchQuote` | `missing` | `td_api.tl` | Searches for a given quote in a text. |
| `clickChatSponsoredMessage` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user opened the sponsored chat via the button, the name, the chat photo, a mention in the sponsored message text, or the media in the sponsored message |
| `clickNewsfeedSponsoredMessage` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user opened the sponsored chat from a sponsored message in the newsfeed via the button, the name, the chat photo, |
| `clickVideoMessageAdvertisement` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user clicked a video message advertisement |
| `getChatSponsoredMessages` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Returns sponsored messages to be shown in a chat; for channel chats and chats with bots only |
| `getNewsfeedSponsoredMessages` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Returns sponsored messages to be shown in the newsfeed. If all received sponsored messages were shown, then the method must be called again to receive more |
| `getSearchSponsoredChats` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Returns sponsored chats to be shown in the search results |
| `getStarAdAccountUrl` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Returns a URL for a Telegram Ad platform account that can be used to set up advertisements for the chat paid in the owned Telegram Stars |
| `getVideoMessageAdvertisements` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Returns advertisements to be shown while a video from a message is watched. Available only if messageProperties.can_get_video_advertisements |
| `openSponsoredChat` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user opened a sponsored chat |
| `reportChatSponsoredMessage` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Reports a sponsored message to Telegram moderators |
| `reportNewsfeedSponsoredMessage` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Reports a sponsored message from the newsfeed to Telegram moderators |
| `reportSponsoredChat` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Reports a sponsored chat to Telegram moderators |
| `reportVideoMessageAdvertisement` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Reports a video message advertisement to Telegram moderators |
| `toggleHasSponsoredMessagesEnabled` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Toggles whether the current user has sponsored messages enabled. The setting has no effect for users without Telegram Premium for whom sponsored messages are always enabled |
| `toggleSupergroupCanHaveSponsoredMessages` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Toggles whether sponsored messages are shown in the channel chat; requires owner privileges in the channel. |
| `reportSimBindingDiagnostics` | `n/a` | `td_api.tl` | For official mobile applications only. |
| `viewNewsfeedSponsoredMessage` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user viewed a sponsored message from the newsfeed |
| `viewSponsoredChat` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user fully viewed a sponsored chat |
| `viewVideoMessageAdvertisement` | `n/a` | `td_api.tl` | No Telegram ads in this app (owner, 18 December 2026). Informs TDLib that the user viewed a video message advertisement |
| `getLinkWebBrowserType` | `n/a` | `td_api.tl` | The browser is this device's setting (Web Browser), plus the account's exceptions; the account's own choice may be Safari on a newer phone. |
| `deleteBusinessStory` | `n/a` | `td_api.tl` | A bot's call through a business connection; the account deletes its own business stories with `deleteStory`. |
| `acceptGiftOnChainPurchaseOffer` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Accepts an on-chain gift purchase offer received by the current user; can be used only if getOption("can_use_ton_wallet"). |
| `answerTonConnectRequest` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Sends an answer for a request received through TON Connect |
| `answerWidgetQuery` | `n/a` | `td_api.tl` | Bot HTML widgets (not rendered on iOS 6–12). Sets the result of a widget query; for bots only |
| `assignStoreTransaction` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Informs the server about an in-store purchase. For official applications only |
| `canPurchaseFromStore` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Checks whether an in-store purchase is possible. Must be called before any in-store purchase. For official applications only |
| `cancelGiftOnChainPurchaseOffer` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Cancels an on-chain gift purchase offer sent by the current user; can be used only if getOption("can_use_ton_wallet"). |
| `checkAuthenticationPremiumPurchase` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Checks whether an in-store purchase of Telegram Premium is possible before authorization. |
| `checkWalletBotBalance` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns information about the balance of the current user in the bot https://t.me/walt; can be used only if getOption("can_use_ton_wallet") |
| `claimTonConnectRequest` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Claims a request received through TON Connect for processing on this device |
| `createInvoiceLink` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Creates a link for the given invoice; for bots only |
| `createOnRampPaymentSession` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Creates a session for an on-ramp payment |
| `createTonConnectSession` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Creates a TON Connect session; can be used only if getOption("can_use_ton_wallet") |
| `createUserTonWallet` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Creates a TON wallet for the specified regular user; can be used only if getOption("can_use_ton_wallet"). |
| `declineGiftOnChainPurchaseOffer` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Declines an on-chain gift purchase offer received by the current user. |
| `deletePassportElement` | `n/a` | `td_api.tl` | Passport identity documents. Deletes a Telegram Passport element |
| `deleteTonWallet` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Deletes the current TON wallet of the user and creates a new one; can be used only if getOption("can_use_ton_wallet") |
| `disableTonWalletBackup` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Disables backup of the TON wallet of the user. Works only if tonWalletState.is_backup_enabled is true |
| `disableTonWalletBackupWithProof` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Disables backup of the TON wallet of the user using proof of wallet ownership instead of the password. |
| `disconnectTonConnectSession` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Closes a TON Connect session |
| `editBotProfileWidgetChatData` | `n/a` | `td_api.tl` | Bot sessions, Web App host and passkeys. Edits data of the profile widget of the bot that is specific to a user; for bots only |
| `editBotProfileWidgetData` | `n/a` | `td_api.tl` | Bot sessions, Web App host and passkeys. Edits public data of the profile widget of the bot; for bots only |
| `editInlineMessageWidgetData` | `n/a` | `td_api.tl` | Bot HTML widgets (not rendered on iOS 6–12). Edits data of a widget in an inline message sent via the bot; for bots only |
| `editMessageWidgetData` | `n/a` | `td_api.tl` | Bot HTML widgets (not rendered on iOS 6–12). Edits data of a widget sent by the bot; for bots only |
| `editWidgetData` | `n/a` | `td_api.tl` | Bot HTML widgets (not rendered on iOS 6–12). Edits public data of a shared widget created by the bot; for bots only |
| `enableTonWalletBackup` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Enables backup of the TON wallet of the user. Works only if tonWalletState.can_enable_backup is true |
| `fixRecognizedRichMessageWithAi` | `n/a` | `td_api.tl` | AI text composition (not offered). Fixes a rich message with text received as a result of speech recognition using an AI model by correcting recognition errors and adding punctuation. |
| `fixRecognizedTextWithAi` | `n/a` | `td_api.tl` | AI text composition (not offered). Fixes text received as a result of speech recognition using an AI model by correcting recognition errors and adding punctuation; must not be used in secret chats. |
| `getAddressTonWallet` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns information about a TON wallet with the given address; can be used only if getOption("can_use_ton_wallet") |
| `getAllPassportElements` | `n/a` | `td_api.tl` | Passport identity documents. Returns all available Telegram Passport elements |
| `getBotProfileWidgetPublicData` | `n/a` | `td_api.tl` | Bot sessions, Web App host and passkeys. Returns the current public data of the profile widget of a bot. |
| `getBotProfileWidgetQueryAnswer` | `n/a` | `td_api.tl` | Bot sessions, Web App host and passkeys. Sends a profile widget query to a bot and returns an answer. |
| `getChatRevenueWithdrawalUrl` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a URL for chat revenue withdrawal; requires owner privileges in the channel chat or the bot. |
| `getGiftOnChainPurchaseTransaction` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Returns a transaction that must be sent from the TON wallet of the current user to buy an upgraded gift for which upgradedGift.uses_on_chain_resale is true; can be used only if getOption("can_use_ton_wallet"). |
| `getGramWithdrawalUrl` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a URL for TON Gram withdrawal from the current user's account. |
| `getOnRampPaymentAvailability` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the available on-ramp payment methods based on the current user location |
| `getOnRampPaymentLimits` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the limits for an on-ramp payment; only for providers that support limits retrieval |
| `getOnRampPaymentQuote` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a quote for an on-ramp payment; only for providers that support quote retrieval |
| `getOnRampProviderBaseCurrencies` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the list of fiat currencies supported by an on-ramp provider for the given cryptocurrency |
| `getOnRampProviders` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns available on-ramp providers |
| `getPassportAuthorizationForm` | `n/a` | `td_api.tl` | Passport identity documents. Returns a Telegram Passport authorization form for sharing data with a service |
| `getPassportAuthorizationFormAvailableElements` | `n/a` | `td_api.tl` | Passport identity documents. Returns already available Telegram Passport elements suitable for completing a Telegram Passport authorization form. |
| `getPassportElement` | `n/a` | `td_api.tl` | Passport identity documents. Returns one of the available Telegram Passport elements |
| `getPremiumGiftPaymentOptions` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Returns available options for gifting Telegram Premium to a user |
| `getPremiumGiveawayPaymentOptions` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Returns available options for creating a Telegram Premium giveaway or manual distribution of Telegram Premium among chat members |
| `getStarGiftPaymentOptions` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Returns available options for Telegram Stars gifting |
| `getStarGiveawayPaymentOptions` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Returns available options for Telegram Star giveaway creation |
| `getStarPaymentOptions` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Returns available options for Telegram Stars purchase |
| `getStarWithdrawalUrl` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a URL for Telegram Star withdrawal |
| `getTonCenterStreamingApiUrl` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a URL for the TON Center Streaming API |
| `getTonConnectDAppPendingRequests` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns pending requests with a dApp through TON Connect |
| `getTonConnectSessionNextEventId` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the next event identifier for the given TON Connect session |
| `getTonConnectSessionPendingRequests` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns pending requests in a TON Connect session |
| `getTonConnectSessions` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns active TON Connect sessions; can be used only if getOption("can_use_ton_wallet") |
| `getTonTransactions` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the list of TON Gram transactions of the current user |
| `getTonWalletCardBackgroundGiftCollectionNames` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns names of upgraded gift collections whose NFTs can be used as background_nft_address in setTonWalletCardStickers; can be used only if getOption("can_use_ton_wallet"). |
| `getTonWalletNfts` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns NFTs stored on the TON wallet of the user; can be used only if getOption("can_use_ton_wallet"). |
| `getTonWalletOwnershipProofChallenge` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a challenge that may be used to prove ownership of a TON wallet; can be used only if getOption("can_use_ton_wallet") |
| `getTonWalletSecretPhrase` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the secret phrase of the user's TON wallet. Works only if tonWalletState.can_export_phrase is true |
| `getTonWalletStakeTransaction` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a transaction for staking of TON Grams from the TON wallet of the current user; can be used only if getOption("can_use_ton_wallet_staking"). |
| `getTonWalletStakingInfo` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns information about staking of TON Grams from the TON wallet of the current user; can be used only if getOption("can_use_ton_wallet_staking"). |
| `getTonWalletTransaction` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a TON wallet transaction by its identifier |
| `getTonWalletTransactionByMsgHash` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a TON wallet transaction by its msg_hash; returns an error if the transaction isn't finalized yet |
| `getTonWalletTransactions` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns the list of TON wallet transactions of the current user; can be used only if getOption("can_use_ton_wallet") |
| `getTonWalletUnstakeTransaction` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns a transaction for withdrawal of staked TON Grams to the TON wallet of the current user; can be used only if getOption("can_use_ton_wallet_staking"). |
| `getUserTonWalletAddresses` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Returns TON wallet addresses of the specified users; can be used only if getOption("can_use_ton_wallet") |
| `getWidgetQueryAnswer` | `n/a` | `td_api.tl` | Bot HTML widgets (not rendered on iOS 6–12). Sends a widget query to a bot and returns an answer. |
| `giftPremiumWithStars` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Allows buying a Telegram Premium subscription for another user with payment in Telegram Stars; for bots only Only Bold, Italic, Underline, Strikethrough, Spoiler, CustomEmoji, and DateTime entities are allowed. |
| `loadTonWalletGaslessTransfersInfo` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Loads or reloads the current state of gasless transfers for the current user; can be used only if getOption("can_use_ton_wallet") |
| `loadTonWalletState` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Loads the state of the TON wallet of the current user; can be used only if getOption("can_use_ton_wallet") |
| `replaceTonWallet` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Replaces the current TON wallet with another existing v6r2 wallet or changes the private key of the current TON wallet; can be used only if getOption("can_use_ton_wallet"). |
| `sendGiftOnChainPurchaseOffer` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Sends an on-chain offer to purchase an upgraded gift for TON Grams; can be used only if getOption("can_use_ton_wallet") and getOption("can_send_on_chain_gift_purchase_offers"). |
| `sendPassportAuthorizationForm` | `n/a` | `td_api.tl` | Passport identity documents. Sends a Telegram Passport authorization form, effectively sharing data with the service. |
| `sendTonCenterApiRequest` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Sends a request to the TON Center API and returns its response in JSON format |
| `sendTonConnectSessionConnectResult` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Accepts or rejects a TON Connect session |
| `sendTonWalletTransaction` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Sends a transaction signed by the application from the TON wallet of the current user without adding a message about it to any chat; can be used only if getOption("can_use_ton_wallet"). |
| `sendTonWalletTransfer` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Sends TON Grams from the user's TON wallet; can be used only if getOption("can_use_ton_wallet") The minimum allowed transfer amount for a gasless transfer is getOption("ton_wallet_gasless_transfer_amount_min"). |
| `setAuthenticationPremiumPurchaseTransaction` | `n/a` | `td_api.tl` | StoreKit purchases and payment providers. Informs the server about an in-store purchase of Telegram Premium before authorization. |
| `setBotSettings` | `n/a` | `td_api.tl` | Bot sessions, Web App host and passkeys. Changes settings of a bot. Can be called only if userTypeBot.can_be_edited == true |
| `setChatTextCompositionParameters` | `n/a` | `td_api.tl` | AI text composition (not offered). Changes default parameters for text composition with AI in a chat; not supported in secret chats |
| `setPassportElement` | `n/a` | `td_api.tl` | Passport identity documents. Adds an element to the user's Telegram Passport. |
| `setPassportElementErrors` | `n/a` | `td_api.tl` | Passport identity documents. Informs the user that some of the elements in their Telegram Passport contain errors; for bots only. |
| `setTonConnectSessionWalletClientId` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Sets wallet_client_id for a pending TON Connect session. |
| `setTonWalletCardStickers` | `n/a` | `td_api.tl` | TON wallet, on-ramp and NFT withdrawal. Changes the list of stickers on the TON wallet card of the current user; can be used only if getOption("can_use_ton_wallet"). |
| `withdrawGrams` | `n/a` | `td_api.tl` | TON wallet / Grams withdrawal (no wallet backend). Withdraws all available TON Grams of the current user directly to the TON wallet of the current user, which is created automatically if the user has no wallet yet. |

## Unified UI (bar buttons, modals, menus)

Screens in `src/Features` ask `src/UI` for a bar button by role (`TGBarItem`) and open things through `TGPresent`; the action → presentation table is in `docs/DESIGN_SPEC.md`. Counts are `scripts/ui_ownership.txt`, presents in all files and controls in queue files.

| Step | presents | controls (queue) |
|---|---|---|
| Start, fbb5a97e | 143 | 68 |
| Bar buttons, batch 1: 27 places in 22 files (Cancel, Done, Edit, Close, Add, named actions) | 116 | 68 |
| Bar buttons, batch 2: 16 edits in 12 files (chat list Edit/Done and edit bar, profile Edit, selection, Instant View ⋯ and share, albums, login Next, two spinners) | 97 | 66 |
| System pickers: share sheets (4) and photo pickers (12) through `TGPresent`, the library and share sheet in a popover on iPads before iOS 8 | 75 | 66 |
| Bar buttons, batch 3: 21 edits in 15 files (picker toolbars, attach sheet, login Cancel, compose, media search, dev screens) | 46 | 66 |
| Approved list: Done bold after Edit (Usernames, Backgrounds, group names); New Contact Cancel / Done; Close on the left of read-only modals (file info, QR, a screen opened from a group without a stack); system + in Topics; magnifier in Text Styles; Instant View and album ⋯ open the drawn menu under the button | 46 | 66 |
| Modals: 13 hand-built navigation controllers through `TGPresent presentModal:` (forms get Cancel, read-only pages Close, story viewers and the player stay bare); custom-view bar items through `TGBarItem itemWithView:`; camera and dev flows through `presentFlow:` | 1 | 66 |
| Controls: text by role (`TGLabel`: title, header, caption, bar title…), buttons, reader and editor text views, the key catcher, switch, step slider, spinner and the two motion speeds in `TGControls`; bar and content segments in `TGSegmentedControl.h`; the story ring as `TGBarRoleAddStory`; a table's loading spinner in `TGTableViewController showLoading`. The queue in `scripts/ui_ownership.txt` is empty | 1 | 0 |
| Action menus on an object (long press on a chat, profile More, a member, a topic, a scheduled message, a task, an invite or folder link, a download, a proxy, a sound, a sticker, a held photo, …): 27 system action sheets became the drawn card under the row through `TGPresent showMenuTitles:` / `showMenu:atPoint:`; the row glyph comes from the first word (`TGMenuGlyphForTitle`) | 1 | 0 |
| Lists shown as a sheet (poll voters, message positions, public forwards, reactions, recent locations, Saved tags, invite links and their members, member search, join requests, community chats, a file's sticker sets, sent files, folder links): 17 sheets became a pushed list of rows through `TGPresent showList:` ("Name · detail" splits into a title and the row's detail on the right, `TGListEntries`) | 1 | 0 |
| The pencil opens New Message: New Group and New Channel above the contacts, as official's compose screen (was a three-item sheet). A menu card closes when its screen is pushed or popped (`TGNavController`) | 1 | 0 |
| Menus from a source (profile More, a chat row) follow official's context menu: the screen dims in four bands round the source, which stays lit as it is, and the card hangs under it. The selection panel wears the composer's gloss and top line. New Message's rows are accent action rows, no tiles | 1 | 0 |

Checked on the emulator through dev routes injected as `devwalk.txt` (the emulator has no shell): the chat list menu, profile More, New Message and New Group, selection bar, AI compose, forward picker, storage, terms, background editor, ephemeral, profile colours, text styles, passcode, update, a list screen and a menu card from `screen/demolist` and `screen/demomenu`. The batches keep the look: on the iPhone 4 / iOS 6.1.3 emulator, HEAD and the migrated build shot the chat list, its Edit mode and edit bar, Contacts, New Contact, Settings, Edit Profile, a chat and the attach sheet pixel for pixel the same (`scripts/shotdiff.py`). Not yet on a real device, iPad or iOS 7+. The one place left is the call screen, which keeps its design on purpose.

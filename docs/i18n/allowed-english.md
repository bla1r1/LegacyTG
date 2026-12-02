# Allowed English-Only Strings

UI strings that are intentionally kept in English (or mapped via `resources/strings/app-<lang>.plist`) because official Telegram iOS language packs have no matching key or the string is LegacyTG-specific.

## App & Device Tiers

| String | Reason |
|---|---|
| `LegacyTG` | Application name. |
| `This Device` | Hardware capability & tier inspection screen. |
| `Vintage` | LegacyTG device tier name. |
| `Legacy` | LegacyTG device tier name. |
| `Modern` | LegacyTG device tier name. |
| `Full` | LegacyTG device tier name. |
| `every device` | Capability detail; pack has Devices, not this phrase. |

## Contacts, Calls & QR

| String | Reason |
|---|---|
| `Contacts Access Denied` | AddressBook permission denied status label. |
| `Sync Contacts` | AddressBook import trigger row. |
| `Allow Telegram to access your contacts in iOS Settings.` | AddressBook permission prompt fallback. |
| `Hey, I'm using Telegram to chat. Join me! Download it here:` | Invite Friends share sheet text. |
| `Not on Telegram yet` | Live phone resolution status when `searchUserByPhoneNumber` returns no user. |
| `ACTIVE GROUP CALLS` | Calls tab section header for active group calls. |
| `Active` | Active group call status label. |
| `Light` | QR torch control; pack has light appearance, not torch toggle. |
| `Hand` | Group-call hand control; no pack key. |
| `Mark Myself Speaking` | Group-call control; no pack key. |
| `RTMP URL` | Live-stream setup; pack has Stream Key, not RTMP URL. |
| `Participant` | Singular sender fallback; pack has plural Participants. |

## Translation & Language Settings

| String | Reason |
|---|---|
| `TRANSLATE MESSAGES` | Section header in Language settings. |
| `Show Translate Button` | Toggle for message hold-menu Translate action. |
| `Translate Entire Chats` | Toggle for automatic chat translation. |
| `Do Not Translate` | Language exclusion list in Language settings. |
| `Show a Translate button when holding a message.` | Footer explaining the Translate button toggle. |

## Message Cards, Media & Misc

| String | Reason |
|---|---|
| `Topic` | Individual topic name; pack has New/Edit/Delete Topic, no bare noun. |
| `Read Receipts` | Pack has Read and Receipt separately, no combined setting. |
| `Streams and Data` | Pack has Data and Storage, not this section. |
| `Author` | Pack has Add author and Author Hidden, no plain row label. |
| `Volume` | Pack has sentences about volume, no control label. |
| `Web Login Token` | App-specific auth flow; no pack key. |
| `Business Connection` | Bot console term; no pack key. |
| `Local Note` | App-specific note; pack's Note means a musical tone. |
| `Owner After Leaving` | Group setting; no pack key. |
| `Sticker Outline` | Sticker-sheet tab; no pack key. |
| `No custom emoji packs` | Empty state; pack has Custom Emoji, not this sentence. |
| `Now Playing` | Media player label; no pack key. |
| `Live Story` | App-specific live stream; pack has Live Stream. |
| `Inactive Groups` | Privacy switch; no pack key. |
| `1 Star` | Gift card count; pack's Star is multi-line. |
| `Rich message` | AI compose label; no pack key. |
| `That message is gone` | Error text; no pack key. |
| `You will stop receiving messages from this %@.` | Needs chat name; no pack template. |
| `Paying with Stars is not available in this app yet.` | App-specific payment gate. |
| `Active For` | Story composer duration label; no pack key. |
| `Cancelled` | File-transfer state; pack's Cancel is an action, not a state. |
| `Chat -` | Placeholder prefix on user content, not a label. |
| `Community with %@ chats` | Runtime count line; mapped through `TGLocalizedFormat`. |
| `%@ created the channel "%@"` | Pack has only the group template; this branch is a channel. |
| `%@ changed the channel name to "%@"` | Pack has only the group template; this branch is a channel. |
| `%@ changed the channel photo` | Pack has only the group template; this branch is a channel. |
| `%@ removed the channel photo` | No pack template for removing a channel photo. |
| `%@ added %@` | Pack has add-member wording but no actor template with this shape. |
| `%@ upgraded the group to a supergroup` | Pack has Upgrade to Supergroup, not this actor sentence. |
| `%@ joined the group from a community` | No pack template for joining from a community. |
| `%@ created a topic` | Pack has New Topic, not this actor sentence. |
| `%@ renamed the topic to "%@"` | Pack has Edit Topic, not this actor sentence. |
| `%@ changed the topic icon` | Pack has Select Topic Icon, not this actor sentence. |
| `%@ edited the topic` | Pack has Edit Topic, not this actor sentence. |
| `%@ closed the topic` | Pack has Topic closed, not this actor sentence. |
| `%@ reopened the topic` | Pack has Reopen Topic, not this actor sentence. |

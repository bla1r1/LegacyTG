//
// TGProfileLogic.h - the profile's small decisions, out of UIKit so the host
// tests can check them.
//
// The card order, the t.me address and the Files/Music/Links filter are all
// data rules. A table view only draws the answer; keeping the rule here means
// a reload cannot quietly put a row back in the wrong place.
//
#import <Foundation/Foundation.h>

/// TDLib's invite link (or a public username) as the address the official
/// card prints: https://t.me/name. External URLs are returned unchanged.
FOUNDATION_EXPORT NSString *TGProfileShortLinkText(NSString *link);

/// A user's info card, in PeerInfoProfileItems order: phone, username,
/// birthday, about (or the scam/fake warning in its place), note, location,
/// then Add to Contacts and Block. Community and the personal channel are
/// separate sections, so they are not rows here.
///
/// Keys: phoneNumber, activeUsernames, username, isScam, isFake, birthday,
/// bio, note, businessLocation, isOwnProfile, isContact, isBot, blocked,
/// birthdayToday, hasMainWebApp, hasEncryptionKey, tonRevenue, starsRevenue,
/// botCanBeEdited, botEmojiStatusAccess, managerBotName, hoursTheirZone,
/// fromReaction, canDeleteReaction.
///
/// A row may name a "section" outside the card: calls, balance, permissions.
FOUNDATION_EXPORT NSArray *TGProfileUserInfoRows(NSDictionary *info);
/// A bot's "…" rows as official: Privacy Policy, then Settings and Help in
/// the order the bot lists those commands.
FOUNDATION_EXPORT NSArray *TGProfileBotMoreTitles(NSArray *commands, BOOL hasPrivacyUrl);

/// Whether a TGFullInfoChangedNotification is about this profile's peer. Another
/// channel's update must not re-read this one.
FOUNDATION_EXPORT BOOL TGProfileOwnsFullInfo(NSDictionary *info, int64_t chatId, int64_t userId);

/// A +888 number bought on Fragment: official labels it and never offers to
/// dial it.
FOUNDATION_EXPORT BOOL TGProfilePhoneIsAnonymous(NSString *phone);

/// CollectibleItemInfo.UsernameText: where and for how much a collectible
/// username was bought, from getCollectibleItemInfo as TGStarsStore gives it.
/// `amount` is in the currency's cents, `cryptocurrencyAmount` in nanotons.
/// "durov" from "@durov", "t.me/durov" or "https://t.me/durov".
FOUNDATION_EXPORT NSString *TGProfileBareUsername(NSString *value);
FOUNDATION_EXPORT NSString *TGProfileCollectibleUsernameText(NSString *username, NSDictionary *info);

/// The collectible a user or chat record wears as its emoji status, by the
/// name getUpgradedGift takes; nil for an ordinary status.
FOUNDATION_EXPORT NSString *TGProfileStatusGiftName(NSDictionary *record);

/// The Balance row's trailing text: TON and Stars on hand, each only when the
/// peer has ever earned it, so empty means no row. Takes the answers of
/// chatRevenueStatisticsForChat: and starRevenueStatisticsForOwner:.
FOUNDATION_EXPORT NSString *TGProfileBalanceText(NSDictionary *ton, NSDictionary *stars);

/// The business hours row (PeerInfoScreenBusinessHoursItem): "Open · 09:00 –
/// 18:00" or "Closed · Opens in 2 hours" from local_opening_hours (already in
/// the reader's zone), next_open_in and next_close_in, and the week under
/// "week" for the tap. `theirZone` reads opening_hours in the business's own
/// zone instead; "zoneTitle", the switch between the two, is there only when
/// they differ. Nil for a profile without hours.
FOUNDATION_EXPORT NSDictionary *TGBusinessHoursRow(NSDictionary *businessInfo, NSTimeInterval now,
		BOOL theirZone);

/// `text` cut so that it and "… more" satisfy `fits`; nil when the whole text
/// already does.
FOUNDATION_EXPORT NSString *TGProfileCollapsedText(NSString *text, NSString *more,
		BOOL (^fits)(NSString *candidate));

/// The prose rows that unfold on a tap: about, bio and note.
FOUNDATION_EXPORT BOOL TGProfileKindUnfolds(NSString *kind);

/// The grey explanations under a bot's rows.
FOUNDATION_EXPORT BOOL TGProfileKindIsFooter(NSString *kind);

/// The calls a profile opened from the Calls list starts with, one detail each.
FOUNDATION_EXPORT NSArray *TGProfileCallDetails(NSArray *calls);

/// Official lists up to 50 people under the card; more become the first tab.
FOUNDATION_EXPORT BOOL TGProfileMembersAreTab(NSInteger memberCount);

/// Add Member (when `add` is given) and a row per person; `open` gets the index.
FOUNDATION_EXPORT NSArray *TGProfileMemberRows(NSArray *members, void (^add)(void),
		void (^open)(NSNumber *index));

/// The info card for a group or channel: link, description, settings. The
/// community is its own section, and the linked chat belongs to the edit
/// screen; similar channels are a media pane. Neither is an info row.
///
/// Keys: inviteLink, username, activeUsernames, description, isScam, isFake,
/// balance, canManage, isChannel, canRestrict, administratorCount, memberCount,
/// requestCount. What a channel's administrator manages is the "management"
/// section.
FOUNDATION_EXPORT NSArray *TGProfileGroupInfoRows(NSDictionary *info);
/// Topic Info's card: the topic's link, as official's (t.me/group/123).
FOUNDATION_EXPORT NSArray *TGProfileTopicInfoRows(NSString *link);

/// No info row carries a leading glyph in the official card. Kept as a named
/// rule so a row kind cannot quietly grow one again.
FOUNDATION_EXPORT NSString *TGProfileRowGlyphName(NSString *kind);

/// The name under the profile picture. An account without a name falls back
/// to its phone number, as the official header does.
FOUNDATION_EXPORT NSString *TGProfileDisplayName(NSDictionary *user, NSString *phone);

/// Files, Music and Links are the panes whose bar button opens a search.
FOUNDATION_EXPORT BOOL TGProfileMediaKindSupportsSearch(NSString *kind);

/// Filters the rows a pane already holds. An empty query returns them all;
/// document names, audio titles/performers and link text match case-insensitively.
FOUNDATION_EXPORT NSArray *TGProfileMediaRowsMatchingQuery(NSArray *rows,
														   NSString *query,
														   NSString *kind);

/// One info card entry as the shared row that draws it. A labelled value is
/// the title over its detail; an unlabelled one is the title alone. The
/// account's own text is marked raw so the cell cannot translate a bio.
FOUNDATION_EXPORT NSDictionary *TGProfileInfoRowModel(NSDictionary *detail);

/// A member of the group as a TGPeerRow: the face, the name, the role badge,
/// the emoji status and the chevron. The caller passes the emoji status id
/// because the pure model cannot ask TGClient.
FOUNDATION_EXPORT NSDictionary *TGProfileMemberRowModel(NSDictionary *member,
														int64_t statusEmojiId);

/// The tab strip row for a media pane. The caller sets its tap and hold blocks
/// and, optionally, the offset the strip should keep.
FOUNDATION_EXPORT NSMutableDictionary *TGProfileMediaTabRowModel(NSArray *tabs,
		NSString *selectedKind);

/// Chunks a media list into grid rows of `columns` tiles. `tileForIndex` builds
/// one TGGridRow tile for the global item index; `tap` receives the global
/// index of the tile that was tapped.
FOUNDATION_EXPORT NSArray *TGProfileGridRowModels(NSArray *items,
		NSInteger columns,
		NSDictionary *(^tileForIndex)(NSInteger index),
		void (^tap)(NSInteger index));

/// The profile sections for a fixture. The screen and the host tests read the
/// same order: community, calls, personal channel, card, balance, permissions,
/// management, members, media.
///
/// Keys: details (info dictionaries), community (@{id, title, subtitle,
/// avatar}), personalChannel (@{chatId, title, subtitle, avatar}), members
/// (member dictionaries), isChannel, memberCount, mediaTabs
/// (@{title, kind}), mediaKind and mediaRows (already-built content rows).
/// Handler keys: community, channel, detail (NSString kind), member
/// (NSNumber index), addMember (no argument; absent, no Add Member row). Media rows carry their own taps.
FOUNDATION_EXPORT NSArray *TGProfileSectionsForFixture(NSDictionary *fixture);

/// The address a piece of text links to: a text link's own URL, or the first
/// URL typed in it, with http:// added when it has no scheme. Nil when none.
FOUNDATION_EXPORT NSURL *TGProfileFirstURL(NSString *text, NSArray *entities);

/// First and last name joined; either alone when the other is empty. No
/// username or phone fallback: the header shows those on their own rows.
FOUNDATION_EXPORT NSString *TGProfileUserName(NSDictionary *user);

/// The status line a user without presence has, in official's order
/// (PeerInfoData.swift): "support" for Telegram's support accounts, "N users"
/// for a bot with monthly users, else "bot"; empty for a deleted account. Nil
/// for everyone else, whose
/// line is their last seen.
FOUNDATION_EXPORT NSString *TGProfileFixedStatus(NSDictionary *user);

/// A per-mille commission as official writes it: 100 -> "10", 125 -> "12.5".
FOUNDATION_EXPORT NSString *TGProfilePermilleText(NSInteger permille);

/// Official AffiliateProgramSetupScreen's commission stops, in permille. A
/// running program can only raise it, so stops under `active` are left out.
FOUNDATION_EXPORT NSArray *TGAffiliateCommissionChoices(NSInteger active);
/// Its duration stops in months, 0 for Lifetime. A running program can only
/// lengthen: `active` 0 with `running` leaves Lifetime alone.
FOUNDATION_EXPORT NSArray *TGAffiliateDurationChoices(NSInteger active, BOOL running);
FOUNDATION_EXPORT NSString *TGAffiliateDurationText(NSInteger months);

/// The profile photos as TGMediaViewer items, so a tap opens the picture
/// full screen and a swipe goes through the rest: a photo message each, the
/// small file as its placeholder and the big one as what it opens.
/// Whether a chat id is a channel's or a supergroup's, not a basic group's.
FOUNDATION_EXPORT BOOL TGProfileIsSupergroup(int64_t chatId);

/// The tiles of a user's or bot's header, in the official order
/// (peerInfoHeaderButtons): "message" or, opened from the chat, "search";
/// "call", "video", "mute", "stop", "more". `flags` are BOOLs: inChat, isBot,
/// isSupport, isDeleted, canCall, canVideo, blocked.
FOUNDATION_EXPORT NSArray *TGProfileUserTiles(NSDictionary *flags);

/// What stands after the name (PeerInfoHeaderNode): "tag" is "Fake" or "Scam",
/// which take the place of "status" and "premium"; "verified" replaces the tag
/// and the star. `flags` are BOOLs: isFake, isScam, isVerified, isPremium,
/// hasStatus.
FOUNDATION_EXPORT NSDictionary *TGProfileNameMarks(NSDictionary *flags);

/// The tiles of a group's or channel's header, in the official order
/// (peerInfoHeaderButtons), at most five: "voice", "message", "mute",
/// "discuss", "search", "leave", "more". A fifth tile too many drops search
/// beside Discuss, then Leave, which More has as well. `flags` are BOOLs:
/// isChannel, isSupergroup, hasVideoChat, canStartVideoChat, hasDirect,
/// managesDirect, hasDiscussion, canSearch, isMember, canManage.
FOUNDATION_EXPORT NSArray *TGProfileChatTiles(NSDictionary *flags);

FOUNDATION_EXPORT NSArray *TGProfilePhotoViewerItems(NSArray *photos, int64_t userId, BOOL own);

/// m:ss for a track or voice note; nil for no length.
FOUNDATION_EXPORT NSString *TGProfileDurationText(NSNumber *seconds);

/// The strip under the Gifts tab: All Gifts, the collections, and Add Collection
/// (kind "add") for whoever may edit. A visitor does not see an empty one. Nil
/// when there would be nothing but All Gifts.
FOUNDATION_EXPORT NSArray *TGGiftCollectionTabs(NSArray *collections, BOOL canEdit);
FOUNDATION_EXPORT NSArray *TGStoryAlbumTabs(NSArray *albums);

/// A typed collection name: trimmed, at most `limit` characters, an emoji kept whole.
FOUNDATION_EXPORT NSString *TGGiftCollectionName(NSString *text, NSInteger limit);

/// The gifts that can still be added to a collection.
FOUNDATION_EXPORT NSArray *TGGiftsOutsideCollection(NSArray *gifts, NSInteger collectionId);

/// `array` after a table moved row `from` to `to`.
FOUNDATION_EXPORT NSArray *TGProfileArrayMoving(NSArray *array, NSInteger from, NSInteger to);

/// The line under an edit field ("bio" or "birthday") saying who sees it, with
/// official's "[Change >]()" link. An unknown rule is the plain hint or nothing.
FOUNDATION_EXPORT NSString *TGProfilePrivacyLine(NSString *field, NSString *rule);

/// The edit screen's Birthday field: "March 5" or "March 5, 1990", no age,
/// through the pack's month keys. Nil when no day is set.
FOUNDATION_EXPORT NSString *TGProfileBirthdayFieldText(NSInteger day, NSInteger month,
		NSInteger year);

/// A profile photo's date in the app's language (medium style), or the
/// "Profile Photos" title for a photo with no date.
FOUNDATION_EXPORT NSString *TGProfilePhotoDateText(double date, NSString *language);

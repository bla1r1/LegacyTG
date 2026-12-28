#import <UIKit/UIKit.h>
#import "TGChatListRowGeometry.h"
#import "TGGiftAuction.h"
#import "TGNewsfeed.h"
#import "TGLocalization.h"

NSDictionary *TGSuggestedAction(NSArray *suggestedRows, NSString *type) {
	for (NSDictionary *row in suggestedRows){
		NSDictionary *action = [row isKindOfClass:NSDictionary.class] ? row[@"action"] : nil;
		if ([action isKindOfClass:NSDictionary.class] && [action[@"@type"] isEqual:type])
			return action;
	}
	return nil;
}

static NSString *TGPlaceText(NSInteger place) {
	NSString *form = place == 1 ? @"%@st" : place == 2 ? @"%@nd" : place == 3 ? @"%@rd" : @"%@th";
	return TGLocalizedFormat(form, @(place));
}

/// The auctions this account bids in (official ChatListNoticeItem).
static NSDictionary *TGAuctionsNotice(NSArray *auctions) {
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	NSInteger outbid = 0;
	for (NSDictionary *auction in auctions)
		outbid += TGGiftAuctionBidState(auction, now) == TGGiftBidOutbid;
	NSInteger count = (NSInteger)auctions.count;
	NSString *title, *text;
	if (count == 1){
		NSDictionary *one = auctions[0];
		TGGiftBidState state = TGGiftAuctionBidState(one, now);
		title = state == TGGiftBidEarly ? TGLocalized(@"Upcoming Auction") : TGLocalized(@"Active Auction");
		text = state == TGGiftBidEarly ? TGLocalized(@"You've placed an early bid.")
				: state == TGGiftBidOutbid ? TGLocalized(@"You've been outbid.")
				: TGLocalizedFormat(@"You're winning (%@ place).", TGPlaceText(TGGiftAuctionPlace(one[@"bids"],
						[one[@"bid"] longLongValue], [one[@"bidDate"] doubleValue], NULL)));
	} else {
		title = TGLocalizedPluralValue(@"Active Auction", @"%@ Active Auctions", [@(count) description], count);
		text = !outbid ? TGLocalized(@"You're winning all of them.")
				: outbid == count ? TGLocalized(@"You've been outbid in all of them.")
				: TGLocalizedPluralValue(@"You've been outbid in %@ of them.", @"You've been outbid in %@ of them.",
						[@(outbid) description], outbid);
	}
	return @{ @"kind" : @"auctions", @"closable" : @NO, @"auctions" : auctions, @"title" : title, @"text" : text };
}

NSDictionary *TGChatListNotice(NSArray *suggestedRows) {
	NSDictionary *password = TGSuggestedAction(suggestedRows, @"suggestedActionSetPassword");
	NSDictionary *premium = TGSuggestedAction(suggestedRows, @"suggestedActionExtendPremium");
	if (password)
		return @{ @"kind" : @"setupPassword", @"closable" : @NO, @"action" : password,
				  @"title" : TGLocalized(@"Protect Your Account"),
				  @"text" : TGLocalized(@"Set a password that will be required each time you log in with this phone number.") };
	for (NSDictionary *row in suggestedRows)
		if ([row[@"auctions"] count])
			return TGAuctionsNotice(row[@"auctions"]);
	for (NSDictionary *row in suggestedRows) {
		// The store adds the missing Stars once Telegram has counted them.
		NSInteger stars = [row[@"missingStars"] integerValue];
		if (stars <= 0)
			continue;
		NSString *name = row[@"subscription"];
		NSString *needed = TGLocalizedPluralValue(@"%@ Star needed", @"%@ Stars needed",
				[NSString stringWithFormat:@"%ld", (long)stars], stars);
		return @{ @"kind" : @"starsNeeded", @"closable" : @YES, @"action" : row[@"action"],
				  @"title" : [@"\u2B50\uFE0F " stringByAppendingString:name.length
						? TGLocalizedFormat(@"%1$@ for %2$@", needed, name)
						: TGLocalizedFormat(@"%@ for your subscriptions", needed)],
				  @"text" : name.length ? TGLocalized(@"Insufficient funds to cover your subscription.")
						: TGLocalized(@"Insufficient funds to cover your subscriptions.") };
	}
	if (premium){
		NSString *url = premium[@"manage_premium_subscription_url"];
		NSMutableDictionary *notice = [@{ @"kind" : @"premiumGrace", @"closable" : @YES, @"action" : premium,
				@"title" : TGLocalized(@"\u26A0\uFE0F Don't lose access to Telegram Premium!"),
				@"text" : TGLocalized(@"Your exclusive benefits are about to expire.") } mutableCopy];
		if ([url isKindOfClass:NSString.class] && url.length)
			notice[@"url"] = url;
		return notice;
	}
	NSDictionary *custom = TGSuggestedAction(suggestedRows, @"suggestedActionCustom");
	if ([custom[@"title"][@"text"] length])
		return @{ @"kind" : @"custom", @"closable" : @YES, @"action" : custom, @"title" : custom[@"title"][@"text"],
				  @"text" : custom[@"description"][@"text"] ?: @"", @"url" : custom[@"url"] ?: @"" };
	NSDictionary *birthday = TGSuggestedAction(suggestedRows, @"suggestedActionSetBirthdate");
	if (birthday)
		return @{ @"kind" : @"setupBirthday", @"closable" : @YES, @"action" : birthday,
				  @"title" : TGLocalized(@"Add your birthday! \U0001F382"),
				  @"text" : TGLocalized(@"Let your contacts know when you're celebrating.") };
	NSDictionary *photo = TGSuggestedAction(suggestedRows, @"suggestedActionSetProfilePhoto");
	if (photo)
		return @{ @"kind" : @"setupPhoto", @"closable" : @YES, @"action" : photo,
				  @"title" : TGLocalized(@"Add your photo! \U0001F4F8"),
				  @"text" : TGLocalized(@"Help your friends spot you easily.") };
	return nil;
}

NSString *TGChatListArchiveSubtitle(NSUInteger count) {
	return TGLocalizedPlural(@"%d chat", @"%d chats", (NSInteger)count);
}

/// Ten titles fill the row on a 6 Plus; the label truncates the rest.
static const NSUInteger kArchiveTextTitles = 10;

NSString *TGChatListArchiveText(NSArray *archivedChats) {
	NSMutableArray *titles = [NSMutableArray array];
	for (NSDictionary *chat in archivedChats){
		if (titles.count == kArchiveTextTitles)
			break;
		NSString *title = [chat isKindOfClass:NSDictionary.class] ? chat[@"title"] : nil;
		if ([title isKindOfClass:NSString.class] && title.length)
			[titles addObject:title];
	}
	if (!titles.count)
		return TGChatListArchiveSubtitle(archivedChats.count);
	return [titles componentsJoinedByString:@", "];
}

NSUInteger TGChatListArchiveUnread(NSArray *archivedChats) {
	NSUInteger unread = 0;
	for (NSDictionary *chat in archivedChats){
		if (![chat isKindOfClass:NSDictionary.class])
			continue;
		if ([chat[@"unread"] integerValue] > 0 || [chat[@"markedUnread"] boolValue])
			unread++;
	}
	return unread;
}

NSDictionary *TGChatListSavedChat(NSArray *chats, int64_t savedChatId) {
	if (!savedChatId)
		return nil;
	for (NSDictionary *chat in chats)
		if ([chat isKindOfClass:NSDictionary.class] &&
				[chat[@"id"] longLongValue] == savedChatId)
			return chat;
	return nil;
}

void TGChatListRowAccessories(CGFloat rightEdge,
                              CGFloat top,
                              BOOL hasBadge,
                              CGFloat badgeWidth,
                              CGFloat badgeHeight,
                              BOOL hasPin,
                              CGFloat pinSide,
                              CGFloat gap,
                              CGRect *badgeFrame,
                              CGRect *pinFrame,
                              CGFloat *previewRight) {
	CGFloat x = rightEdge;

	if (hasBadge){
		if (badgeFrame)
			*badgeFrame = CGRectMake(x - badgeWidth, top, badgeWidth, badgeHeight);
		x -= badgeWidth + gap;
	} else if (badgeFrame){
		*badgeFrame = CGRectZero;
	}

	if (hasPin){
		if (pinFrame)
			*pinFrame = CGRectMake(x - pinSide,
					top + (badgeHeight - pinSide) * 0.5f, pinSide, pinSide);
		x -= pinSide + gap;
	} else if (pinFrame){
		*pinFrame = CGRectZero;
	}

	if (previewRight)
		*previewRight = x;
}

NSRange TGAvatarWindow(NSInteger firstVisible, NSUInteger rows, NSUInteger total) {
	NSUInteger start = firstVisible > 1 ? (NSUInteger)(firstVisible - 1) : 0;
	if (start >= total)
		return NSMakeRange(total, 0);
	return NSMakeRange(start, MIN(rows, total - start));
}

BOOL TGChatListNeedsAvatarLoad(BOOL savedMessages, int64_t chatId, BOOL cached) {
	return !savedMessages && chatId != 0 && !cached;
}

NSInteger TGChatListActiveRow(int64_t activeId, int64_t savedId,
                              NSArray *headerRows, NSArray *chats) {
	if (activeId == 0)
		return NSNotFound;
	if (activeId == savedId) {
		NSUInteger idx = [headerRows indexOfObject:@"saved"];
		if (idx != NSNotFound)
			return (NSInteger)idx;
	}
	NSUInteger i = 0;
	for (NSDictionary *chat in chats) {
		if ([chat isKindOfClass:NSDictionary.class] && [chat[@"id"] longLongValue] == activeId)
			return (NSInteger)(headerRows.count + i);
		i++;
	}
	return NSNotFound;
}

CGFloat TGChatListParkOffset(CGFloat headerHeight, NSArray *headerRows,
                             CGFloat archiveRowHeight) {
	BOOL archiveFirst = [[headerRows firstObject] isEqual:@"archive"];
	return headerHeight + (archiveFirst ? archiveRowHeight : 0);
}

CGFloat TGChatListParkBottomInset(CGFloat contentHeight, CGFloat boundsHeight,
                                  CGFloat parkOffset) {
	if (parkOffset <= 0)
		return 0;
	return MAX(0, boundsHeight - (contentHeight - parkOffset));
}

/// Custom emoji ranges as the row reads them, { offset, length, customEmojiId }
/// or [offset, length, id], reduced to numbers so the list stays a plist.
NSArray *TGSnapshotCustomEmoji(id value) {
	if (![value isKindOfClass:NSArray.class])
		return nil;
	NSMutableArray *out = [NSMutableArray array];
	for (id item in value){
		NSNumber *offset = nil, *length = nil, *emojiId = nil;
		if ([item isKindOfClass:NSDictionary.class]){
			offset = item[@"offset"]; length = item[@"length"]; emojiId = item[@"customEmojiId"];
		} else if ([item isKindOfClass:NSArray.class] && [item count] >= 3){
			offset = item[0]; length = item[1]; emojiId = item[2];
		}
		if (![offset isKindOfClass:NSNumber.class] || ![length isKindOfClass:NSNumber.class])
			continue;
		if ([emojiId isKindOfClass:NSString.class])
			emojiId = @([(NSString *)emojiId longLongValue]);
		if (![emojiId isKindOfClass:NSNumber.class] || emojiId.longLongValue == 0)
			continue;
		[out addObject:@{@"offset" : offset, @"length" : length, @"customEmojiId" : emojiId}];
	}
	return out;
}

BOOL TGChatListSwipeGestureShouldBegin(CGPoint delta, CGPoint velocity) {
	if (delta.x == 0 && delta.y == 0) {
		if (fabs(velocity.x) <= fabs(velocity.y) || fabs(velocity.x) < 10.0f)
			return NO;
		return YES;
	}
	if (delta.x == 0 || fabs(delta.x) <= fabs(delta.y))
		return NO;
	return YES;
}

BOOL TGChatListIsTouchInsideActionButton(UIView *view, UIView *cellContentView) {
	if (!view)
		return NO;
	for (UIView *v = view; v != nil; v = v.superview) {
		if (cellContentView && v == cellContentView)
			return NO;
		if ([v isKindOfClass:NSClassFromString(@"UIButton")] || [v isKindOfClass:[UIButton class]])
			return YES;
	}
	return NO;
}

NSString *TGChatListSafeEmojiFallback(NSString *emoji) {
	if (!emoji.length) return @"";
	static NSDictionary *sMap = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		sMap = @{
			@"🥳" : @"🎉",
			@"🥺" : @"😊",
			@"🥑" : @"🍏",
			@"🦖" : @"🐊",
			@"🦕" : @"🐊",
			@"🥰" : @"😍",
			@"🤩" : @"😍",
			@"🤪" : @"😜",
			@"🤗" : @"😊",
			@"🤔" : @"💭",
			@"🤭" : @"🙈",
			@"🤫" : @"😶",
			@"🤤" : @"😋",
			@"🤢" : @"😷",
			@"🤮" : @"😷",
			@"🤧" : @"😷",
			@"🥵" : @"♨️",
			@"🥶" : @"❄️",
			@"🥴" : @"😵",
			@"🤯" : @"💥",
			@"🥱" : @"😪",
			@"🥲" : @"🙂",
			@"🥸" : @"👓",
			@"🤌" : @"👌",
			@"🤏" : @"👌",
			@"🤞" : @"✌️",
			@"🤟" : @"🤘",
			@"🤙" : @"📞",
			@"🤛" : @"👊",
			@"🤜" : @"👊",
			@"🧠" : @"💭",
			@"🫀" : @"❤️",
			@"🫁" : @"💨",
			@"🦾" : @"💪",
			@"🦿" : @"🦵",
			@"🦄" : @"🐴",
			@"🦇" : @"🐾",
			@"🦉" : @"🐦",
			@"🦅" : @"🐦",
			@"🦆" : @"🐦",
			@"🦢" : @"🐦",
			@"🦈" : @"🐟",
			@"🦑" : @"🐙",
			@"🦞" : @"🦀",
			@"🦐" : @"🍤",
			@"🦚" : @"🐦",
			@"🦜" : @"🐦",
			@"🦔" : @"🐾",
			@"🦘" : @"🐾",
			@"🦡" : @"🐾",
			@"🌮" : @"🥪",
			@"🌯" : @"🥪",
			@"🥙" : @"🥪",
			@"🥗" : @"🍲",
			@"🥘" : @"🍲",
			@"🥫" : @"🍲",
			@"🧇" : @"🥞",
			@"🥞" : @"🍰",
			@"🧈" : @"🧀",
			@"🧁" : @"🎂",
			@"🥧" : @"🍰"
		};
	});
	NSString *mapped = sMap[emoji];
	if (mapped)
		return mapped;
	return @"✨";
}

CGFloat TGFolderStripOffset(CGFloat previousOffset, CGFloat activeMinX,
		CGFloat activeMaxX, CGFloat stripWidth, CGFloat contentWidth) {
	CGFloat offset = previousOffset;
	if (activeMaxX > offset + stripWidth)
		offset = activeMaxX - stripWidth;
	if (activeMinX < offset)
		offset = activeMinX;
	CGFloat maxOffset = MAX(0, contentWidth - stripWidth);
	return MAX(0, MIN(offset, maxOffset));
}

NSInteger TGChatListArchiveStoryRing(NSArray *archivedChats) {
	NSInteger best = 0;
	for (NSDictionary *chat in archivedChats){
		if (![chat isKindOfClass:NSDictionary.class])
			continue;
		NSInteger ring = [chat[@"storyRing"] integerValue];
		if (ring > best)
			best = ring;
		if (best >= 2)
			return 2;
	}
	return best;
}

NSArray *TGChatListArchiveMoreMenuItems(BOOL hasUnread) {
	NSMutableArray *items = [NSMutableArray array];
	[items addObject:@{@"title" : @"Select Chats", @"icon" : @"select"}];
	if (hasUnread)
		[items addObject:@{@"title" : @"Mark All as Read", @"icon" : @"check"}];
	[items addObject:@{@"title" : @"Archive Settings", @"icon" : @"settings"}];
	return items;
}

BOOL TGStoryTileShowsRing(NSDictionary *ownStory) {
	if (![ownStory isKindOfClass:NSDictionary.class])
		return NO;
	id stories = ownStory[@"stories"];
	return [stories isKindOfClass:NSArray.class] && [(NSArray *)stories count] > 0;
}

NSArray *TGChatListHoldMenuItems(NSDictionary *chat, BOOL showsArchive,
		BOOL isContact, BOOL hasFolders, NSInteger currentFolderId,
		NSArray *pinnedIds) {
	if (![chat isKindOfClass:NSDictionary.class])
		return @[];
	BOOL pinned = [chat[@"isPinned"] boolValue];
	BOOL muted = [chat[@"isMuted"] boolValue];
	BOOL isGroup = [chat[@"isGroup"] boolValue];
	BOOL isSaved = [chat[@"isSaved"] boolValue];
	int64_t userId = [chat[@"userId"] longLongValue];
	BOOL unread = [chat[@"markedUnread"] boolValue] ||
			[chat[@"unread"] integerValue] > 0;

	// Official Telegram-iOS ChatContextMenus.swift order:
	// Add to Contacts -> Add/Remove Folder -> Mark as Read/Unread -> Pin/Unpin
	// -> Mute/Unmute (not on Saved Messages) -> Select -> Delete.
	NSMutableArray *items = [NSMutableArray array];
	if (!isGroup && !isSaved && userId > 0 && !isContact)
		[items addObject:@{@"title" : @"Add to Contacts", @"icon" : @"add", @"separatorAfter" : @YES}];

	if (currentFolderId != 0)
		[items addObject:@{@"title" : @"Remove from Folder", @"icon" : @"folder", @"separatorAfter" : @YES}];
	else if (hasFolders)
		[items addObject:@{@"title" : @"Add to Folder", @"icon" : @"folder", @"separatorAfter" : @YES}];

	[items addObject:@{@"title" : (unread ? @"Mark as Read" : @"Mark as Unread"),
			@"icon" : @"chats"}];

	[items addObject:@{@"title" : (pinned ? @"Unpin" : @"Pin"),
			@"icon" : (pinned ? @"unpin" : @"pin")}];

	NSUInteger at = pinnedIds ? [pinnedIds indexOfObject:chat[@"id"]] : NSNotFound;
	if (pinned && !showsArchive && at != NSNotFound){
		if (at > 0)
			[items addObject:@{@"title" : @"Move Up", @"icon" : @"chevronUp"}];
		if (at + 1 < pinnedIds.count)
			[items addObject:@{@"title" : @"Move Down", @"icon" : @"chevronDown"}];
	}

	if (!isSaved)
		[items addObject:@{@"title" : (muted ? @"Unmute" : @"Mute"),
				@"icon" : (muted ? @"unmute" : @"mute")}];

	[items addObject:@{@"title" : @"Select", @"icon" : @"select"}];
	[items addObject:@{@"title" : (isGroup ? @"Delete and Leave" : @"Delete Chat"),
			@"icon" : @"delete", @"destructive" : @YES, @"separatorBefore" : @YES}];

	// A channel hidden from the lists is left in News only, so without News
	// it would be lost.
	if ([chat[@"isChannel"] boolValue] && TGNewsfeedIsOffered()){
		[items addObject:@{@"title" : TGLocalized(@"Hide from Chat Lists"), @"action" : @"Hide from Chat Lists", @"icon" : @"archive"}];
		[items addObject:@{@"title" : TGLocalized(@"Channels Feed"), @"action" : @"Channels Feed", @"icon" : @"chats"}];
	}
	return items;
}

BOOL TGChatListShouldShowSpinner(NSString *connectionLine) {
	return [connectionLine isKindOfClass:NSString.class] && connectionLine.length > 0;
}

BOOL TGChatListHasEnabledProxy(NSArray *proxies) {
	if (![proxies isKindOfClass:NSArray.class])
		return NO;
	for (NSDictionary *p in proxies){
		if (![p isKindOfClass:NSDictionary.class])
			continue;
		if ([p[@"enabled"] boolValue] || [p[@"is_enabled"] boolValue])
			return YES;
	}
	return NO;
}

NSInteger TGChatListFolderUnreadCount(NSInteger folderId, NSArray *chats) {
	if (![chats isKindOfClass:NSArray.class])
		return 0;
	NSInteger count = 0;
	for (NSDictionary *chat in chats){
		if (![chat isKindOfClass:NSDictionary.class])
			continue;
		if ([chat[@"archiveOrder"] longLongValue] > 0)
			continue;
		BOOL unread = [chat[@"unread"] integerValue] > 0 ||
				[chat[@"markedUnread"] boolValue];
		if (!unread)
			continue;
		if (folderId == 0){
			count++;
		} else {
			NSArray *fids = chat[@"folderIds"];
			if ([fids isKindOfClass:NSArray.class] && [fids containsObject:@(folderId)])
				count++;
		}
	}
	return count;
}

NSString *TGChatListFolderPillTitle(NSString *title, NSInteger unreadCount) {
	NSString *base = title ?: @"";
	if (unreadCount <= 0)
		return base;
	NSString *badge = unreadCount > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)unreadCount];
	return [NSString stringWithFormat:@"%@ · %@", base, badge];
}

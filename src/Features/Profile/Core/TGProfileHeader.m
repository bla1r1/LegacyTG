#import "TGProfileViewControllerInternal.h"
#import "TGProfileLevelViewController.h"
#import "TGProfileStore.h"
#import "TGCapabilities.h"
#import "TGPeerStore.h"
#import "TGStyle.h"
#import "TGProfileHeaderView.h"
#import "TGProfileAudioViewController.h"
#import "TGProfileLogic.h"
#import "TGLocalization.h"

@implementation TGProfileViewController (TGProfileHeader)

/// The tiles under the name, in the official order, as data for the shared
/// header: a glyph, the official word and the routing key.
- (NSArray *)headerActions {
	if (self.isOwnProfile)
		return @[];
	NSMutableArray *tiles = [NSMutableArray array];
	if (self.userId){
		if (!self.onSearchTapped)
			[tiles addObject:@{@"glyph" : @"chat", @"title" : @"Message",
					@"key" : @"message"}];
		if ((self.canCall || self.hasPrivateCalls) && !self.isBot)
			[tiles addObject:@{@"glyph" : @"call", @"title" : @"call",
					@"key" : @"call"}];
		if (self.canCall && self.canVideoCall && !self.isBot &&
				[TGCapabilities canEncodeVideoCall])
			[tiles addObject:@{@"glyph" : @"video", @"title" : @"video",
					@"key" : @"video"}];
		if (self.isBot && !self.blocked)
			[tiles addObject:@{@"glyph" : @"close", @"title" : @"stop",
					@"key" : @"stop"}];
		[tiles addObject:@{@"glyph" : (self.muted ? @"unmute" : @"mute"),
				@"title" : (self.muted ? @"unmute" : @"mute"),
				@"key" : (self.muted ? @"unmute" : @"mute")}];
		if (self.onSearchTapped)
			[tiles addObject:@{@"glyph" : @"search", @"title" : @"search",
					@"key" : @"search"}];
		[tiles addObject:@{@"glyph" : @"more", @"title" : @"more",
				@"key" : @"more"}];
	} else if (self.isChannel){
		BOOL hasDM = (self.directMessagesChatId != 0) ||
				self.hasDirectMessages || self.canManageDirectMessages;
		if (hasDM)
			[tiles addObject:@{@"glyph" : @"chat", @"title" : @"Message",
					@"key" : @"message"}];
		[tiles addObject:@{@"glyph" : (self.muted ? @"unmute" : @"mute"),
				@"title" : (self.muted ? @"Unmute" : @"Mute"),
				@"key" : (self.muted ? @"unmute" : @"mute")}];
		[tiles addObject:@{@"glyph" : @"logout", @"title" : @"Leave",
				@"key" : @"leave"}];
		[tiles addObject:@{@"glyph" : @"more", @"title" : @"More",
				@"key" : @"more"}];
	} else {
		if (self.canInvite)
			[tiles addObject:@{@"glyph" : @"plus", @"title" : @"add",
					@"key" : @"add"}];
		[tiles addObject:@{@"glyph" : (self.muted ? @"unmute" : @"mute"),
				@"title" : (self.muted ? @"unmute" : @"mute"),
				@"key" : (self.muted ? @"unmute" : @"mute")}];
		if (self.onSearchTapped)
			[tiles addObject:@{@"glyph" : @"search", @"title" : @"search",
					@"key" : @"search"}];
		[tiles addObject:@{@"glyph" : @"more", @"title" : @"more",
				@"key" : @"more"}];
	}
	return tiles;
}

- (void)buildHeader {
	// My Profile has no title to start from: the account's own name is the
	// header, and a nameless account still shows its phone, never a dot.
	if (self.isOwnProfile && (!self.name.length ||
			[self.name isEqualToString:@"."])){
		self.name = TGProfileDisplayName([TGProfileStore shared].me, self.phoneNumber);
	}
	CGFloat width = self.view.bounds.size.width ?: TGMetricScreenWidth;
	NSArray *actions = [self headerActions];
	NSDictionary *music = nil;
	if (self.firstProfileAudio){
		NSString *title = self.firstProfileAudio[@"title"];
		NSString *performer = self.firstProfileAudio[@"performer"];
		music = @{
			TGProfileHeaderMusicTitle : title.length ? title
					: TGLocalized(@"Audio"),
			TGProfileHeaderMusicPerformer : performer.length ? performer
					: TGLocalized(@"Unknown artist"),
		};
	}
	NSMutableDictionary *model = [@{
		TGProfileHeaderName : self.name ?: @"",
		TGProfileHeaderInitials : [TGIcons initialsForTitle:self.name],
		TGProfileHeaderColourId : @(self.userId ?: self.chatId),
		TGProfileHeaderEmojiStatusId : @(self.emojiStatusId),
		TGProfileHeaderVerified : @(self.isVerified),
		TGProfileHeaderPremium : @(self.isPremium),
		TGProfileHeaderActions : actions,
	} mutableCopy];
	UIColor *coverColour = nil;
	if (self.profileAccentColorId >= 0)
		coverColour = [[TGProfileStore shared] accentColourForId:self.profileAccentColorId profile:YES];
	if (!coverColour && self.giftCoverColour)
		coverColour = self.giftCoverColour;
	if (coverColour)
		model[TGProfileHeaderCoverColour] = coverColour;
	if (self.giftCoverEdgeColour)
		model[TGProfileHeaderCoverEdgeColour] = self.giftCoverEdgeColour;
	if (self.giftCoverSymbolColour)
		model[TGProfileHeaderCoverSymbolColour] = self.giftCoverSymbolColour;
	if (self.emojiStatusImage)
		model[TGProfileHeaderEmojiStatusImage] = self.emojiStatusImage;
	if (self.profileBackgroundEmojiImage)
		model[TGProfileHeaderCoverEmoji] = self.profileBackgroundEmojiImage;
	if (self.gifts.count) {
		NSMutableArray *pinned = [NSMutableArray array];
		NSMutableArray *saved = [NSMutableArray array];
		for (NSDictionary *g in self.gifts) {
			if ([g[@"isPinned"] boolValue])
				[pinned addObject:g];
			else if ([g[@"isSaved"] boolValue])
				[saved addObject:g];
		}
		NSArray *source = pinned.count ? pinned : saved;
		NSMutableArray *giftImages = [NSMutableArray array];
		for (NSDictionary *g in source) {
			if (giftImages.count >= 6)
				break;
			NSNumber *thumbId = [g[@"isCollectible"] boolValue]
					? (g[@"modelThumbFileId"] ?: g[@"modelStickerFileId"])
					: (g[@"thumbFileId"] ?: g[@"stickerFileId"]);
			if (![thumbId isKindOfClass:NSNumber.class] || thumbId.integerValue <= 0)
				continue;
			UIImage *img = self.mediaImages[thumbId];
			if (img)
				[giftImages addObject:img];
			else
				[self downloadMediaImage:thumbId];
		}
		if (giftImages.count)
			model[TGProfileHeaderGifts] = giftImages;
	}
	if (self.avatarImage)
		model[TGProfileHeaderAvatar] = self.avatarImage;
	if (self.botVerificationImage)
		model[TGProfileHeaderBotVerification] = self.botVerificationImage;
	if (music)
		model[TGProfileHeaderMusic] = music;
	if (self.userRating)
		model[TGProfileHeaderLevel] = self.userRating[@"level"] ?: @0;

	CGFloat height = [TGProfileHeaderView heightForWidth:width model:model];
	TGProfileHeaderView *header = [[TGProfileHeaderView alloc]
			initWithFrame:CGRectMake(0, 0, width, height)];
	__weak typeof(self) weakSelf = self;
	header.avatarTap = ^{ [weakSelf avatarTapped]; };
	header.actionTap = ^(NSString *key){ [weakSelf handleActionKey:key]; };
	header.musicTap = ^{ [weakSelf musicStripTapped]; };
	header.levelTap = ^{ [weakSelf levelBadgeTapped]; };
	[header configureWithModel:model];
	if (self.videoAvatarPath)
		[header playAvatarVideoAtPath:self.videoAvatarPath from:self.videoAvatarFrame];
	else if (self.stickerAvatarPath)
		[header playAvatarSticker:self.stickerAvatarPath colours:self.stickerAvatarColours];
	self.headerView = header;
	self.tableView.tableHeaderView = header;
	self.tableView.backgroundColor = [[TGTheme shared] groupedBackgroundColour];

	// The status line listens to presence too: a status arriving while the
	// profile is open refreshes the line (B4).
	if ([self showsSavedMessages]){
		header.statusText = nil;
	} else if (self.isOwnProfile){
		// You are using the app, so to yourself you are online.
		self.restingStatus = @"online";
		header.statusColour = [[TGTheme shared] accentColour];
		[self statusLabelOwnerChanged:nil];
	} else if (self.userId){
		[[TGPeerStore shared] refreshPeerForId:self.userId
									completion:^(TGPeer *peer){
			if (!peer.lastSeenText.length)
				return;
			if (!weakSelf.isBot && !weakSelf.fixedStatus)
				weakSelf.restingStatus = peer.lastSeenText;
			[weakSelf statusLabelOwnerChanged:nil];
		}];
	} else {
		[self updateGroupStatus];
		[[TGPeerStore shared] refreshPeerForId:self.chatId
									completion:^(TGPeer *peer){
			if (peer.memberCount > 0 && weakSelf.memberCount <= 0){
				weakSelf.memberCount = peer.memberCount;
				[weakSelf updateGroupStatus];
			}
		}];
	}

	int64_t peerId = self.userId ?: self.chatId;
	if (!peerId)
		return;
	UIImage *cached = [[TGPeerStore shared] cachedAvatarForPeer:peerId
														   side:TGMetricProfileAvatar];
	if (cached){
		self.avatarImage = cached;
		header.avatarImage = cached;
		return;
	}
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:TGMetricProfileAvatar
								 completion:^(UIImage *image){
		if (!image)
			return;
		weakSelf.avatarImage = image;
		weakSelf.headerView.avatarImage = image;
	}];
}

- (void)updateGroupStatus {
	if (self.userId || self.memberCount <= 0)
		return;
	NSString *count = TGLocalizedPlural(
			self.isChannel ? @"%d subscriber" : @"%d member",
			self.isChannel ? @"%d subscribers" : @"%d members",
			self.memberCount);
	self.restingStatus = self.onlineCount > 0 && !self.isChannel
			? [NSString stringWithFormat:@"%@, %@",
					count, TGLocalizedFormat(@"%@ online",
							[NSString stringWithFormat:@"%ld",
									(long)self.onlineCount])]
			: count;
	[self statusLabelOwnerChanged:nil];
}

- (BOOL)isOwner {
	return [self.myStatus isEqualToString:@"owner"];
}

- (BOOL)isOwnProfile {
	return self.userId && self.userId == [[TGProfileStore shared].me[@"id"] longLongValue];
}

/// The saved-music strip in the header. The header view calls this through
/// musicTap; the method was dropped when the header became its own view, so a
/// tap on the strip ended the app with an unrecognized selector.
- (void)musicStripTapped {
	TGProfileAudioViewController *audio = [[TGProfileAudioViewController alloc] init];
	audio.userId = self.userId;
	audio.subjectTitle = self.name.length ? self.name : @"Profile Music";
	audio.autoplay = YES;
	audio.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:audio animated:YES];
}

/// Official pushes the Rating screen from the level badge
/// (PeerInfoHeaderNode, ProfileLevelInfoScreen).
- (void)levelBadgeTapped {
	if (!self.userRating)
		return;
	BOOL mine = self.userId && self.userId == [[TGProfileStore shared].me[@"id"] longLongValue];
	TGProfileLevelViewController *screen = [[TGProfileLevelViewController alloc]
			initWithRating:self.userRating pending:(mine ? self.pendingRating : nil)
			   pendingDate:(mine ? self.pendingRatingDate : 0) name:(mine ? nil : self.name)];
	screen.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:screen animated:YES];
}

/// Official plays a moving profile picture in the header
/// (PeerInfoAvatarListNode); here only where the device decodes it beside a
/// scrolling list (TGCapabilities canPlayVideoAvatars).
- (void)loadVideoAvatar:(id)videoAvatar {
	if (![videoAvatar isKindOfClass:NSDictionary.class] || ![TGCapabilities canPlayVideoAvatars])
		return;
	NSNumber *fileId = videoAvatar[@"fileId"];
	double frame = [videoAvatar[@"frame"] doubleValue];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] downloadFile:fileId.integerValue completion:^(NSString *path){
		if (!path.length)
			return;
		dispatch_async(dispatch_get_main_queue(), ^{
			TGProfileViewController *me = weakSelf;
			if (!me || [me.videoAvatarPath isEqualToString:path])
				return;
			me.videoAvatarPath = path;
			me.videoAvatarFrame = frame;
			[me.headerView playAvatarVideoAtPath:path from:frame];
		});
	}];
}

/// A photo made from a sticker of a set plays the sticker over its fill, as
/// official's AvatarVideoNode does; the same devices as a video picture.
- (void)loadStickerAvatar:(id)stickerAvatar {
	if (![stickerAvatar isKindOfClass:NSDictionary.class] || ![TGCapabilities canPlayVideoAvatars])
		return;
	NSArray *colours = stickerAvatar[@"colours"];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] avatarSticker:stickerAvatar completion:^(NSString *path, NSString *format){
		if (!path.length || [format isEqualToString:@"webp"])
			return;
		dispatch_async(dispatch_get_main_queue(), ^{
			TGProfileViewController *me = weakSelf;
			if (!me || me.videoAvatarPath || [me.stickerAvatarPath isEqualToString:path])
				return;
			me.stickerAvatarPath = path;
			me.stickerAvatarColours = colours;
			[me.headerView playAvatarSticker:path colours:colours];
		});
	}];
}

@end

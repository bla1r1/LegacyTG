#import "TGProfileViewControllerInternal.h"
#import "TGProfileLevelViewController.h"
#import "TGProfileStore.h"
#import "TGCapabilities.h"
#import "TGPeerStore.h"
#import "TGStyle.h"
#import "TGProfileHeaderView.h"
#import "TGProfileAudioViewController.h"
#import "TGProfileLogic.h"
#import "TGGroupLogic.h"
#import "TGGroupStore.h"
#import "TGPeerStore.h"
#import "TGLocalization.h"
#import "TGStatusText.h"
#import "TGAlertSheet.h"

@implementation TGProfileViewController (TGProfileHeader)

/// The tiles under the name, in the official order, as data for the shared
/// header: a glyph, the official word and the routing key.
- (NSArray *)headerActions {
	if (self.isOwnProfile)
		return @[];
	NSMutableArray *tiles = [NSMutableArray array];
	if (self.topicId){
		// Official topic info: Mute, Search (from the topic's chat), More.
		BOOL muted = [self topicMuted];
		[tiles addObject:@{@"glyph" : muted ? @"unmute" : @"mute",
				@"title" : muted ? @"Unmute" : @"Mute", @"key" : muted ? @"unmute" : @"mute"}];
		if (self.onSearchTapped)
			[tiles addObject:@{@"glyph" : @"search", @"title" : @"Search", @"key" : @"search"}];
		[tiles addObject:@{@"glyph" : @"more", @"title" : @"More", @"key" : @"more"}];
		return tiles;
	}
	if (self.userId){
		NSDictionary *faces = @{
			@"message" : @[@"chat", @"Message"],
			@"call" : @[@"call", @"Call"],
			@"video" : @[@"video", @"Video"],
			@"stop" : @[@"block", @"Stop"],
			@"mute" : self.muted ? @[@"unmute", @"Unmute"] : @[@"mute", @"Mute"],
			@"search" : @[@"search", @"Search"],
			@"more" : @[@"more", @"More"],
		};
		for (NSString *key in TGProfileUserTiles(@{
			@"inChat" : @(self.onSearchTapped != nil),
			@"isBot" : @(self.isBot),
			@"isSupport" : @(self.isSupport),
			@"isDeleted" : @(self.isDeletedUser),
			@"canCall" : @(self.canCall || self.hasPrivateCalls),
			@"canVideo" : @(self.canCall && self.canVideoCall && [TGCapabilities canEncodeVideoCall]),
			@"blocked" : @(self.blocked),
		}))
			[tiles addObject:@{@"glyph" : faces[key][0], @"title" : faces[key][1],
					@"key" : [key isEqualToString:@"mute"] && self.muted ? @"unmute" : key}];
	} else {
		BOOL owner = [self isOwner];
		NSDictionary *faces = @{
			@"voice" : @[@"videoChat", self.isChannel ? @"Live Stream" : @"Voice Chat"],
			@"message" : @[@"chat", @"Message"],
			@"mute" : self.muted ? @[@"unmute", @"Unmute"] : @[@"mute", @"Mute"],
			@"discuss" : @[@"comments", @"Discuss"],
			@"search" : @[@"search", @"Search"],
			@"leave" : @[@"logout", @"Leave"],
			@"more" : @[@"more", @"More"],
		};
		for (NSString *key in TGProfileChatTiles(@{
			@"isChannel" : @(self.isChannel),
			@"isSupergroup" : @(TGProfileIsSupergroup(self.chatId)),
			@"hasVideoChat" : @(self.videoChatId != 0),
			@"canStartVideoChat" : @(owner || [self.myRights[@"can_manage_video_chats"] boolValue]),
			@"hasDirect" : @(self.directMessagesChatId != 0 || self.hasDirectMessages),
			@"managesDirect" : @(self.canManageDirectMessages),
			@"hasDiscussion" : @(self.linkedChatId != 0),
			@"canSearch" : @(self.onSearchTapped != nil),
			@"isMember" : @(self.myStatus && ![self.myStatus isEqualToString:@"left"]),
			@"canManage" : @(self.canManage),
		}))
			[tiles addObject:@{@"glyph" : faces[key][0], @"title" : faces[key][1], @"key" : key}];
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
	NSDictionary *marks = TGProfileNameMarks(@{
		@"isFake" : @(self.isFake), @"isScam" : @(self.isScam),
		@"isVerified" : @(self.isVerified), @"isPremium" : @(self.isPremium),
		@"hasStatus" : @(self.emojiStatusId != 0),
	});
	BOOL hasStatus = [marks[@"status"] boolValue];
	NSMutableDictionary *model = [@{
		TGProfileHeaderName : self.name ?: @"",
		TGProfileHeaderInitials : [TGIcons initialsForTitle:self.name],
		TGProfileHeaderColourId : @(self.userId ?: self.chatId),
		TGProfileHeaderEmojiStatusId : @(hasStatus ? self.emojiStatusId : 0),
		TGProfileHeaderVerified : marks[@"verified"],
		TGProfileHeaderPremium : marks[@"premium"],
		TGProfileHeaderActions : actions,
	} mutableCopy];
	NSDictionary *cover = [[TGProfileStore shared] profileCoverForRecord:self.coverRecord
			dark:[[TGTheme shared] isDark]];
	[self fetchProfileBackgroundEmojiImage:[cover[@"emojiId"] longLongValue]];
	if (cover[@"topColour"])
		model[TGProfileHeaderCoverTopColour] = cover[@"topColour"];
	if (cover[@"bottomColour"])
		model[TGProfileHeaderCoverBottomColour] = cover[@"bottomColour"];
	if (cover[@"symbolColour"])
		model[TGProfileHeaderCoverSymbolColour] = cover[@"symbolColour"];
	if (self.isForum && !self.topicId)
		model[TGProfileHeaderForum] = @YES;
	if (self.topicId){
		// The topic's own name and bubble, not the group's.
		NSString *topicName = self.topicInfo[@"name"] ?: self.name ?: @"";
		model[TGProfileHeaderName] = topicName;
		self.avatarImage = [TGIcons topicIconWithTitle:[self.topicInfo[@"general"] boolValue] ? @"#" : topicName
				colour:[self.topicInfo[@"colour"] intValue] side:TGMetricProfileHeaderAvatar];
	}
	if (marks[@"tag"])
		model[TGProfileHeaderTag] = [TGLocalized(marks[@"tag"]) uppercaseString];
	if (self.emojiStatusImage && hasStatus)
		model[TGProfileHeaderEmojiStatusImage] = self.emojiStatusImage;
	if (self.profileBackgroundEmojiImage)
		model[TGProfileHeaderCoverEmoji] = self.profileBackgroundEmojiImage;
	NSMutableArray *shownGifts = [NSMutableArray array];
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
			if (img){
				[giftImages addObject:img];
				[shownGifts addObject:g];
			} else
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

	if (self.photoPager)
		model[TGProfileHeaderPhotoPager] = self.photoPager;
	if (self.activeStories){
		int32_t lastRead = [self.activeStories[@"maxReadStoryId"] intValue];
		NSMutableArray *ring = [NSMutableArray array];
		for (NSDictionary *story in self.activeStories[@"stories"])
			[ring addObject:@([story[@"storyId"] intValue] > lastRead)];
		model[TGProfileHeaderStoryRing] = ring;
	}

	CGFloat height = [TGProfileHeaderView heightForWidth:width model:model];
	TGProfileHeaderView *header = [[TGProfileHeaderView alloc]
			initWithFrame:CGRectMake(0, 0, width, height)];
	__weak typeof(self) weakSelf = self;
	header.avatarTap = ^{ [weakSelf avatarTapped]; };
	header.avatarHold = ^{ [weakSelf openAvatarPhotos]; };
	if (hasStatus || [marks[@"premium"] boolValue])
		header.emojiStatusTap = ^{ [weakSelf emojiStatusTapped]; };
	header.actionTap = ^(NSString *key){ [weakSelf handleActionKey:key]; };
	header.musicTap = ^{ [weakSelf musicStripTapped]; };
	header.giftTap = ^(NSInteger index){ [weakSelf openGift:shownGifts[(NSUInteger)index]]; };
	if (self.statusHiddenByUs)
		header.hiddenStatusTap = ^{ [weakSelf hiddenStatusTapped]; };
	header.levelTap = ^{ [weakSelf levelBadgeTapped]; };
	[header configureWithModel:model];
	if (self.photoPager)
		;   // the opened photo covers the small one
	else if (self.videoAvatarPath)
		[header playAvatarVideoAtPath:self.videoAvatarPath from:self.videoAvatarFrame];
	else if (self.stickerAvatarPath)
		[header playAvatarSticker:self.stickerAvatarPath colours:self.stickerAvatarColours];
	self.headerView = header;
	self.tableView.tableHeaderView = header;
	[self updateBarTitle];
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
		[self statusLabelOwnerChanged:nil];
		[self refreshPresence];
	} else if (self.topicId){
		[self updateGroupStatus];
		return;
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
	// The store's pictures are circles; a forum brings its own.
	if (!peerId || self.isForum)
		return;
	UIImage *cached = [[TGPeerStore shared] cachedAvatarForPeer:peerId
														   side:TGMetricProfileHeaderAvatar];
	if (cached){
		self.avatarImage = cached;
		header.avatarImage = cached;
		return;
	}
	[[TGPeerStore shared] loadAvatarForPeer:peerId side:TGMetricProfileHeaderAvatar
								 completion:^(UIImage *image){
		if (!image || weakSelf.isForum)
			return;
		weakSelf.avatarImage = image;
		weakSelf.headerView.avatarImage = image;
	}];
}

- (void)loadForumAvatar {
	// Topic Info shows the topic's bubble, never the group's picture.
	if (self.topicId)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] chatRecordForChat:self.chatId completion:^(NSDictionary *chat){
		NSDictionary *photo = [chat[@"photo"] isKindOfClass:NSDictionary.class] ? chat[@"photo"] : nil;
		NSNumber *fileId = photo[@"small"][@"id"];
		if (!fileId)
			return;
		[[TGProfileStore shared] downloadFile:fileId.integerValue priority:TGDownloadPriorityAvatar
								   completion:^(NSString *path){
			[weakSelf applyAvatarImageAtPath:path];
		}];
	}];
}

/// The line of a person: support, bot, or their last seen. A deleted account
/// has none.
- (void)refreshPresence {
	if (!self.userId || self.isOwnProfile || [self showsSavedMessages])
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] userInfo:self.userId completion:^(NSDictionary *user){
		TGProfileViewController *me = weakSelf;
		if (!me || !user)
			return;
		NSString *fixed = TGProfileFixedStatus(user);
		BOOL hidden = !fixed && TGStatusHiddenByMyPrivacy(user[@"status"]);
		me.restingStatus = fixed ?: TGStatusTextFromTDStatus(user[@"status"]);
		BOOL online = !fixed && TGUserStatusOnlineAt(user[@"status"], [NSDate date].timeIntervalSince1970);
		me.headerView.statusColour = online ? [[TGTheme shared] accentColour]
				: [[TGTheme shared] secondaryTextColour];
		[me statusLabelOwnerChanged:nil];
		if (hidden != me.statusHiddenByUs){
			me.statusHiddenByUs = hidden;
			[me buildHeader];
		}
	}];
}

- (void)presenceChanged:(NSNotification *)note {
	if (self.userId && [note.userInfo[@"userId"] longLongValue] == self.userId)
		[self refreshPresence];
}

/// Once the name has gone under the bar, the bar says whose page this is.
- (void)updateBarTitle {
	CGFloat top = self.tableView.contentOffset.y + self.tableView.contentInset.top;
	NSString *title = self.headerView && top > self.headerView.nameBottom ? self.name ?: @"" : @"";
	if (![self.navigationItem.title ?: @"" isEqualToString:title])
		self.navigationItem.title = title;
}

/// Official's PremiumPrivacyScreen without the Premium half: their last seen
/// comes back once ours is shown.
- (void)hiddenStatusTapped {
	__weak typeof(self) weakSelf = self;
	NSString *text = [TGLocalizedFormat(
			@"To see **%@'s** Last Seen time, either start showing your own Last Seen Time...", self.name ?: @"")
			stringByReplacingOccurrencesOfString:@"**" withString:@""];
	// A sheet: the action is too long for half an alert.
	[TGAlertSheet showChoices:@[TGLocalized(@"Show My Last Seen to Everyone")]
						title:TGLocalized(@"Show Your Last Seen") message:text
			 destructiveIndex:-1 inView:self.view onChoice:^(NSInteger index){
		[[TGProfileStore shared] setPrivacyRule:@"ShowStatus" to:@"everybody"
									 completion:^(BOOL ok, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!ok && error.length)
					[TGAlertSheet showMessage:error title:nil inView:weakSelf.view];
			});
		}];
	}];
}

- (void)updateGroupStatus {
	if (self.userId)
		return;
	if (self.topicId){
		// PeerInfo.TopicHeaderLocation: where the topic lives.
		NSString *group = [[TGPeerStore shared] peerForId:self.chatId].title ?: @"";
		self.restingStatus = TGLocalizedFormat(@"in %@", group);
		[self statusLabelOwnerChanged:nil];
		return;
	}
	if (self.memberCount <= 0){
		// Neither word before the chat's type is known.
		self.restingStatus = self.isChannel ? TGLocalized(@"channel")
				: self.isGroup ? TGLocalized(@"group") : @"";
		[self statusLabelOwnerChanged:nil];
		return;
	}
	NSString *count = TGStatusGroupDigits(TGLocalizedPlural(
			self.isChannel ? @"%d subscriber" : @"%d member",
			self.isChannel ? @"%d subscribers" : @"%d members",
			self.memberCount), self.memberCount);
	self.restingStatus = self.onlineCount > 0 && !self.isChannel
			? [NSString stringWithFormat:@"%@, %@",
					count, TGStatusGroupDigits(TGLocalizedFormat(@"%@ online",
							[NSString stringWithFormat:@"%ld", (long)self.onlineCount]),
							self.onlineCount)]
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

- (BOOL)topicMuted {
	return TGTopicIsMuted(self.topicInfo[@"notificationSettings"]);
}

/// One getForumTopic and the topic's link; the card redraws when each lands.
- (void)loadTopicInfo {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] forumTopic:self.topicId inChat:self.chatId completion:^(NSDictionary *info){
		TGProfileViewController *me = weakSelf;
		if (!me || !info)
			return;
		me.topicInfo = info;
		me.details = [me groupDetailsRows];
		[me buildHeader];
		[me reloadTableDebounced];
	}];
	[[TGGroupStore shared] forumTopicLinkForTopic:self.topicId inChat:self.chatId
									   completion:^(NSString *link){
		TGProfileViewController *me = weakSelf;
		if (!me || !link.length)
			return;
		me.topicLink = link;
		me.details = [me groupDetailsRows];
		[me reloadTableDebounced];
	}];
}

@end

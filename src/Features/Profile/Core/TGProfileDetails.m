#import "TGWebAppAccess.h"
#import "TGChatListStore.h"
#import "TGProfileViewControllerInternal.h"
#import "TGProfileStore.h"
#import "TGNameWithStatus.h"
#import "TGCustomEmojiStore.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGMemberCell.h"
#import "TGGroupMemberActions.h"
#import "TGProfileAudioViewController.h"
#import "TGMusicPlayer.h"
#import "TGChatViewController.h"
#import "TGSimilarChannelsViewController.h"
#import "TGDMTopicsViewController.h"
#import "UIImage+WebP.h"
#import <AVFoundation/AVFoundation.h>
#import "TGProfileViewController.h"
#import "TGProfileLogic.h"









@implementation TGProfileViewController (TGProfileDetails)

#pragma mark - details model
- (NSArray *)basicDetailsRows {
	return TGProfileUserInfoRows(@{
		@"phoneNumber"     : self.phoneNumber ?: @"",
		@"username"        : self.username ?: @"",
		@"activeUsernames" : self.activeUsernames ?: @[],
	});
}

/// The whole card, rebuilt once full info answers. Order and row kinds come
/// from TGProfileUserInfoRows so the host tests can check them without UIKit.
- (NSArray *)fullDetailsRowsWithBio:(NSString *)bio birthday:(NSString *)birthday {
	NSArray *rows = TGProfileUserInfoRows(@{
		@"phoneNumber"     : self.phoneNumber ?: @"",
		@"username"        : self.username ?: @"",
		@"activeUsernames" : self.activeUsernames ?: @[],
		@"botCanBeEdited"  : @(self.botCanBeEdited),
		@"botEmojiStatusAccess" : self.botEmojiStatusAccess ?: (id)[NSNull null],
		@"botLocationAccess" : TGWebAppAccess([TGChatListStore activeAccountSlot], self.userId,
				TGWebAppAccessLocation) ?: (id)[NSNull null],
		@"botBiometryAccess" : TGWebAppAccess([TGChatListStore activeAccountSlot], self.userId,
				TGWebAppAccessBiometry) ?: (id)[NSNull null],
		@"managerBotName"  : self.managerBotName ?: @"",
		@"hoursTheirZone"  : @(self.hoursTheirZone),
		@"fromReaction"    : @(self.sourceReaction != nil),
		@"canDeleteReaction" : @([self.sourceReaction[@"canDelete"] boolValue]),
		@"isScam"          : @(self.isScam),
		@"isFake"          : @(self.isFake),
		@"birthday"        : birthday ?: @"",
		@"bio"             : bio ?: @"",
		@"note"            : self.personalNote ?: @"",
		@"businessLocation": self.businessLocation ?: @"",
		@"businessInfo"    : self.businessInfo ?: (id)[NSNull null],
		@"isOwnProfile"    : @(self.isOwnProfile),
		@"isContact"       : @(self.isContact),
		@"isBot"           : @(self.isBot),
		@"botCanJoinGroups": @(self.botCanJoinGroups),
		@"botVerification" : self.botVerification ?: @"",
		@"birthdayToday"   : @(self.birthdayToday),
		@"hasMainWebApp"   : @(self.hasMainWebApp),
		@"hasEncryptionKey": @(self.encryptionKeyHash != nil),
		@"tonRevenue"      : self.tonRevenue ?: @{},
		@"starsRevenue"    : self.starsRevenue ?: @{},
		@"addedToAttachmentMenu" : @(self.addedToAttachmentMenu),
		@"botFlags" : self.botFlags ?: @{},
		@"acceptedGiftTypes" : self.acceptedGiftTypes ?: @{},
		@"blocked"         : @(self.blocked),
		@"unofficialApp"   : @(self.usesUnofficialApp),
		@"affiliatePermille": @(self.affiliatePermille),
		@"name"            : self.name ?: @"",
	});
	return [TGProfileCallDetails(self.callMessages)
			arrayByAddingObjectsFromArray:[self unfoldedRows:rows]];
}

- (NSArray *)unfoldedRows:(NSArray *)rows {
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:rows.count];
	for (NSDictionary *row in rows){
		NSMutableDictionary *copy = [row mutableCopy];
		if ([self.expandedKinds containsObject:row[@"kind"]])
			copy[@"expanded"] = @YES;
		[out addObject:copy];
	}
	return out;
}

/// The community is its own section before the card, so the card keeps only
/// the link, the description and Settings.
- (NSArray *)groupDetailsRows {
	return [self unfoldedRows:TGProfileGroupInfoRows(@{
		@"canRestrict"     : @([self isOwner] || [self.myRights[@"can_restrict_members"] boolValue]),
		@"administratorCount" : @(self.administratorCount),
		@"memberCount"     : @(self.memberCount),
		@"requestCount"    : @(self.requestCount),
		@"inviteLink"      : self.inviteLink ?: @"",
		@"username"        : self.groupUsername ?: @"",
		@"activeUsernames" : self.groupActiveUsernames ?: @[],
		@"isScam"          : @(self.isScam),
		@"isFake"          : @(self.isFake),
		@"description"     : self.chatDescription ?: @"",
		@"botVerification" : self.botVerification ?: @"",
		@"boostLevel"      : @(self.boostLevel),
		@"balance"         : self.balanceText ?: @"",
		@"canManage"       : @(self.canManage),
		@"isChannel"       : @(self.isChannel),
	})];
}

/// The person's personal channel: one getChat, then a row at the top of the
/// card that opens it like any chat the list holds.
- (void)fetchEmojiStatusImage:(int64_t)emojiId {
	__weak typeof(self) weakSelf = self;
	[self fetchCustomEmojiImage:emojiId done:^(UIImage *image){
		if (weakSelf.emojiStatusId != emojiId)
			return;
		weakSelf.emojiStatusImage = image;
		[weakSelf buildHeader];
	}];
}

- (void)fetchProfileBackgroundEmojiImage:(int64_t)emojiId {
	if (emojiId == self.profileBackgroundEmojiId)
		return;
	self.profileBackgroundEmojiId = emojiId;
	self.profileBackgroundEmojiImage = nil;
	if (!emojiId)
		return;
	__weak typeof(self) weakSelf = self;
	[self fetchCustomEmojiImage:emojiId done:^(UIImage *image){
		// The chat and the user record can each name a symbol; the last one
		// asked for wins, not the last one downloaded.
		if (weakSelf.profileBackgroundEmojiId != emojiId)
			return;
		weakSelf.profileBackgroundEmojiImage = image;
		[weakSelf buildHeader];
	}];
}

/// The verifier bot's mark, the same custom emoji route as the status.
- (void)fetchBotVerificationImage:(int64_t)emojiId {
	if (!emojiId || emojiId == self.botVerificationIconId)
		return;
	self.botVerificationIconId = emojiId;
	__weak typeof(self) weakSelf = self;
	[self fetchCustomEmojiImage:emojiId done:^(UIImage *image){
		weakSelf.botVerificationImage = image;
		[weakSelf buildHeader];
	}];
}

- (void)fetchCustomEmojiImage:(int64_t)emojiId done:(void (^)(UIImage *image))done {
	[[TGProfileStore shared] customEmojiStickersForIds:@[@(emojiId)] completion:^(NSArray *stickers){
		NSNumber *thumb = stickers.count ? stickers[0][@"thumbId"] : nil;
		if (![thumb isKindOfClass:NSNumber.class] || !thumb.integerValue)
			return;
		[[TGProfileStore shared] downloadFile:thumb.integerValue
							   priority:TGDownloadPriorityAvatar
							 completion:^(NSString *path){
			if (!path.length)
				return;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
				UIImage *image = [UIImage imageWithContentsOfFile:path]
						?: [UIImage convertFromWebP:path compressedData:nil error:nil];
				dispatch_async(dispatch_get_main_queue(), ^{
					if (image && done)
						done(image);
				});
			});
		}];
	}];
}

- (void)fetchPersonalChannel:(int64_t)chatId {
	if (self.personalChannel)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] chatRecordForChat:chatId completion:^(NSDictionary *chat){
		TGProfileViewController *me = weakSelf;
		if (!me || !chat)
			return;
		NSString *title = chat[@"title"] ?: @"";
		NSNumber *photoId = chat[@"photo"][@"small"][@"id"];
		me.personalChannel = @{
			@"chatId" : @(chatId),
			@"title" : title,
			@"photoFileId" : [photoId isKindOfClass:NSNumber.class] ? photoId : @0,
		};
		if ([photoId isKindOfClass:[NSNumber class]] && photoId.integerValue > 0 &&
				!me.chatAvatars[@(chatId)]){
			[me loadAvatarForChatId:chatId kind:@"channel"];
		}
		// The personal channel is its own section above the card, not a row
		// inside it. Its row is a chat-list item, so the last post reads as
		// the preview under the channel name.
		[[TGProfileStore shared] memberCountForChat:chatId completion:^(NSInteger count){
			TGProfileViewController *again = weakSelf;
			if (!again)
				return;
			again.personalChannelMemberCount = count;
			[again reloadTableDebounced];
		}];
		[[TGProfileStore shared] historyForChat:chatId limit:1 completion:^(NSArray *messages){
			TGProfileViewController *again = weakSelf;
			if (!again)
				return;
			NSDictionary *last = messages.lastObject;
			NSString *preview = [last[@"text"] isKindOfClass:NSString.class]
					? last[@"text"] : @"";
			if (!preview.length && [last[@"photoId"] respondsToSelector:@selector(longLongValue)])
				preview = @"Photo";
			again.personalChannelPreview = preview;
			[again reloadTableDebounced];
		}];
		[me reloadTableDebounced];
	}];
}

- (void)reloadTableDebounced {
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(doReloadTable) object:nil];
	[self performSelector:@selector(doReloadTable) withObject:nil afterDelay:0.05];
}

- (void)doReloadTable {
	[self rebuildSections];
}


@end

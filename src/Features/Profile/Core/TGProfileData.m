#import "TGProfileViewControllerInternal.h"
#import "TGLocalization.h"
#import "TGProfileStore.h"
#import "TGProfileSupport.h"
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
#import "TGGroupLogic.h"
#import "TGProfileLogic.h"
#import "TGStatusText.h"
#import "TGStoryStore.h"








static void TGApplyPeerEmojiStatusAndCover(TGProfileViewController *vc, NSDictionary *record) {
	if (!vc || ![record isKindOfClass:NSDictionary.class])
		return;
	NSDictionary *statusType = [record[@"emoji_status"] isKindOfClass:NSDictionary.class]
			? record[@"emoji_status"][@"type"] : nil;
	int64_t statusId = [statusType[@"custom_emoji_id"] longLongValue]
			?: [statusType[@"model_custom_emoji_id"] longLongValue];
	if (!statusId && [record[@"upgraded_gift_colors"] isKindOfClass:NSDictionary.class])
		statusId = [record[@"upgraded_gift_colors"][@"symbol_custom_emoji_id"] longLongValue];
	if (statusId && statusId != vc.emojiStatusId) {
		vc.emojiStatusId = statusId;
		[vc fetchEmojiStatusImage:statusId];
	}
	int64_t bgEmojiId = [record[@"profile_background_custom_emoji_id"] longLongValue];
	if (!bgEmojiId)
		bgEmojiId = [statusType[@"symbol_custom_emoji_id"] longLongValue];
	if (!bgEmojiId && [record[@"upgraded_gift_colors"] isKindOfClass:NSDictionary.class])
		bgEmojiId = [record[@"upgraded_gift_colors"][@"symbol_custom_emoji_id"] longLongValue];
	if (bgEmojiId)
		[vc fetchProfileBackgroundEmojiImage:bgEmojiId];
	NSDictionary *backdrop = [statusType[@"backdrop_colors"] isKindOfClass:NSDictionary.class]
			? statusType[@"backdrop_colors"] : nil;
	NSNumber *centerRgb = backdrop[@"center_color"];
	if ([centerRgb respondsToSelector:@selector(intValue)] && [centerRgb intValue] != 0)
		vc.giftCoverColour = TGColourFromRGB([centerRgb intValue]);
	NSNumber *edgeRgb = backdrop[@"edge_color"];
	if ([edgeRgb respondsToSelector:@selector(intValue)] && [edgeRgb intValue] != 0)
		vc.giftCoverEdgeColour = TGColourFromRGB([edgeRgb intValue]);
	NSNumber *symbolRgb = backdrop[@"symbol_color"];
	if ([symbolRgb respondsToSelector:@selector(intValue)] && [symbolRgb intValue] != 0)
		vc.giftCoverSymbolColour = TGColourFromRGB([symbolRgb intValue]);
}

@implementation TGProfileViewController (TGProfileData)

#pragma mark - profile data
- (void)loadOwnRole {
	if (self.userId || !self.chatId)
		return;
	int64_t meId = [[TGProfileStore shared].me[@"id"] longLongValue];
	if (!meId)
		return;
	__weak typeof(self) weakSelf = self;
	// The type tells the profile whether "members" or "subscribers" is the
	// word, and a basic group's invite right lives on the chat rather than
	// on a member record. Read it before the member so both answers land in
	// the same order whichever request finishes first.
	[[TGProfileStore shared] chatRecordForChat:self.chatId completion:^(NSDictionary *chat){
		TGProfileViewController *me = weakSelf;
		if (!me)
			return;
		NSString *kind = chat[@"type"][@"@type"];
		BOOL wasChannel = me.isChannel;
		me.isGroup = [kind isEqualToString:@"chatTypeBasicGroup"] ||
					 [kind isEqualToString:@"chatTypeSupergroup"];
		me.isChannel = [kind isEqualToString:@"chatTypeSupergroup"] &&
					   [chat[@"type"][@"is_channel"] boolValue];
		me.chatPermissions = [chat[@"permissions"] isKindOfClass:NSDictionary.class]
				? chat[@"permissions"] : @{};
		if (!me.name.length && [chat[@"title"] isKindOfClass:NSString.class] && [chat[@"title"] length])
			me.name = chat[@"title"];
		me.profileAccentColorId = chat[@"profile_accent_color_id"]
				? [chat[@"profile_accent_color_id"] integerValue] : -1;
		TGApplyPeerEmojiStatusAndCover(me, chat);
		[me updateGroupStatus];
		[me buildHeader];
		// A channel label built before this answer used the group words;
		// rebuild the card once the type is known.
		if (TGProfileTypeChangeNeedsDetailsReload(wasChannel, me.isChannel,
				me.details.count))
			[me loadDetails];

		[[TGProfileStore shared] chatMember:meId inChat:me.chatId
							completion:^(NSDictionary *member){
			TGProfileViewController *again = weakSelf;
			if (!again)
				return;
			NSDictionary *status = [member[@"status"] isKindOfClass:NSDictionary.class]
					? member[@"status"] : @{};
			NSString *role = status[@"@type"];
			again.myStatus = [role isEqualToString:@"chatMemberStatusCreator"] ? @"owner"
					: ([role isEqualToString:@"chatMemberStatusAdministrator"]
							? @"admin" : @"member");
			again.myRights = [status[@"rights"] isKindOfClass:NSDictionary.class]
					? status[@"rights"] : @{};
			BOOL owner = [again isOwner];
			BOOL hadInvite = again.canInvite;
			BOOL hadManage = again.canManage;
			again.canManage = owner || [again.myStatus isEqualToString:@"admin"];
			// A basic group has no administrator rights object; its
			// permissions are the chat's, and any unrestricted member may
			// invite. A supergroup asks the member's own rights record.
			if (again.isGroup && !again.isChannel &&
					![again.myStatus isEqualToString:@"admin"] && !owner){
				id canInvite = again.chatPermissions[@"can_invite_users"];
				again.canInvite = canInvite ? [canInvite boolValue] : YES;
			} else {
				again.canInvite = owner ||
						[again.myRights[@"can_invite_users"] boolValue];
			}
			// Only the tile row changes shape with this answer; rebuilding
			// the header for every role read would re-download the avatar.
			if (hadInvite != again.canInvite)
				[again buildHeader];
			[again updateNavigationItem];
			// The card gained or lost its Settings row with this answer.
			if (hadManage != again.canManage && again.details.count)
				[again loadDetails];
			[again reloadTableDebounced];
		}];
	}];
}

/// Only this screen's own peer. A group profile has the chat id, not the
/// supergroup id, so any group's full info re-reads a group profile - one
/// request, and the alternative is caching the mapping for no gain.
- (void)fullInfoChanged:(NSNotification *)note {
	NSString *kind = note.userInfo[@"kind"];
	BOOL mine;
	if ([kind isEqualToString:@"user"])
		mine = self.userId && [note.userInfo[@"id"] longLongValue] == self.userId;
	else if ([kind isEqualToString:@"chat"])
		mine = self.chatId && [note.userInfo[@"id"] longLongValue] == self.chatId;
	else
		mine = (self.userId == 0 && self.chatId != 0);
	if (mine)
		[self loadDetails];
}

- (void)membersChanged:(NSNotification *)note {
	if (self.chatId && [note.userInfo[@"chatId"] longLongValue] == self.chatId)
		[self loadDetails];
}

- (void)loadDetails {
	if (self.chatId) {
		__weak typeof(self) weakAlbumsSelf = self;
		[[TGStoryStore shared] storyAlbumsForChat:self.chatId completion:^(NSArray *albums) {
			TGProfileViewController *me = weakAlbumsSelf;
			if (!me) return;
			me.storyAlbums = albums ?: @[];
			[me rebuildSections];
		}];
	}
	self.muted = [[TGProfileStore shared] isChatMuted:self.chatId];

	if (!self.userId){
		__weak typeof(self) weakSelf = self;
		// A public group's link is its @name, not the invite link, and the
		// name lives on the supergroup record only. Ask once per profile.
		if (self.groupUsername == nil && self.chatId){
			[[TGProfileStore shared] supergroupSettingsForChat:self.chatId
					completion:^(NSDictionary *settings){
				TGProfileViewController *again = weakSelf;
				if (!again)
					return;
				NSArray *active = [settings[@"active"] isKindOfClass:NSArray.class]
						? settings[@"active"] : @[];
				NSString *name = active.count ? active[0] : @"";
				if (![name isKindOfClass:NSString.class])
					name = @"";
				BOOL gained = !again.groupUsername.length && name.length > 0;
				again.groupUsername = name;
				// The card was already built with the invite link; rebuild it
				// once the public name makes the official t.me link possible.
				if (gained && again.details.count)
					[again loadDetails];
			}];
		}
		[self loadOwnRole];
		[[TGProfileStore shared] membersOfChat:self.chatId completion:^(NSArray *members){
			weakSelf.members = members;
			[weakSelf reloadTableDebounced];
		}];
		// Group details: description, member count, invite link.
		[[TGProfileStore shared] chatProfile:self.chatId completion:^(NSDictionary *info){
			TGProfileViewController *me = weakSelf;
			if (!me)
				return;
			me.chatDescription = info[@"description"] ?: @"";
			me.memberCount = [info[@"members"] integerValue];
			me.onlineCount = [info[@"online"] integerValue];
			me.isVerified = [info[@"verified"] boolValue];
			me.botVerification = info[@"botVerification"] ?: @"";
			[me fetchBotVerificationImage:[info[@"botVerificationIconId"] longLongValue]];
			me.boostLevel = [info[@"boostLevel"] integerValue];
			me.myBoostCount = [info[@"myBoostCount"] integerValue];
			me.canSendGift = [info[@"canSendGift"] boolValue];
			me.hasLinkedChat = [info[@"hasLinkedChat"] boolValue];
			me.hasLocation = [info[@"hasLocation"] boolValue];
			me.canEnablePaidMessages = [info[@"canEnablePaidMessages"] boolValue];
			me.canEnablePaidReaction = [info[@"canEnablePaidReaction"] boolValue];
			me.inviteLink = info[@"inviteLink"] ?: @"";
			me.directMessagesChatId = [info[@"directMessagesChatId"] longLongValue];
			me.hasDirectMessages = [info[@"hasDirectMessages"] boolValue];
			me.canManageDirectMessages = [info[@"canManageDirectMessages"] boolValue];
			[me loadVideoAvatar:info[@"videoAvatar"]];
			[me loadStickerAvatar:info[@"stickerAvatar"]];
			[me updateGroupStatus];
			me.communityId = [info[@"communityId"] longLongValue];
			me.communityName = nil;
			me.communitySubtitle = nil;
			if (me.communityId != 0) {
				NSDictionary *commRecord = nil;
				for (NSDictionary *c in [TGProfileStore shared].communities) {
					if ([c[@"id"] longLongValue] == me.communityId) {
						commRecord = c;
						break;
					}
				}
				NSDictionary *fullComm = [[TGProfileStore shared] cachedCommunityFullInfo:me.communityId];
				NSString *commName = commRecord[@"name"];
				if (!commName.length && [fullComm[@"name"] isKindOfClass:[NSString class]]) {
					commName = fullComm[@"name"];
				}
				me.communityName = commName.length ? commName : @"Community";
				NSArray *commChats = [fullComm[@"chats"] isKindOfClass:[NSArray class]] ? fullComm[@"chats"] : @[];
				if (commChats.count > 0) {
					me.communitySubtitle = TGLocalizedFormat(@"Community with %@ chats", @(commChats.count));
				} else {
					me.communitySubtitle = @"Community";
				}
			}

			// The community is its own section before the card, so the card
			// keeps only the link, the description and Settings.
			me.details = TGProfileGroupInfoRows(@{
				@"inviteLink"           : me.inviteLink ?: @"",
				@"username"             : me.groupUsername ?: @"",
				@"description"          : info[@"description"] ?: @"",
				@"botVerification"      : me.botVerification ?: @"",
				@"boostLevel"           : @(me.boostLevel),
				@"canGetRevenueStatistics" : @([info[@"canGetRevenueStatistics"] boolValue] ||
						[info[@"canGetStarRevenueStatistics"] boolValue]),
				@"canManage"            : @(me.canManage),
				@"isChannel"            : @(me.isChannel),
			});
			[me buildHeader];
			[me reloadTableDebounced];

			if (me.communityId != 0) {
				[me loadCommunityPhotoOrAvatars];
				if (![[TGProfileStore shared] cachedCommunityFullInfo:me.communityId]) {
					[[TGProfileStore shared] communityFullInfo:me.communityId completion:^(NSDictionary *cinfo, NSString *err){
						TGProfileViewController *again = weakSelf;
						if (!again) return;
						[again reloadCommunityRow];
					}];
				}
			}

			// Similar channels are the last media pane, not an info row.
			if (me.isChannel){
				[[TGProfileStore shared] similarChatsForChat:me.chatId completion:^(NSArray *chats, NSInteger total){
					TGProfileViewController *again = weakSelf;
					if (!again || !chats.count)
						return;
					again.similarChatIds = chats;
					[again reloadTableDebounced];
				}];
			}

			// A linked discussion group or channel is edited in Settings;
			// the profile card itself does not list it.
			int64_t linkedId = [info[@"linkedChatId"] longLongValue];
			if (linkedId != 0)
				me.linkedChatId = linkedId;
		}];
		return;
	}

	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] userInfo:self.userId completion:^(NSDictionary *user){
		if (!user) return;
		NSString *updatedName = TGProfileUserName(user);
		if (updatedName.length)
			weakSelf.name = updatedName;
		// The marks beside the name and the scam/fake warning all come off
		// the plain user record; none needs the full-info call.
		NSDictionary *verification = user[@"verification_status"];
		weakSelf.isVerified = [verification[@"is_verified"] boolValue];
		weakSelf.isPremium = [user[@"is_premium"] boolValue];
		weakSelf.profileAccentColorId = user[@"profile_accent_color_id"]
				? [user[@"profile_accent_color_id"] integerValue] : -1;
		TGApplyPeerEmojiStatusAndCover(weakSelf, user);
		weakSelf.isScam = [verification[@"is_scam"] boolValue];
		weakSelf.isFake = [verification[@"is_fake"] boolValue];
		[weakSelf fetchBotVerificationImage:
				[verification[@"bot_verification_icon_custom_emoji_id"] longLongValue]];
		weakSelf.isContact = [user[@"is_contact"] boolValue];
		// A bot has no presence and cannot be a contact; neither has a
		// support account a last seen.
		if ([user[@"type"][@"@type"] isEqualToString:@"userTypeBot"]){
			weakSelf.isBot = YES;
			weakSelf.botCanJoinGroups = [user[@"type"][@"can_join_groups"] boolValue];
		}
		NSString *fixedStatus = TGProfileFixedStatus(user);
		if (fixedStatus.length){
			weakSelf.fixedStatus = YES;
			weakSelf.restingStatus = fixedStatus;
			[weakSelf statusLabelOwnerChanged:nil];
		} else if (TGStatusHiddenByMyPrivacy(user[@"status"])) {
			NSString *base = TGStatusTextFromTDStatus(user[@"status"]);
			if (base.length) {
				weakSelf.restingStatus = [NSString stringWithFormat:@"%@ (%@)", base, TGLocalized(@"when?")];
				[weakSelf statusLabelOwnerChanged:nil];
			}
		}
		// The contact flag arrives with this answer and decides the Edit
		// button, so the bar is rebuilt after it lands.
		[weakSelf updateNavigationItem];
		weakSelf.phoneNumber = user[@"phone_number"] ?: @"";
		if (weakSelf.isOwnProfile &&
				(!weakSelf.name.length || [weakSelf.name isEqualToString:@"."]))
			weakSelf.name = TGProfileDisplayName(user, weakSelf.phoneNumber);
		NSArray *activeUsernames = user[@"usernames"][@"active_usernames"];
		if ([activeUsernames isKindOfClass:NSArray.class] && activeUsernames.count) {
			weakSelf.activeUsernames = activeUsernames;
		} else if ([user[@"username"] length]) {
			weakSelf.activeUsernames = @[user[@"username"]];
		} else {
			weakSelf.activeUsernames = @[];
		}
		weakSelf.username = TGFirstUsername(user) ?: @"";
		weakSelf.details = [weakSelf basicDetailsRows];
		[weakSelf buildHeader];
		[weakSelf reloadTableDebounced];

		// The bio, the birthday and the channel live in the full record, which
		// this screen never asked for - so "about" was missing from a profile
		// that has one. The same call carries the block flag, so isUserBlocked
		// would send getUserFullInfo a second time.
		[[TGProfileStore shared] userProfile:weakSelf.userId completion:^(NSDictionary *info){
			weakSelf.blocked = [info[@"isBlocked"] boolValue];
			weakSelf.canCall = [info[@"canCall"] boolValue];
			weakSelf.canVideoCall = [info[@"canVideoCall"] boolValue];
			weakSelf.hasPrivateCalls = [info[@"hasPrivateCalls"] boolValue];
			weakSelf.hasPerChatBackground = [info[@"setChatBackground"] isKindOfClass:NSDictionary.class];
			weakSelf.canSendGift = [info[@"canSendGift"] boolValue];
			weakSelf.commonGroupCount = [info[@"commonGroups"] integerValue];
			weakSelf.businessLocation = info[@"businessLocation"] ?: @"";
			weakSelf.businessInfo = [info[@"businessInfo"] isKindOfClass:NSDictionary.class]
					? info[@"businessInfo"] : nil;
			weakSelf.botVerification = info[@"botVerification"] ?: @"";
			weakSelf.botVerificationParams = [info[@"botVerificationParams"] isKindOfClass:NSDictionary.class]
					? info[@"botVerificationParams"] : nil;
			weakSelf.botCanGetRevenueStatistics = [info[@"botCanGetRevenueStatistics"] boolValue];
			weakSelf.addedToAttachmentMenu = [info[@"addedToAttachmentMenu"] boolValue];
			weakSelf.botFlags = [info[@"botFlags"] isKindOfClass:NSDictionary.class]
					? info[@"botFlags"] : @{};
			weakSelf.acceptedGiftTypes = [info[@"acceptedGiftTypes"] isKindOfClass:NSDictionary.class]
					? info[@"acceptedGiftTypes"] : @{};
			weakSelf.botEditLinks = [info[@"botEditLinks"] isKindOfClass:NSDictionary.class]
					? info[@"botEditLinks"] : @{};
			weakSelf.botHasMediaPreviews = [info[@"botHasMediaPreviews"] boolValue];
			weakSelf.usesUnofficialApp = [info[@"unofficialApp"] boolValue];
			weakSelf.offersPhoneShare = [info[@"sharePhoneOffer"] boolValue];
			weakSelf.affiliatePermille = [info[@"affiliatePermille"] integerValue];
			[weakSelf loadVideoAvatar:info[@"videoAvatar"]];
			[weakSelf loadStickerAvatar:info[@"stickerAvatar"]];
			NSDictionary *rating = [info[@"rating"] isKindOfClass:NSDictionary.class] ? info[@"rating"] : nil;
			weakSelf.pendingRating = [info[@"pendingRating"] isKindOfClass:NSDictionary.class]
					? info[@"pendingRating"] : nil;
			weakSelf.pendingRatingDate = [info[@"pendingRatingDate"] longLongValue];
			if ((rating || weakSelf.userRating) && ![rating isEqual:weakSelf.userRating]){
				weakSelf.userRating = rating;
				[weakSelf buildHeader];
			}
			NSDictionary *firstAudio = [info[@"firstProfileAudio"]
					isKindOfClass:NSDictionary.class] ? info[@"firstProfileAudio"] : nil;
			if (![firstAudio isEqual:weakSelf.firstProfileAudio]){
				weakSelf.firstProfileAudio = firstAudio;
				[weakSelf buildHeader];
			}
			weakSelf.personalNote = info[@"note"] ?: @"";
			weakSelf.bioEntities = info[@"bioEntities"] ?: @[];
			weakSelf.noteEntities = info[@"noteEntities"] ?: @[];
			weakSelf.birthdayToday = [info[@"birthdayToday"] boolValue];
			weakSelf.hasPersonalPhoto = [info[@"personalPhoto"] longLongValue] != 0;
			NSString *bio = info[@"bio"];
			if (!bio.length && [info[@"botDescription"] length])
				bio = info[@"botDescription"];
			weakSelf.details = [weakSelf fullDetailsRowsWithBio:bio
													  birthday:info[@"birthday"]];
			// The tab the person chose goes first, and the screen opens on it
			// unless a tab has already been picked.
			NSString *mainTab = info[@"mainProfileTab"];
			if (mainTab.length){
				weakSelf.mainMediaKind = mainTab;
				if (!weakSelf.storedMediaKind.length)
					weakSelf.storedMediaKind = mainTab;
			}
			int64_t personalChatId = [info[@"personalChatId"] longLongValue];
			if (personalChatId != 0)   // a channel id is negative
				[weakSelf fetchPersonalChannel:personalChatId];
			[weakSelf buildHeader];
			[weakSelf reloadTableDebounced];
		}];

		// updateUser does not always carry a photo; getUser does.
		NSNumber *photoId = user[@"profile_photo"][@"small"][@"id"];
		if (photoId && ![photoId isEqual:weakSelf.avatarFileId]){
			weakSelf.avatarFileId = photoId;
			[[TGProfileStore shared] downloadFile:photoId.integerValue
								   priority:TGDownloadPriorityAvatar
								 completion:^(NSString *path){
				[weakSelf applyAvatarImageAtPath:path];
			}];
		}
	}];
}

/// The rows the plain user record can answer before full info arrives: just
/// the phone number and username, which are the parts that never move.

@end

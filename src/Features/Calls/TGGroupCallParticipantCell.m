#import "TGGroupCallParticipantCell.h"
#import "TGStyle.h"
#import "TGRows.h"
#import "TGLocalization.h"

NSString *TGGroupCallParticipantDetail(NSDictionary *participant) {
	// Official's order (VideoChatParticipantsComponent): you, then who is
	// talking (with a volume that is not 100%), then the bio, then listening.
	if ([participant[@"isCurrentUser"] boolValue])
		return TGLocalized(@"this is you");
	if (TGGroupCallParticipantSpeaks(participant)){
		NSInteger volume = [participant[@"volumeLevel"] integerValue] / 100;
		if (volume > 0 && volume != 100)
			return TGLocalizedFormat(@"%@ speaking", [NSString stringWithFormat:@"%ld%%", (long)volume]);
		return TGLocalized(@"speaking");
	}
	NSString *bio = [participant[@"bio"] isKindOfClass:NSString.class] ? participant[@"bio"] : @"";
	return bio.length ? bio : TGLocalized(@"listening");
}

BOOL TGGroupCallParticipantSpeaks(NSDictionary *participant) {
	return [participant[@"isSpeaking"] boolValue] && ![participant[@"isMutedForAllUsers"] boolValue]
			&& ![participant[@"isMutedForCurrentUser"] boolValue];
}

UIColor *TGGroupCallParticipantDetailColour(NSDictionary *participant) {
	if ([participant[@"isCurrentUser"] boolValue])
		return TGColourVideoChat(TGVideoChatAccent);
	return TGColourVideoChat(TGGroupCallParticipantSpeaks(participant)
			? TGVideoChatSpeaking : TGVideoChatSecondary);
}

UIColor *TGGroupCallParticipantMicColour(NSDictionary *participant) {
	if (TGGroupCallParticipantSpeaks(participant))
		return TGColourVideoChat(TGVideoChatSpeaking);
	// An admin's mute the person cannot lift is red, as official tints it.
	if ([participant[@"isMutedForAllUsers"] boolValue] && ![participant[@"canUnmuteSelf"] boolValue])
		return TGColourVideoChat(TGVideoChatLeaveGlyph);
	return TGColourVideoChat(TGVideoChatGlyphIdle);
}

TGGroupCallStep TGGroupCallNextStep(NSDictionary *call, BOOL tried, BOOL wasIn) {
	if (![call isKindOfClass:NSDictionary.class])
		return TGGroupCallStepNone;
	if (![call[@"isActive"] boolValue])
		return [call[@"scheduledStartDate"] intValue] > 0 || !wasIn ? TGGroupCallStepNone : TGGroupCallStepClose;
	if ([call[@"isJoined"] boolValue])
		return TGGroupCallStepNone;
	if (!tried || [call[@"needRejoin"] boolValue])
		return TGGroupCallStepJoin;
	return wasIn ? TGGroupCallStepClose : TGGroupCallStepNone;
}

BOOL TGGroupCallCanStart(NSDictionary *memberStatus) {
	if (![memberStatus isKindOfClass:NSDictionary.class])
		return NO;
	NSString *role = memberStatus[@"@type"];
	if ([role isEqualToString:@"chatMemberStatusCreator"])
		return [memberStatus[@"is_member"] boolValue] || !memberStatus[@"is_member"];
	NSDictionary *rights = memberStatus[@"rights"];
	return [role isEqualToString:@"chatMemberStatusAdministrator"] && [rights isKindOfClass:NSDictionary.class]
			&& [rights[@"can_manage_video_chats"] boolValue];
}

NSArray *TGGroupCallParticipantMenu(NSDictionary *participant, BOOL canManage, BOOL channel) {
	NSMutableArray *items = [NSMutableArray array];
	BOOL me = [participant[@"isCurrentUser"] boolValue];
	BOOL forced = [participant[@"isMutedForAllUsers"] boolValue] && ![participant[@"canUnmuteSelf"] boolValue];
	if (!me && !forced && ![participant[@"isMutedForCurrentUser"] boolValue]){
		NSInteger level = [participant[@"volumeLevel"] integerValue];
		[items addObject:@{@"action" : @"volume", @"slider" : @((level > 0 ? level : 10000) / 10000.0)}];
	}
	if (me){
		if ([participant[@"isHandRaised"] boolValue])
			[items addObject:@{@"action" : @"hand", @"title" : TGLocalized(@"Cancel Request to Speak"), @"icon" : @"close"}];
		return items;
	}
	if ([participant[@"canBeMutedForAllUsers"] boolValue])
		[items addObject:@{@"action" : @"mute", @"title" : TGLocalized(@"Mute"), @"icon" : @"mute"}];
	else if ([participant[@"canBeUnmutedForAllUsers"] boolValue])
		[items addObject:@{@"action" : @"unmute", @"title" : TGLocalized(@"Allow to Speak"), @"icon" : @"unmute"}];
	if ([participant[@"canBeMutedForCurrentUser"] boolValue])
		[items addObject:@{@"action" : @"muteForMe", @"title" : TGLocalized(@"Mute for Me"), @"icon" : @"mute"}];
	else if ([participant[@"canBeUnmutedForCurrentUser"] boolValue])
		[items addObject:@{@"action" : @"unmuteForMe", @"title" : TGLocalized(@"Unmute for Me"), @"icon" : @"unmute"}];
	if ([participant[@"userId"] longLongValue])
		[items addObject:@{@"action" : @"message", @"title" : TGLocalized(@"Send Message"), @"icon" : @"chat"}];
	else if ([participant[@"chatId"] longLongValue])
		[items addObject:@{@"action" : @"openChat", @"icon" : @"chat",
				@"title" : TGLocalized(channel ? @"Open Channel" : @"Open Group")}];
	if (canManage && [participant[@"userId"] longLongValue])
		[items addObject:@{@"action" : @"remove", @"title" : TGLocalized(@"Remove"), @"icon" : @"delete",
				@"destructive" : @YES}];
	return items;
}

NSMutableDictionary *TGGroupCallParticipantRow(NSDictionary *participant,
		UIColor *accentColour, UIImage *mutedIcon) {
	if (![participant isKindOfClass:NSDictionary.class])
		return nil;

	NSString *name = participant[@"name"];
	if (!name.length)
		name = [participant[@"kind"] isEqualToString:@"chat"]
				? TGLocalized(@"Channel") : TGLocalized(@"Participant");
	int64_t userId = [participant[@"userId"] longLongValue];
	int64_t chatId = [participant[@"chatId"] longLongValue];
	int64_t peerId = userId ?: chatId;

	NSMutableDictionary *row = TGPeerRow(@(peerId), name,
			TGGroupCallParticipantDetail(participant), nil);
	row[TGRowDetailColour] = TGGroupCallParticipantDetailColour(participant);
	row[TGRowAvatarUser] = @(userId != 0);

	BOOL speaking = [participant[@"isSpeaking"] boolValue] &&
			![participant[@"isMutedForAllUsers"] boolValue];
	row[TGRowOnline] = @(speaking);
	if ([participant[@"isCurrentUser"] boolValue] && accentColour)
		row[TGRowTitleColour] = accentColour;

	BOOL muted = [participant[@"isMutedForAllUsers"] boolValue] ||
			[participant[@"isMutedForCurrentUser"] boolValue];
	if (muted && mutedIcon)
		row[TGRowTrailingImage] = mutedIcon;
	return row;
}

// vim:ft=objc

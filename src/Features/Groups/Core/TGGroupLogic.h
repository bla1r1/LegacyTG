//
// TGGroupLogic.h - the small decisions of the group screens, out of UIKit so
// the host tests can check them.
//
#import <Foundation/Foundation.h>

/// The window "Clear History" sends for a choice: 0 = 1 week, 1 = 1 month,
/// 2 = today. "Today" is local midnight to `now`, not the last 24 hours.
FOUNDATION_EXPORT void TGClearHistoryWindowForChoice(NSInteger choiceIndex,
													 NSDate *now,
													 NSInteger *minDate,
													 NSInteger *maxDate);

/// The link the profile/settings screen copies or opens as the group's main
/// link: the primary when it is alive, otherwise the first alive link. An
/// all-revoked list has no main link.
FOUNDATION_EXPORT NSDictionary *TGInviteLinkPreferred(NSArray *links);

/// A details card built before the chat type answered used the group words;
/// it has to be rebuilt when the type changes and the card already exists.
FOUNDATION_EXPORT BOOL TGProfileTypeChangeNeedsDetailsReload(BOOL wasChannel,
															BOOL isChannel,
															NSUInteger detailsCount);

/// The name a member list row prints. TDLib's member record can carry an
/// empty name while the user record already knows one; the caller falls back
/// to the client and then to the pack's "Member".
FOUNDATION_EXPORT NSString *TGMemberRowName(NSDictionary *member);

/// The pack marks the name in confirmations as **bold**. The alert draws plain
/// text, so the key is looked up with the markers and they are removed after.
FOUNDATION_EXPORT NSString *TGStripBoldMarkers(NSString *text);

/// The tag beside a member's name on a peer row: an owner's purple, an
/// administrator's green, a plain member's own one grey; nothing without one.
FOUNDATION_EXPORT void TGApplyMemberTag(NSMutableDictionary *row, NSDictionary *member);

/// One member of the group as a TGPeerRow: face, name, role badge, emoji
/// status and chevron. The emoji status id is passed in so the model stays
/// pure; TGGroupStore is asked by the screen.
FOUNDATION_EXPORT NSDictionary *TGGroupMemberRowModel(NSDictionary *member,
													  int64_t statusEmojiId);

/// A group settings value row as the shared cell draws it: the title, the
/// value under it when it has one, the chevron when the tap opens a page and
/// the red title of a destructive action.
FOUNDATION_EXPORT NSDictionary *TGGroupInfoRowModel(NSString *title,
													NSString *detail,
													BOOL opens,
													BOOL destructive,
													BOOL disabled);

/// A forum topic's icon line for its info sheet: the colour, and that it has a
/// custom emoji.
FOUNDATION_EXPORT NSString *TGTopicIconLine(NSDictionary *info);

/// A topic's flags joined with a middle dot (General, Pinned, Closed,
/// Hidden), or "Open" when it has none.
FOUNDATION_EXPORT NSString *TGTopicStateLine(NSDictionary *info);

/// Official's group edit page (PeerInfoProfileItems, editing): the row ids
/// of each section in order, for what this account may do. `state` keys:
/// basic, owner, manager, canChangeInfo, canInvite, canRestrict, canPin,
/// isPublic, isForum, linked (NSNumber BOOLs) and requests (count).
/// Each section is @{@"rows": ids, @"footer": key or absent}. Ids:
/// groupType history inviteLinks linkedChannel reactions welcome appearance
/// topics members permissions administrators requests removed recentActions
/// community deleteGroup leaveGroup.
FOUNDATION_EXPORT NSArray *TGGroupEditSections(NSDictionary *state);

/// Official's group permissions with media expanded
/// (allGroupPermissionList(expandMedia: true)): @[chatPermissions key,
/// English title] in order. A forum adds Create Topics.
FOUNDATION_EXPORT NSArray *TGGroupPermissionSpecs(BOOL forum);

/// The Permissions row's value, "allowed/total" over that list.
FOUNDATION_EXPORT NSString *TGGroupPermissionCountLabel(NSDictionary *permissions, BOOL forum);

/// Official's group admin rights (ChannelAdminController, .group):
/// @[chatAdministratorRights key, English title] in order.
FOUNDATION_EXPORT NSArray *TGGroupAdminRightSpecs(BOOL forum);
/// The same for a channel.
FOUNDATION_EXPORT NSArray *TGChannelAdminRightSpecs(void);

/// The Reactions row's value from chat.available_reactions: "All
/// Reactions", "Disabled", or how many are allowed.
FOUNDATION_EXPORT NSString *TGGroupReactionsLabel(NSDictionary *available);

/// Slow mode steps official offers, in seconds, and the label of one.
FOUNDATION_EXPORT NSArray *TGSlowModeSteps(void);
FOUNDATION_EXPORT NSString *TGSlowModeLabel(NSInteger seconds);

/// Restriction lengths official offers (seconds; 0 is forever) and the
/// label of one.
FOUNDATION_EXPORT NSArray *TGRestrictDurations(void);
FOUNDATION_EXPORT NSString *TGRestrictDurationLabel(NSInteger seconds);

/// The rights an admin editor opens with: what Telegram holds for an admin,
/// else official's preset for a new one (everything but anonymity and
/// adding admins; a channel admin posts and edits too).
FOUNDATION_EXPORT NSDictionary *TGGroupAdminRightsStart(NSDictionary *held, BOOL channel);

/// Official InviteLinkListController's line under a link: who joined (or how
/// many still can), then revoked, expired or when it expires.
FOUNDATION_EXPORT NSString *TGInviteLinkSubtitle(NSDictionary *link, double now);

/// Official ChatRecentActionsFilterController's kinds, in its order: section,
/// title, and the chatEventLogFilters flags the row stands for.
FOUNDATION_EXPORT NSArray *TGEventLogFilterSpecs(BOOL channel);
/// chatEventLogFilters with every flag on except the titles in `off`; nil when
/// nothing is off (TDLib's "all").
FOUNDATION_EXPORT NSDictionary *TGEventLogFilters(NSSet *off, BOOL channel);

/// The Administrators row's number: supergroupFullInfo's administrator_count,
/// else the admins already loaded (a basic group has no count).
FOUNDATION_EXPORT NSInteger TGGroupAdminCount(NSDictionary *fullInfo, NSInteger loaded);
/// A chat can be added to this community by its owner, or by an admin who
/// may edit the chat list (addCommunityChat's rule).
FOUNDATION_EXPORT BOOL TGCommunityCanAddChat(NSDictionary *community);

/// Who may invite and who may make or manage topics in a forum, from the
/// chatMember status (creator, administrator rights) and the chat's own
/// permissions, which is where a plain member's rights live.
FOUNDATION_EXPORT BOOL TGForumCanInvite(NSDictionary *status, NSDictionary *permissions);
FOUNDATION_EXPORT BOOL TGForumCanCreateTopics(NSDictionary *status, NSDictionary *permissions);
FOUNDATION_EXPORT BOOL TGForumCanManageTopics(NSDictionary *status);
/// The forum header's "..." menu in official openMoreMenu order: Group Info,
/// Add Member, New Topic; Show/Hide General (ours, managers only) last.
/// A topic's notification settings with Mute or Unmute applied: everything
/// else kept as the record has it, the mute no longer following the chat.
FOUNDATION_EXPORT NSDictionary *TGTopicMuteSettings(NSDictionary *current, BOOL mute);
/// The topic is muted when its own mute_for runs, not the chat's default.
FOUNDATION_EXPORT BOOL TGTopicIsMuted(NSDictionary *settings);
FOUNDATION_EXPORT NSArray *TGForumMoreMenuTitles(BOOL canInvite, BOOL canCreateTopics,
		BOOL canManageTopics, BOOL generalHidden);

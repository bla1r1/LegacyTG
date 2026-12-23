//
// TGCommunityViewController.m
//
#import "TGCommunityViewController.h"
#import "TGUIFormat.h"
#import "TGLocalization.h"
#import "TGProfileStore.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGIcons.h"
#import "TGChatViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "TGMediaStore.h"
#import "TGGroupStore.h"
#import "TGProfileStore.h"
#import "TGMessageStore.h"
#import "TGPresent.h"

static const CGFloat kCommunityPhotoSide = 72.0f;
static const CGFloat kCommunityPhotoBar  = 92.0f;

@interface TGCommunityViewController ()
@property (nonatomic, assign) int64_t communityId;
@property (nonatomic, strong) NSMutableDictionary *community;
@property (nonatomic, strong) NSDictionary *fullInfo;
@property (nonatomic, strong) UIImageView *photoView;
@property (nonatomic, strong) UIImage *pickedPhoto;
@end

@implementation TGCommunityViewController

- (instancetype)initWithCommunity:(NSDictionary *)community {
	self = [super init];
	if (!self)
		return nil;
	_community = [community mutableCopy] ?: [NSMutableDictionary dictionary];
	_communityId = [community[@"id"] longLongValue];
	_community[@"id"] = @(_communityId);
	return self;
}

- (void)viewDidLoad {
	self.title = self.community[@"name"] ?: @"Community";
	[super viewDidLoad];
	self.pageKind = TGPageKindDetail;
	[self buildPhotoHeader];
	// A selector observer: the block form kept self alive for good, and
	// removeObserver:self in dealloc does not remove a block observer.
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(loadFullInfoFromNotification:) name:TGCommunitiesChangedNotification object:nil];
	[self loadFullInfo];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)loadFullInfoFromNotification:(NSNotification *)note {
	[self loadFullInfo];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self rebuild];
}

- (void)applyTheme {
	[super applyTheme];
	self.photoView.backgroundColor = [[TGTheme shared] cardBackgroundColour];
}

#pragma mark - data

- (void)buildPhotoHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0,
			self.tableView.bounds.size.width, kCommunityPhotoBar)];
	header.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	self.photoView = [[UIImageView alloc] initWithFrame:CGRectMake(
			TGCenteredOrigin(header.bounds.size.width, kCommunityPhotoSide),
			TGMetricPadMedium, kCommunityPhotoSide, kCommunityPhotoSide)];
	self.photoView.contentMode = UIViewContentModeScaleAspectFill;
	self.photoView.clipsToBounds = YES;
	self.photoView.layer.cornerRadius = TGMetricCornerMedium;
	self.photoView.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	[header addSubview:self.photoView];
	self.tableView.tableHeaderView = header;
	[self loadPhoto];
}

- (void)loadPhoto {
	if (self.pickedPhoto){
		self.photoView.image = self.pickedPhoto;
		return;
	}
	NSNumber *fileId = self.community[@"photoFileId"];
	if (![fileId isKindOfClass:NSNumber.class] || fileId.integerValue <= 0)
		fileId = self.fullInfo[@"photoFileId"];
	if (![fileId isKindOfClass:NSNumber.class] || fileId.integerValue <= 0){
		NSString *name = self.community[@"name"] ?: @"C";
		NSString *initial = [TGIcons initialsForTitle:name];
		self.photoView.image = [TGIcons avatarWithInitials:initial
													 size:kCommunityPhotoSide
												 colourId:0];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGMediaStore shared] downloadFile:fileId.integerValue completion:^(NSString *path){
		TGCommunityViewController *me = weakSelf;
		if (!me || !path.length)
			return;
		UIImage *image = [UIImage imageWithContentsOfFile:path];
		if (image)
			me.photoView.image = image;
	}];
}

- (void)loadFullInfo {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] communityFullInfo:self.communityId
							  completion:^(NSDictionary *info, NSString *error){
		TGCommunityViewController *me = weakSelf;
		if (!me)
			return;
		if (!info){
			if (error.length)
				[me toast:error];
			return;
		}
		me.fullInfo = info;
		[me loadPhoto];
		[me rebuild];
		[me resolveChatTitles];
	}];
}

- (void)resolveChatTitles {
	__weak typeof(self) weakSelf = self;
	NSArray *chats = self.fullInfo[@"chats"];
	for (NSDictionary *chat in chats) {
		int64_t chatId = [chat[@"chatId"] longLongValue];
		NSString *title = chat[@"title"];
		if (!title.length || [title hasPrefix:@"Chat -"]) {
			[[TGProfileStore shared] chatRecordForChat:chatId completion:^(NSDictionary *cObj){
				TGCommunityViewController *me = weakSelf;
				if (!me) return;
				NSString *resolved = cObj[@"title"];
				if (resolved.length && [chat isKindOfClass:NSMutableDictionary.class]) {
					((NSMutableDictionary *)chat)[@"title"] = resolved;
					[me rebuild];
				}
			}];
		}
	}
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSDictionary *info = self.fullInfo ?: [[TGProfileStore shared] cachedCommunityFullInfo:self.communityId];
	NSArray *chats = info[@"chats"] ?: @[];

	NSMutableArray *sections = [NSMutableArray array];

	NSMutableArray *overviewRows = [NSMutableArray array];
	NSString *commName = self.community[@"name"];
	if (commName.length && ![commName isEqualToString:@"Community"]) {
		[overviewRows addObject:TGFeatureRow(@"Name", commName, nil)];
	}
	[overviewRows addObject:TGFeatureRow(@"Chats", [NSString stringWithFormat:@"%lu", (unsigned long)chats.count], nil)];
	[sections addObject:TGFeatureSection(@"Community", nil, overviewRows)];

	NSMutableArray *chatRows = [NSMutableArray array];
	for (NSDictionary *chat in chats){
		int64_t chatId = [chat[@"chatId"] longLongValue];
		NSString *title = chat[@"title"];
		if (!title.length || [title hasPrefix:@"Chat -"]) {
			NSString *known = [[TGMessageStore shared] titleForChat:chatId];
			if (known.length) {
				title = known;
			}
		}
		NSString *detail = [chat[@"hidden"] boolValue] ? @"Hidden" : nil;
		NSString *displayTitle = title.length ? title : @"Chat";
		[chatRows addObject:TGFeatureOpenRow(displayTitle, detail, ^{
			if (weakSelf.navigationController)
				[weakSelf openChat:chatId title:displayTitle];
		})];
	}
	if (!chatRows.count){
		NSMutableDictionary *empty = TGFeatureRow(@"No Results", nil, nil);
		empty[TGFeatureRowKind] = TGFeatureKindPlain;
		[chatRows addObject:empty];
	}
	[sections addObject:TGFeatureSection(@"Chats", nil, chatRows)];

	NSMutableArray *manageRows = [NSMutableArray array];
	NSInteger adminCount = [info[@"administratorCount"] integerValue];
	NSInteger bannedCount = [info[@"bannedCount"] integerValue];
	NSInteger reqCount = [info[@"addChatRequestCount"] integerValue];
	[manageRows addObject:TGFeatureOpenRow(@"Administrators",
			adminCount ? [NSString stringWithFormat:@"%ld", (long)adminCount] : nil, ^{
		[weakSelf showAdministrators];
	})];
	[manageRows addObject:TGFeatureOpenRow(@"Banned Members",
			bannedCount ? [NSString stringWithFormat:@"%ld", (long)bannedCount] : nil, ^{
		[weakSelf showBannedMembers];
	})];
	[manageRows addObject:TGFeatureOpenRow(@"Add Chat Requests",
			reqCount ? [NSString stringWithFormat:@"%ld", (long)reqCount] : nil, ^{
		[weakSelf showAddChatRequests];
	})];
	[manageRows addObject:TGFeatureOpenRow(@"Add Chat", nil, ^{
		[weakSelf showSuitableChats];
	})];
	[manageRows addObject:TGFeatureRow(@"Member Chats", nil, ^{
		[weakSelf askMemberChats];
	})];
	BOOL collapsed = [self.community[@"areChatsCollapsed"] boolValue];
	[manageRows addObject:TGFeatureRow(collapsed ? @"Expand Chats" : @"Collapse Chats", nil, ^{
		[[TGGroupStore shared] setCommunity:weakSelf.communityId chatsCollapsed:!collapsed
								 completion:^(BOOL ok, NSString *error){
			if (!ok){ [weakSelf toast:error ?: @"An error occurred."]; return; }
			weakSelf.community[@"areChatsCollapsed"] = @(!collapsed);
			[weakSelf rebuild];
		}];
	})];
	[manageRows addObject:TGFeatureRow(@"Notifications", nil, ^{
		[weakSelf chooseNotifications];
	})];
	[sections addObject:TGFeatureSection(@"Manage", nil, manageRows)];

	self.sections = sections;
	[self reloadRows];
}

#pragma mark - actions

- (void)renameCommunity {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Community Name"
					message:nil
				placeholder:@"Name"
					   text:self.community[@"name"]
					 action:@"Save"
					 inView:self.view
				   onSubmit:^(NSString *name){
		[[TGGroupStore shared] setCommunityName:weakSelf.communityId name:name
								 completion:^(BOOL ok, NSString *error){
			if (!ok){
				[weakSelf toast:error ?: @"An error occurred."];
				return;
			}
			weakSelf.community[@"name"] = name;
			weakSelf.title = name;
			[weakSelf rebuild];
		}];
	}];
}

- (void)choosePermissions {
	__weak typeof(self) weakSelf = self;
	BOOL current = [self.community[@"canEditChatList"] boolValue];
	NSArray *titles = @[@"Edit Chat List",
						@"Only Admins"];
	[TGAlertSheet showChoices:titles
						title:@"Permissions"
					  message:nil
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		BOOL allowed = (index == 0);
		if (allowed == current)
			return;
		[[TGGroupStore shared] setCommunityPermissions:weakSelf.communityId
									 canEditChatList:allowed
										 completion:^(BOOL ok, NSString *error){
			if (!ok){
				[weakSelf toast:error ?: @"An error occurred."];
				return;
			}
			weakSelf.community[@"canEditChatList"] = @(allowed);
			[weakSelf rebuild];
		}];
	}];
}

- (void)pickPhoto {
	__weak typeof(self) weakSelf = self;
	[TGPresent pickMediaFrom:self source:TGMediaSourceLibrary videos:NO sourceView:nil
					  onPick:^(NSDictionary *info){ [weakSelf didPickMedia:info]; }];
}

/// What the library handed back, once the picker has gone.
- (void)didPickMedia:(NSDictionary *)info {
	UIImage *image = info[UIImagePickerControllerEditedImage] ?:
			info[UIImagePickerControllerOriginalImage];
	if (!image)
		return;
	UIImage *scaled = [TGIcons decodedImage:image
								fittingSize:CGSizeMake(TGMetricUploadPhotoSide,
													   TGMetricUploadPhotoSide)
									   fill:NO scale:TGMetricScaleFull];
	NSString *path = [NSTemporaryDirectory()
			stringByAppendingPathComponent:@"community-photo.jpg"];
	if (![UIImageJPEGRepresentation(scaled, TGCompressionQualityStandard)
			writeToFile:path atomically:YES]){
		[self toast:@"An error occurred."];
		return;
	}
	self.pickedPhoto = scaled;
	[self loadPhoto];
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] setCommunityPhoto:self.communityId path:path
							  completion:^(BOOL ok, NSString *error){
		if (!ok){
			[weakSelf toast:error ?: @"An error occurred."];
			return;
		}
		[weakSelf loadFullInfo];
	}];
}

- (void)confirmDelete {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:@"Delete Community"
							  title:@"Delete Community"
						action:@"Delete"
				   destructive:YES
						inView:self.view
					 onConfirm:^{
		[[TGGroupStore shared] deleteCommunity:weakSelf.communityId
								completion:^(BOOL ok, NSString *error){
			if (!ok){
				[weakSelf toast:error ?: @"An error occurred."];
				return;
			}
			[weakSelf.navigationController popViewControllerAnimated:YES];
		}];
	}];
}

- (void)openChat:(int64_t)chatId title:(NSString *)title {
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = title;
	chat.isGroup = YES;
	chat.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:chat animated:YES];
}

- (void)showAdministrators {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] communityAdministrators:self.communityId
										completion:^(NSArray *admins, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		NSMutableArray *titles = [NSMutableArray array];
		for (NSDictionary *a in admins)
			[titles addObject:[NSString stringWithFormat:@"User %@%@",
					a[@"user_id"] ?: @0, ([a[@"is_owner"] boolValue] ? @" (Owner)" : @"")]];
		[titles addObject:@"Set Admin Rights..."];
		[TGPresent showList:titles title:@"Administrators" destructiveIndex:-1
					   from:weakSelf onPick:^(NSInteger idx){
			if (idx == (NSInteger)admins.count){
				[TGAlertSheet showInput:@"Promote User ID" message:nil placeholder:@"User ID"
								   text:nil action:@"Promote" inView:weakSelf.view
							   onSubmit:^(NSString *val){
					int64_t uid = [val longLongValue];
					if (!uid) return;
					[[TGGroupStore shared] setCommunity:weakSelf.communityId userId:uid
											adminRights:@{@"can_manage_community" : @YES,
														  @"can_change_info" : @YES,
														  @"can_edit_chat_list" : @YES,
														  @"can_ban_members" : @YES}
											 completion:^(BOOL ok, NSString *err){
						[weakSelf toast:ok ? @"Updated." : (err ?: @"An error occurred.")];
					}];
				}];
			}
		}];
	}];
}

/// "Ann · Dec 3, 2026 · Restricted by Bob": who is out, since when and by whom.
- (NSString *)bannedLineFor:(NSDictionary *)member {
	TGMessageStore *store = [TGMessageStore shared];
	int64_t userId = [member[@"member_id"][@"user_id"] longLongValue], by = [member[@"banned_by_user_id"] longLongValue];
	NSString *name = userId ? [store nameForUserId:userId] : [store titleForChat:[member[@"member_id"][@"chat_id"] longLongValue]];
	NSMutableArray *parts = [NSMutableArray arrayWithObject:name.length ? name : TGLocalized(@"Someone")];
	if ([member[@"ban_date"] doubleValue] > 0)
		[parts addObject:TGAppDate([member[@"ban_date"] doubleValue], NSDateFormatterMediumStyle, NSDateFormatterNoStyle)];
	NSString *admin = by ? [store nameForUserId:by] : nil;
	if (admin.length)
		[parts addObject:TGLocalizedFormat(@"Restricted by %@", admin)];
	return [parts componentsJoinedByString:@" · "];
}

/// The chat somebody wants in the community, and who that is.
- (NSString *)requestLineFor:(NSDictionary *)request {
	TGMessageStore *store = [TGMessageStore shared];
	NSString *title = [store titleForChat:[request[@"chat_id"] longLongValue]];
	NSString *who = [store nameForUserId:[request[@"sender_user_id"] longLongValue]];
	return [NSString stringWithFormat:@"%@ · %@", title.length ? title : TGLocalized(@"Chat"),
			who.length ? who : TGLocalized(@"Someone")];
}

- (void)showBannedMembers {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] communityBannedMembers:self.communityId query:@"" offset:0 limit:50
									   completion:^(NSArray *members, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		NSMutableArray *titles = [NSMutableArray array];
		for (NSDictionary *m in members)
			[titles addObject:[self bannedLineFor:m]];
		[titles addObject:@"Ban User ID..."];
		[TGPresent showList:titles title:@"Banned Members" destructiveIndex:-1
					   from:weakSelf onPick:^(NSInteger idx){
			if (idx < (NSInteger)members.count){
				int64_t uid = [members[idx][@"member_id"][@"user_id"] longLongValue];
				if (!uid) return;
				[[TGGroupStore shared] setCommunity:weakSelf.communityId userId:uid banned:NO
										 completion:^(BOOL ok, NSString *err){
					[weakSelf toast:ok ? @"Unbanned." : (err ?: @"An error occurred.")];
				}];
			} else {
				[TGAlertSheet showInput:@"Ban User ID" message:nil placeholder:@"User ID"
								   text:nil action:@"Ban" inView:weakSelf.view
							   onSubmit:^(NSString *val){
					int64_t uid = [val longLongValue];
					if (!uid) return;
					[[TGGroupStore shared] setCommunity:weakSelf.communityId userId:uid banned:YES
											 completion:^(BOOL ok, NSString *err){
						[weakSelf toast:ok ? @"Banned." : (err ?: @"An error occurred.")];
					}];
				}];
			}
		}];
	}];
}

- (void)showAddChatRequests {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] communityAddChatRequests:self.communityId offset:@"" limit:50
										 completion:^(NSArray *requests, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		if (!requests.count){ [weakSelf toast:@"No pending requests."]; return; }
		NSMutableArray *titles = [NSMutableArray array];
		for (NSDictionary *r in requests)
			[titles addObject:[self requestLineFor:r]];
		[titles addObject:@"Approve All"];
		[titles addObject:@"Decline All"];
		[TGPresent showList:titles title:@"Add Chat Requests" destructiveIndex:(NSInteger)titles.count - 1
					   from:weakSelf onPick:^(NSInteger idx){
			if (idx < (NSInteger)requests.count){
				int64_t cid = [requests[idx][@"chat_id"] longLongValue];
				[[TGGroupStore shared] processCommunityAddChatRequest:weakSelf.communityId
															   chatId:cid approve:YES
														   completion:^(BOOL ok, NSString *err){
					[weakSelf toast:ok ? @"Approved." : (err ?: @"An error occurred.")];
					if (ok) [weakSelf loadFullInfo];
				}];
			} else {
				BOOL approve = (idx == (NSInteger)requests.count);
				[[TGGroupStore shared] processCommunityAddChatRequests:weakSelf.communityId
															   approve:approve
															completion:^(BOOL ok, NSString *err){
					[weakSelf toast:ok ? (approve ? @"Approved all." : @"Declined all.") : (err ?: @"An error occurred.")];
					if (ok) [weakSelf loadFullInfo];
				}];
			}
		}];
	}];
}

- (void)showSuitableChats {
	__weak typeof(self) weakSelf = self;
	[[TGGroupStore shared] suitableCommunityChatsWithCompletion:^(NSArray *chatIds, NSString *error){
		if (error){ [weakSelf toast:error]; return; }
		if (!chatIds.count){ [weakSelf toast:@"No suitable chats."]; return; }
		NSMutableArray *titles = [NSMutableArray array];
		for (NSNumber *cid in chatIds){
			NSString *t = [[TGMessageStore shared] titleForChat:cid.longLongValue];
			[titles addObject:t.length ? t : [NSString stringWithFormat:@"Chat %@", cid]];
		}
		[TGPresent showList:titles title:@"Add Chat" destructiveIndex:-1
					   from:weakSelf onPick:^(NSInteger idx){
			if (idx < 0 || idx >= (NSInteger)chatIds.count) return;
			[[TGGroupStore shared] addChat:[chatIds[idx] longLongValue]
							   toCommunity:weakSelf.communityId hidden:NO
								completion:^(BOOL ok, NSString *err){
				[weakSelf toast:ok ? @"Chat added." : (err ?: @"An error occurred.")];
				if (ok) [weakSelf loadFullInfo];
			}];
		}];
	}];
}

- (void)askMemberChats {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Member User ID" message:nil placeholder:@"User ID"
					   text:nil action:@"View" inView:self.view onSubmit:^(NSString *val){
		int64_t uid = [val longLongValue];
		if (!uid) return;
		[[TGGroupStore shared] communityMemberChats:weakSelf.communityId userId:uid
										 completion:^(NSArray *chatIds, NSString *error){
			if (error){ [weakSelf toast:error]; return; }
			[weakSelf toast:[NSString stringWithFormat:@"%lu chats", (unsigned long)chatIds.count]];
		}];
	}];
}

- (void)chooseNotifications {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[@"Unmute", @"Mute"] title:@"Notifications" message:nil
			 destructiveIndex:-1 inView:self.view onChoice:^(NSInteger idx){
		[[TGGroupStore shared] setCommunity:weakSelf.communityId muted:(idx == 1)
								 completion:^(BOOL ok, NSString *err){
			[weakSelf toast:ok ? @"Saved." : (err ?: @"An error occurred.")];
		}];
	}];
}

@end

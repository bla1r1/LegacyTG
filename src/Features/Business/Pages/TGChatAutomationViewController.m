#import "TGChatAutomationViewController.h"
#import "TGPerformLater.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGChatAutomation.h"
#import "TGGroupLogic.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGProfileStore.h"
#import "TGProfileLogic.h"
#import "TGProfileSupport.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGUserPickerViewController.h"

@interface TGChatAutomationViewController ()
@property (nonatomic, strong) NSDictionary *bot;      // a businessConnectedBot
@property (nonatomic, strong) NSDictionary *saved;    // what Telegram has; nil without a bot
@property (nonatomic, strong) NSDictionary *user;     // the connected bot
@property (nonatomic, strong) NSDictionary *found;    // the one the field names
@property (nonatomic, copy) NSString *typed;
@property (nonatomic, copy) NSString *status;
@property (nonatomic, strong) NSMutableSet *unfolded; // titles of the open sections of rights
@end

@implementation TGChatAutomationViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = TGLocalized(@"Chat Automation");
	self.bot = TGAutomationDefault();
	self.typed = @"";
	self.unfolded = [NSMutableSet set];
	[self applyTheme];
	[self rebuild];
	[self load];
}

- (void)dealloc {
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (void)load {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] request:@{@"@type" : @"getBusinessConnectedBot"} completion:^(NSDictionary *answer){
		NSDictionary *bot = [answer[@"bot"] isKindOfClass:NSDictionary.class] ? answer[@"bot"] : nil;
		if (![bot[@"bot_user_id"] longLongValue])
			return;
		weakSelf.bot = weakSelf.saved = bot;
		[[TGProfileStore shared] request:@{@"@type" : @"getUser", @"user_id" : bot[@"bot_user_id"]}
							  completion:^(NSDictionary *user){
			weakSelf.user = user;
			[weakSelf rebuild];
		}];
	}];
}

#pragma mark - rows

- (NSMutableDictionary *)rowForUser:(NSDictionary *)user tap:(void (^)(void))tap {
	NSMutableDictionary *row = TGPeerRow(user[@"id"] ?: @0, TGProfileUserName(user),
			[@"@" stringByAppendingString:TGFirstUsername(user) ?: @""], tap);
	row[TGRowAvatarUser] = @YES;
	return row;
}

- (NSDictionary *)botSection {
	__weak typeof(self) weakSelf = self;
	NSString *footer = @"Enter the username or URL of the Telegram bot that you want to automatically process your chats.";
	if (self.user)
		return TGSection(nil, footer, @[[self rowForUser:self.user tap:nil],
				TGRedRow(@"Remove", ^{ [weakSelf removeBot]; })]);
	NSMutableDictionary *field = TGFieldRow(@"Bot Username", self.typed, ^(NSString *text){
		[weakSelf typedName:text];
	});
	field[TGRowFieldIdentifier] = @"bot";
	field[TGRowFieldAutocapitalization] = @(UITextAutocapitalizationTypeNone);
	field[TGRowFieldAutocorrection] = @(UITextAutocorrectionTypeNo);
	field[TGRowFieldKeyboard] = @(UIKeyboardTypeURL);
	field[TGRowFieldReturn] = ^{ [weakSelf.view endEditing:YES]; };
	NSMutableArray *rows = [NSMutableArray arrayWithObject:field];
	if (self.found){
		NSMutableDictionary *row = [self rowForUser:self.found tap:^{ [weakSelf addFound]; }];
		row[TGRowAccessory] = TGLocalized(@"Add");
		[rows addObject:row];
	} else if (self.status.length){
		[rows addObject:TGRow(TGKindNote, self.status)];
	}
	return TGSection(nil, footer, rows);
}

- (NSArray *)recipientSections {
	__weak typeof(self) weakSelf = self;
	NSDictionary *recipients = self.bot[@"recipients"];
	BOOL exclude = [recipients[@"exclude_selected"] boolValue];
	NSDictionary *who = TGSection(@"CHATS ACCESSIBLE FOR THE BOT", nil, @[
		TGCheckRow(@"All 1-to-1 Chats Except...", nil, exclude, ^{
			if (!exclude)
				[weakSelf change:TGAutomationWithExclude(weakSelf.bot, YES)];
		}),
		TGCheckRow(@"Only Selected Chats", nil, !exclude, ^{
			if (exclude)
				[weakSelf change:TGAutomationWithExclude(weakSelf.bot, NO)];
		}),
	]);
	NSMutableArray *rows = [NSMutableArray array];
	for (NSArray *kind in @[@[@"select_existing_chats", @"Existing Chats"], @[@"select_new_chats", @"New Chats"],
							@[@"select_contacts", @"Contacts"], @[@"select_non_contacts", @"Non-Contacts"]])
		[rows addObject:TGSwitchRow(kind[1], [recipients[kind[0]] boolValue], ^(BOOL on){
			[weakSelf change:TGAutomationChanged(weakSelf.bot, @"recipients", kind[0], @(on))];
		})];
	NSUInteger chosen = [recipients[@"chat_ids"] count];
	NSString *title = exclude ? @"Excluded Chats" : @"Included Chats";
	NSMutableDictionary *people = [TGOpenRow(title, chosen
			? [NSString stringWithFormat:@"%lu", (unsigned long)chosen] : TGLocalized(@"Add"),
			^{ [weakSelf pickPeople:title]; }) mutableCopy];
	people[TGRowRawDetail] = @YES;
	[rows addObject:people];
	return @[who, TGSection(exclude ? @"EXCLUDED CHATS" : @"INCLUDED CHATS", TGStripBoldMarkers(TGLocalized(exclude
			? @"Select chats or entire chat categories which the bot **WILL NOT** have access to."
			: @"Select chats or entire chat categories which the bot **WILL** have access to.")), rows)];
}

- (NSDictionary *)rightsSection {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *section in TGAutomationRights()){
		NSArray *rights = section[@"rows"];
		NSString *title = section[@"title"];
		BOOL open = rights.count == 1 || [self.unfolded containsObject:title];
		if (rights.count > 1)
			[rows addObject:TGTapRow(title, [NSString stringWithFormat:@"%ld/%lu",
					(long)TGAutomationRightsOn(self.bot, rights), (unsigned long)rights.count], ^{
				if (open)
					[weakSelf.unfolded removeObject:title];
				else
					[weakSelf.unfolded addObject:title];
				[weakSelf rebuild];
			})];
		for (NSArray *right in open ? rights : @[])
			[rows addObject:TGSwitchRow(right[1], [self.bot[@"rights"][right[0]] boolValue], ^(BOOL on){
				[weakSelf setRight:right[0] on:on];
			})];
	}
	return TGSection(@"BOT PERMISSIONS",
			@"The bot can only reply on your behalf in chats that were active during the last 24h.", rows);
}

- (void)rebuild {
	NSMutableArray *sections = [NSMutableArray arrayWithObject:[self botSection]];
	[sections addObjectsFromArray:[self recipientSections]];
	[sections addObject:[self rightsSection]];
	self.sections = sections;
	[self reloadRows];
}

#pragma mark - finding the bot

/// One request a pause in typing, not one a keystroke.
- (void)typedName:(NSString *)text {
	self.typed = text ?: @"";
	[self showFound:nil status:nil];
	if (TGUsernameFromText(self.typed))
		TGPerformLater(self, @selector(search), 0.5, nil);
	else
		[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(search) object:nil];
}

- (void)search {
	NSString *name = TGUsernameFromText(self.typed);
	__weak typeof(self) weakSelf = self;
	void (^answer)(NSDictionary *, NSString *) = ^(NSDictionary *user, NSString *status){
		if ([TGUsernameFromText(weakSelf.typed) isEqualToString:name])
			[weakSelf showFound:user status:status];
	};
	[[TGProfileStore shared] request:@{@"@type" : @"searchPublicChat", @"username" : name}
						  completion:^(NSDictionary *chat){
		NSNumber *userId = [chat[@"type"] isKindOfClass:NSDictionary.class] ? chat[@"type"][@"user_id"] : nil;
		if (!userId){
			answer(nil, TGLocalized(@"Chatbot not found"));
			return;
		}
		[[TGProfileStore shared] request:@{@"@type" : @"getUser", @"user_id" : userId}
							  completion:^(NSDictionary *user){
			NSDictionary *type = user[@"type"];
			if (![type[@"@type"] isEqualToString:@"userTypeBot"])
				answer(nil, TGLocalized(@"Chatbot not found"));
			else if (![type[@"can_connect_to_business"] boolValue])
				answer(nil, TGLocalized(@"This bot doesn't support Telegram Business yet."));
			else
				answer(user, nil);
		}];
	}];
}

/// The row under the field comes and goes on its own: a whole reload would take
/// the keyboard from the field.
- (void)showFound:(NSDictionary *)user status:(NSString *)status {
	BOOL had = self.found || self.status.length;
	self.found = user;
	self.status = status;
	BOOL has = user || status.length;
	if (!had && !has)
		return;
	NSMutableArray *sections = [self.sections mutableCopy];
	sections[0] = [self botSection];
	NSArray *row = @[[NSIndexPath indexPathForRow:1 inSection:0]];
	self.sections = sections;
	[self.tableView beginUpdates];
	if (had)
		[self.tableView deleteRowsAtIndexPaths:row withRowAnimation:UITableViewRowAnimationNone];
	if (has)
		[self.tableView insertRowsAtIndexPaths:row withRowAnimation:UITableViewRowAnimationNone];
	[self.tableView endUpdates];
}

- (void)addFound {
	NSDictionary *user = self.found;
	[self.view endEditing:YES];
	self.user = user;
	self.found = nil;
	self.typed = @"";
	[self clearStoredFieldText];
	__weak typeof(self) weakSelf = self;
	[self change:TGAutomationChanged(self.bot, nil, @"bot_user_id", user[@"id"]) done:^{
		[TGSnackbar showInView:weakSelf.view text:TGLocalizedFormat(@"%@ now manages your account.",
				TGProfileUserName(user)) seconds:3 onCommit:nil];
	}];
}

- (void)removeBot {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] request:@{@"@type" : @"deleteBusinessConnectedBot",
			@"bot_user_id" : self.bot[@"bot_user_id"] ?: @0} completion:^(NSDictionary *answer){
		TGChatAutomationViewController *me = weakSelf;
		if ([answer[@"@type"] isEqualToString:@"error"]){
			[TGAlertSheet showMessage:answer[@"message"] title:nil inView:me.view];
			return;
		}
		me.saved = me.user = nil;
		me.bot = TGAutomationChanged(me.bot, nil, @"bot_user_id", @0);
		[me rebuild];
	}];
}

#pragma mark - changing it

- (void)setRight:(NSString *)right on:(BOOL)on {
	NSDictionary *next = TGAutomationChanged(self.bot, @"rights", right, @(on));
	NSString *warning = on && self.user ? TGAutomationWarning(right) : nil;
	if (!warning){
		[self change:next];
		return;
	}
	[self rebuild];   // the switch waits for the answer
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGStripBoldMarkers(TGLocalizedFormat(warning, [@"@" stringByAppendingString:
			TGFirstUsername(self.user) ?: @""])) title:@"Warning" action:@"Proceed" destructive:NO
					   inView:self.view onConfirm:^{ [weakSelf change:next]; }];
}

- (void)pickPeople:(NSString *)title {
	TGUserPickerViewController *picker = [[TGUserPickerViewController alloc]
			initWithSelectedUserIds:[NSSet setWithArray:self.bot[@"recipients"][@"chat_ids"] ?: @[]]
							  title:title];
	__weak typeof(self) weakSelf = self;
	// A private chat's id is the person's.
	picker.onDone = ^(NSSet *chosen){
		[weakSelf change:TGAutomationChanged(weakSelf.bot, @"recipients", @"chat_ids", chosen.allObjects)];
	};
	[TGPresent openController:picker from:self];
}

- (void)change:(NSDictionary *)bot {
	[self change:bot done:nil];
}

/// Saved as it is changed; before there is a bot it is only kept here.
- (void)change:(NSDictionary *)bot done:(void (^)(void))done {
	self.bot = bot;
	[self rebuild];
	if (!self.user)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] request:@{@"@type" : @"setBusinessConnectedBot", @"bot" : bot}
						  completion:^(NSDictionary *answer){
		TGChatAutomationViewController *me = weakSelf;
		if (![answer[@"@type"] isEqualToString:@"error"]){
			me.saved = bot;
			if (done)
				done();
			return;
		}
		if (me.saved){
			me.bot = me.saved;
		} else {
			me.user = nil;
			me.bot = TGAutomationChanged(bot, nil, @"bot_user_id", @0);
		}
		[me rebuild];
		[TGAlertSheet showMessage:answer[@"message"] title:nil inView:me.view];
	}];
}

@end

// vim:ft=objc

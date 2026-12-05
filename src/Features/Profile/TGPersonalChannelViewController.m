#import "TGPersonalChannelViewController.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGProfileStore.h"
#import "TGRows.h"

@interface TGPersonalChannelViewController ()
@property (nonatomic, strong) NSArray *chats;
@property (nonatomic, assign) int64_t current;
@property (nonatomic, assign) BOOL busy;
@end

@implementation TGPersonalChannelViewController

- (instancetype)initWithChats:(NSArray *)chats current:(int64_t)current {
	if ((self = [super initWithPageKind:TGPageKindPicker])){
		_chats = chats;
		_current = current;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Channel");
	[self applyTheme];
	__weak typeof(self) weakSelf = self;
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *chat in self.chats){
		int64_t chatId = [chat[@"id"] longLongValue];
		NSMutableDictionary *row = TGPeerRow(chat[@"id"], chat[@"title"] ?: [[TGProfileStore shared]
				titleForChat:chatId], nil, ^{ [weakSelf choose:chatId]; });
		if (chatId == self.current)
			row[TGRowAccessory] = TGRowAccessoryCheck;
		[rows addObject:row];
	}
	NSMutableArray *sections = [NSMutableArray array];
	if (self.current)
		[sections addObject:TGSection(nil, nil, @[TGRedRow(@"Hide Channel", ^{ [weakSelf choose:0]; })])];
	[sections addObject:TGSection(nil, nil, rows)];
	self.sections = sections;
	[self reloadRows];
}

- (void)choose:(int64_t)chatId {
	if (self.busy)
		return;
	if (chatId == self.current){
		[self.navigationController popViewControllerAnimated:YES];
		return;
	}
	self.busy = YES;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] setPersonalChat:chatId completion:^(BOOL ok){
		TGPersonalChannelViewController *me = weakSelf;
		me.busy = NO;
		if (!ok){
			[TGAlertSheet showMessage:@"An error occurred." title:nil inView:me.view];
			return;
		}
		[me.navigationController popViewControllerAnimated:YES];
		if (me.onChanged)
			me.onChanged(chatId);
	}];
}

@end

// vim:ft=objc

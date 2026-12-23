#import "TGStarTransactionViewController.h"
#import "TGStarTransaction.h"
#import "TGChatViewController.h"
#import "TGProfileViewController.h"
#import "TGMessageStore.h"
#import "TGUIFormat.h"
#import "TGRows.h"
#import "TGSnackbar.h"
#import "TGLocalization.h"

@interface TGStarTransactionViewController ()
@property (nonatomic, strong) NSDictionary *transaction;
@end

@implementation TGStarTransactionViewController

- (instancetype)initWithTransaction:(NSDictionary *)transaction {
	if ((self = [super initWithPageKind:TGPageKindDetail]))
		_transaction = transaction;
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	NSDictionary *page = TGStarTransactionPage(self.transaction);
	self.title = page[@"title"];
	__weak typeof(self) weakSelf = self;
	long long stars = [page[@"starCount"] longLongValue];
	NSString *amount = [NSString stringWithFormat:@"%@%@", stars < 0 ? @"-" : @"+",
			TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%lld", llabs(stars)],
					(NSInteger)llabs(stars))];
	NSString *text = [page[@"text"] stringByReplacingOccurrencesOfString:@"**" withString:@""];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSDictionary *line in page[@"table"]) {
		NSDictionary *sender = line[@"sender"];
		int64_t userId = [sender[@"user_id"] longLongValue], chatId = [sender[@"chat_id"] longLongValue];
		if (sender) {
			NSString *name = userId ? [[TGMessageStore shared] nameForUserId:userId]
					: [[TGMessageStore shared] titleForChat:chatId];
			[rows addObject:TGTapRow(line[@"title"], name.length ? name : TGLocalized(@"Deleted Account"), ^{
				[weakSelf openUser:userId chat:chatId];
			})];
		} else if ([line[@"messageId"] longLongValue]) {
			int64_t source = [line[@"chatId"] longLongValue];
			NSString *title = line[@"value"] ?: [[TGMessageStore shared] titleForChat:source];
			[rows addObject:TGTapRow(line[@"title"], title, ^{
				[weakSelf openChat:source message:[line[@"messageId"] longLongValue]];
			})];
		} else {
			[rows addObject:TGTapRow(line[@"title"], line[@"value"], nil)];
		}
	}
	NSString *ident = self.transaction[@"id"];
	if (ident.length)
		[rows addObject:TGSubtitleRow(TGLocalized(@"Transaction ID"), ident, ^{
			[UIPasteboard generalPasteboard].string = ident;
			[TGSnackbar showInView:weakSelf.view text:TGLocalized(@"Transaction ID copied to clipboard.")
						   seconds:2 onCommit:nil];
		})];
	[rows addObject:TGTapRow(TGLocalized(@"Date"), TGAppDate([self.transaction[@"date"] doubleValue],
			NSDateFormatterMediumStyle, NSDateFormatterShortStyle), nil)];
	self.sections = @[TGSection(nil, nil, @[TGPageHeaderRow(nil, amount, text)]), TGSection(nil, nil, rows)];
	[self reloadRows];
}

- (void)openUser:(int64_t)userId chat:(int64_t)chatId {
	NSString *name = userId ? [[TGMessageStore shared] nameForUserId:userId] : [[TGMessageStore shared] titleForChat:chatId];
	TGProfileViewController *profile = [[TGProfileViewController alloc]
			initWithChatId:userId ?: chatId userId:userId title:name ?: @""];
	profile.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:profile animated:YES];
}

- (void)openChat:(int64_t)chatId message:(int64_t)messageId {
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = [[TGMessageStore shared] titleForChat:chatId] ?: @"";
	chat.initialMessageId = messageId;
	chat.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:chat animated:YES];
}

@end

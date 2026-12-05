#import "TGReportViewController.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGRows.h"
#import "TGSnackbar.h"

/// Official's characterLimit for the comment.
static const NSInteger kReportCommentLimit = 140;

@interface TGReportViewController ()
@property (nonatomic, copy) TGReportSend send;
@property (nonatomic, copy) void (^selectMessages)(NSString *title, NSString *optionId);
/// The screen the report was opened from; it says thank you at the end.
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic, copy) NSString *comment;
@property (nonatomic, assign) BOOL sending;
@end

@implementation TGReportViewController

+ (void)reportWithTitle:(NSString *)title
			   optionId:(NSString *)optionId
				   send:(TGReportSend)send
		 selectMessages:(void (^)(NSString *, NSString *))selectMessages
				   from:(UIViewController *)host {
	__weak UIViewController *weakHost = host;
	send(optionId ?: @"", @"", ^(NSDictionary *step, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			UIViewController *from = weakHost;
			if (!from)
				return;
			TGReportViewController *page = [self pageForStep:step title:title
					send:send selectMessages:selectMessages host:from];
			if (page)
				[TGPresent presentModal:page kind:TGModalInfo from:from];
			else
				[self finishStep:step error:error title:title optionId:optionId
						selectMessages:selectMessages host:from];
		});
	});
}

/// The screen a step needs, or nil when the conversation is over.
+ (instancetype)pageForStep:(NSDictionary *)step title:(NSString *)title send:(TGReportSend)send
			 selectMessages:(void (^)(NSString *, NSString *))selectMessages
					   host:(UIViewController *)host {
	BOOL comment = [step[@"state"] isEqualToString:@"text"];
	if (!comment && ![step[@"state"] isEqualToString:@"options"])
		return nil;
	TGPageTemplate *template = [TGPageTemplate templateWithKind:
			comment ? TGPageKindForm : TGPageKindSettings];
	template.barActionTitle = nil;
	if (comment)
		template.bottomActionTitle = @"Send Report";
	TGReportViewController *page = [[self alloc] initWithTemplate:template];
	page.title = title;
	page.send = send;
	page.selectMessages = selectMessages;
	page.host = host;
	if (comment)
		[page showCommentForOption:step[@"optionId"] optional:[step[@"optional"] boolValue]];
	else
		[page showOptions:step[@"options"] header:step[@"title"]];
	return page;
}

+ (void)finishStep:(NSDictionary *)step error:(NSString *)error title:(NSString *)title
		  optionId:(NSString *)optionId
	selectMessages:(void (^)(NSString *, NSString *))selectMessages host:(UIViewController *)host {
	NSString *state = step[@"state"];
	if ([state isEqualToString:@"ok"])
		[TGSnackbar showInView:host.view
						  text:TGLocalized(@"Telegram moderators will study your report. Thank you!")
					   seconds:3 onCommit:nil];
	else if ([state isEqualToString:@"messages"] && selectMessages)
		selectMessages(title, optionId ?: @"");
	else
		[TGAlertSheet showMessage:error.length ? error : TGLocalized(@"An error occurred.")
							title:nil inView:host.view];
}

- (void)showOptions:(NSArray *)options header:(NSString *)header {
	NSMutableArray *rows = [NSMutableArray array];
	__weak typeof(self) weakSelf = self;
	for (NSDictionary *option in options){
		NSMutableDictionary *row = [TGOpenRow(option[@"text"], nil, ^{
			[weakSelf sendOption:option[@"id"] title:option[@"text"] text:@""];
		}) mutableCopy];
		row[TGRowRawTitle] = @YES;   // the server already translated it
		[rows addObject:row];
	}
	self.sections = @[TGSection(header, nil, rows)];
}

- (void)showCommentForOption:(NSString *)optionId optional:(BOOL)optional {
	__weak typeof(self) weakSelf = self;
	self.bottomActionEnabled = optional;
	NSMutableDictionary *field = TGMultilineFieldRow(
			optional ? TGLocalized(@"Add Comment (Optional)") : TGLocalized(@"Add Comment"), @"",
			^(NSString *text){
		weakSelf.comment = text;
		weakSelf.bottomActionEnabled = optional || text.length > 0;
	});
	field[TGRowFieldMaxLength] = @(kReportCommentLimit);
	self.sections = @[TGSection(nil, TGLocalized(
			@"Please help us by telling what is wrong with the message you have selected."),
			@[field])];
	self.onBottomAction = ^{
		[weakSelf sendOption:optionId title:weakSelf.title text:weakSelf.comment ?: @""];
	};
}

- (void)sendOption:(NSString *)optionId title:(NSString *)title text:(NSString *)text {
	if (self.sending)
		return;
	self.sending = YES;
	__weak typeof(self) weakSelf = self;
	self.send(optionId, text, ^(NSDictionary *step, NSString *error){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGReportViewController *me = weakSelf;
			if (!me)
				return;
			me.sending = NO;
			TGReportViewController *next = [TGReportViewController pageForStep:step title:title
					send:me.send selectMessages:me.selectMessages host:me.host];
			if (next){
				[me.navigationController pushViewController:next animated:YES];
				return;
			}
			if (!step){
				[TGReportViewController finishStep:nil error:error title:title optionId:optionId
						selectMessages:nil host:me];
				return;
			}
			UIViewController *host = me.host;
			void (^select)(NSString *, NSString *) = me.selectMessages;
			[TGPresent dismissModal:me];
			// iOS 6 drops a push made while the sheet is still going down.
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
					dispatch_get_main_queue(), ^{
				if (host)
					[TGReportViewController finishStep:step error:nil title:title optionId:optionId
							selectMessages:select host:host];
			});
		});
	});
}

@end

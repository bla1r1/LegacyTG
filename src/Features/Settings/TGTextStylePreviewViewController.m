#import "TGTextStylePreviewViewController.h"
#import "TGTextStylesStore.h"
#import "TGRows.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGLocalization.h"

@interface TGTextStylePreviewViewController ()
@property (nonatomic, strong) NSDictionary *style;
@property (nonatomic, strong) NSDictionary *example;
@property (nonatomic, assign) NSInteger number;
@end

@implementation TGTextStylePreviewViewController

- (instancetype)initWithStyle:(NSDictionary *)style {
	if ((self = [super initWithPageKind:TGPageKindDetail]))
		_style = style;
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = [self.style[@"title"] length] ? self.style[@"title"] : self.style[@"name"];
	[self rebuild];
	[self loadExample:0];
}

/// Telegram numbers the examples from 0 and answers 404 past the last one.
- (void)loadExample:(NSInteger)number {
	__weak typeof(self) weakSelf = self;
	[[TGTextStylesStore shared] textCompositionStyleExampleNamed:self.style[@"name"] number:number
			completion:^(NSDictionary *example, NSString *error) {
		TGTextStylePreviewViewController *me = weakSelf;
		if (!example && number > 0)
			[me loadExample:0];
		if (!me || !example)
			return;
		me.example = example;
		me.number = number;
		[me rebuild];
	}];
}

- (BOOL)added {
	for (NSDictionary *row in [TGTextStylesStore shared].textCompositionStyles)
		if ([row[@"name"] isEqual:self.style[@"name"]])
			return YES;
	return NO;
}

- (void)rebuild {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray arrayWithObject:TGSection(nil, nil,
			@[TGPageHeaderRow(nil, self.title, TGLocalized(@"Add this style to instantly\nrewrite your messages."))])];
	if (self.example)
		[sections addObject:TGSection(TGLocalized(@"EXAMPLE"), nil, @[
			TGSubtitleRow(TGLocalized(@"Before"), self.example[@"sourceText"], nil),
			TGSubtitleRow(TGLocalized(@"After"), self.example[@"resultText"], nil),
			TGActionRow(TGLocalized(@"ANOTHER EXAMPLE"), ^{ [weakSelf loadExample:weakSelf.number + 1]; }),
		])];
	if (![self added])
		[sections addObject:TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Add Style"), ^{ [weakSelf add]; })])];
	self.sections = sections;
	[self reloadRows];
}

- (void)add {
	__weak typeof(self) weakSelf = self;
	[[TGTextStylesStore shared] addTextCompositionStyleNamed:self.style[@"name"] completion:^(BOOL ok, NSString *error) {
		TGTextStylePreviewViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok) {
			[TGAlertSheet showMessage:error title:nil inView:me.view];
			return;
		}
		[TGSnackbar showInView:me.navigationController.view text:TGLocalized(@"Style Added") seconds:2 onCommit:nil];
		[me rebuild];
	}];
}

@end

#import "TGSuggestPostViewController.h"
#import "TGAlertSheet.h"
#import "TGLocalization.h"
#import "TGRows.h"
#import "TGSheet.h"
#import "TGSettingsStore.h"
#import "TGSuggestedOffer.h"

@interface TGSuggestPostViewController ()
@property (nonatomic, copy) NSString *price;
@property (nonatomic, assign) int64_t date;
@end

@implementation TGSuggestPostViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindForm;
	self.title = TGLocalized(@"Suggest Terms");
	int64_t stars = TGSuggestedOfferStars(self.offer);
	self.price = stars > 0 ? [NSString stringWithFormat:@"%lld", stars] : @"";
	self.date = [self.offer[@"send_date"] longLongValue];
	[self rebuildSections];
}

- (void)rebuildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableDictionary *field = TGFieldRow(TGLocalized(@"Price"), self.price ?: @"", ^(NSString *text){ weakSelf.price = text; });
	field[TGRowFieldKeyboard] = @(UIKeyboardTypeNumberPad);
	self.sections = @[
		TGSection(TGLocalized(@"ENTER A PRICE IN STARS"),
				TGLocalizedFormat(@"Choose how many Stars you want to offer %@ to publish this message.", self.channelTitle ?: @""),
				@[field]),
		TGSection(nil, TGLocalized(@"Select the date and time you want your message to be published."),
				@[TGOpenRow(TGLocalized(@"Time"), TGSuggestedOfferTime(TGSuggestedOffer(0, self.date)), ^{ [weakSelf chooseTime]; })]),
		TGSection(nil, nil, @[TGActionRow(TGLocalized(@"Suggest Terms"), ^{ [weakSelf offerTerms]; })]),
	];
	[self reloadRows];
}

- (void)chooseTime {
	[self.view endEditing:YES];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[TGLocalized(@"Send Anytime"), TGLocalized(@"Schedule")] title:TGLocalized(@"Time")
			 destructiveIndex:-1 inView:self.view onChoice:^(NSInteger index){
		TGSuggestPostViewController *me = weakSelf;
		if (index == 0) {
			me.date = 0;
			[me rebuildSections];
			return;
		}
		NSDate *now = [NSDate date], *soonest = [now dateByAddingTimeInterval:3600];
		[TGSheet showDatePickerInView:me.view minimum:[now dateByAddingTimeInterval:300]
				maximum:[now dateByAddingTimeInterval:30 * 86400]
				date:me.date ? [NSDate dateWithTimeIntervalSince1970:me.date] : soonest
				doneTitle:TGLocalized(@"Done") onDone:^(NSDate *date){
			weakSelf.date = (int64_t)date.timeIntervalSince1970;
			[weakSelf rebuildSections];
		}];
	}];
}

- (void)offerTerms {
	int64_t stars = self.price.longLongValue;
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] optionValue:@"suggested_post_star_count_min" completion:^(id value){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGSuggestPostViewController *me = weakSelf;
			int64_t least = [value respondsToSelector:@selector(longLongValue)] ? [value longLongValue] : 0;
			if (!me)
				return;
			if (stars > 0 && stars < least) {
				[TGAlertSheet showMessage:TGLocalizedFormat(@"You cannot offer less than %@ Stars.", @(least)) title:nil inView:me.view];
				return;
			}
			if (me.onOffer)
				me.onOffer(TGSuggestedOffer(stars, me.date));
			[me.navigationController popViewControllerAnimated:YES];
		});
	}];
}

@end

#import "TGProfileBirthdaySuggestViewController.h"
#import "TGProfileStore.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGBirthdayPicker.h"
#import "TGLocalization.h"

@implementation TGProfileBirthdaySuggestViewController {
	TGBirthdayPicker *_picker;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalizedFormat(@"%@'s Date of Birth", self.name ?: @"");
	self.view.backgroundColor = [[TGTheme shared] groupedBackgroundColour];

	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancel)];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithTitle:@"Suggest" primary:YES
			target:self action:@selector(suggest)];

	_picker = [[TGBirthdayPicker alloc] initWithFrame:CGRectMake(0, TGMetricPadLarge,
			self.view.bounds.size.width, TGMetricPickerHeight)];
	[_picker setDay:1 month:1 year:0];
	_picker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_picker];
}

- (void)cancel {
	[self.navigationController popViewControllerAnimated:YES];
}

- (void)suggest {
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] suggestBirthdateDay:_picker.day month:_picker.month
									  year:_picker.year forUser:self.userId
								completion:^(BOOL ok, NSString *error){
		TGProfileBirthdaySuggestViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok)
			[TGAlertSheet showMessage:(error ?: @"An error occurred.") title:nil inView:me.view];
		if (ok)
			[me.navigationController popViewControllerAnimated:YES];
	}];
}

@end

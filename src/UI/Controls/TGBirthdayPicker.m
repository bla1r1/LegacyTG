#import "TGBirthdayPicker.h"
#import "TGLocalization.h"
#import "TGUIFormat.h"

static const NSInteger kFirstYear = 1900;
enum { kDay, kMonth, kYear, kWheels };

@interface TGBirthdayPicker () <UIPickerViewDataSource, UIPickerViewDelegate>
@property (nonatomic, strong) NSDateComponents *today;
@end

@implementation TGBirthdayPicker

- (instancetype)initWithFrame:(CGRect)frame {
	if (!(self = [super initWithFrame:frame]))
		return nil;
	_today = [[NSCalendar currentCalendar] components:
			(NSDayCalendarUnit | NSMonthCalendarUnit | NSYearCalendarUnit) fromDate:[NSDate date]];
	_day = _month = 1;
	self.dataSource = self;
	self.delegate = self;
	self.showsSelectionIndicator = YES;
	[self showAnimated:NO];
	return self;
}

- (void)setDay:(NSInteger)day month:(NSInteger)month year:(NSInteger)year {
	_month = MAX(1, MIN(month, 12));
	_year = year;
	_day = MAX(1, day);
	[self settleAnimated:NO];
}

/// No 31 April, and no birthday that has not come yet.
- (void)settleAnimated:(BOOL)animated {
	if (_year == self.today.year){
		_month = MIN(_month, self.today.month);
		if (_month == self.today.month)
			_day = MIN(_day, self.today.day);
	}
	_day = MIN(_day, TGDaysInMonth(_month, _year));
	[self reloadComponent:kDay];
	[self showAnimated:animated];
}

- (void)showAnimated:(BOOL)animated {
	[self selectRow:_day - 1 inComponent:kDay animated:animated];
	[self selectRow:_month - 1 inComponent:kMonth animated:animated];
	// The last row is the "no year" one.
	[self selectRow:(_year ? _year - kFirstYear : self.today.year - kFirstYear + 1)
		inComponent:kYear animated:animated];
}

- (NSInteger)numberOfComponentsInPickerView:(UIPickerView *)picker {
	return kWheels;
}

- (NSInteger)pickerView:(UIPickerView *)picker numberOfRowsInComponent:(NSInteger)wheel {
	if (wheel == kDay)
		return TGDaysInMonth(_month ?: 1, _year);
	return wheel == kMonth ? 12 : self.today.year - kFirstYear + 2;
}

- (CGFloat)pickerView:(UIPickerView *)picker widthForComponent:(NSInteger)wheel {
	// Sixths of what is left of the wheels' own frame; a month is the widest.
	CGFloat room = (picker.bounds.size.width - 40.0f) / 6.0f;
	return floorf(room * (wheel == kDay ? 1.2f : wheel == kMonth ? 3.1f : 1.7f));
}

- (NSString *)pickerView:(UIPickerView *)picker titleForRow:(NSInteger)row
			forComponent:(NSInteger)wheel {
	if (wheel == kMonth){
		static NSArray *months = nil;
		if (!months)
			months = @[@"January", @"February", @"March", @"April", @"May", @"June", @"July",
					   @"August", @"September", @"October", @"November", @"December"];
		return TGLocalized(months[(NSUInteger)row]);
	}
	if (wheel == kYear && row == self.today.year - kFirstYear + 1)
		return @"—";
	return [NSString stringWithFormat:@"%ld", (long)(wheel == kDay ? row + 1 : row + kFirstYear)];
}

- (void)pickerView:(UIPickerView *)picker didSelectRow:(NSInteger)row inComponent:(NSInteger)wheel {
	if (wheel == kDay)
		_day = row + 1;
	else if (wheel == kMonth)
		_month = row + 1;
	else
		_year = row == self.today.year - kFirstYear + 1 ? 0 : row + kFirstYear;
	[self settleAnimated:YES];
	if (self.changed)
		self.changed(_day, _month, _year);
}

@end

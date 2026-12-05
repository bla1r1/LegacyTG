//
// TGBirthdayPicker.h - day, month and year wheels where the year may be left
// out: Telegram keeps a birthday without one, and UIDatePicker cannot.
//
#import <UIKit/UIKit.h>

@interface TGBirthdayPicker : UIPickerView

/// `year` 0 is "no year". Nothing after today can be chosen.
- (void)setDay:(NSInteger)day month:(NSInteger)month year:(NSInteger)year;

@property (nonatomic, readonly) NSInteger day;
@property (nonatomic, readonly) NSInteger month;
@property (nonatomic, readonly) NSInteger year;
@property (nonatomic, copy) void (^changed)(NSInteger day, NSInteger month, NSInteger year);

@end

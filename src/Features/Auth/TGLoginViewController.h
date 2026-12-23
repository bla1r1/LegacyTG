#import <UIKit/UIKit.h>

@interface TGLoginViewController : UIViewController <UITextFieldDelegate>

@property (nonatomic, copy) void (^onPhoneSubmitted)(NSString *phoneNumber);
@property (nonatomic, copy) void (^onCodeSubmitted)(NSString *code);
@property (nonatomic, copy) void (^onPasswordSubmitted)(NSString *password);
@property (nonatomic, copy) void (^onResendCode)(void);
@property (nonatomic, copy) void (^onRequestQRCode)(void);
@property (nonatomic, copy) void (^onResetSession)(void);

- (void)setBusy:(BOOL)busy;

@end

@interface TGLoginViewController (Steps)

- (void)showPhoneStep;
- (void)showCodeStepWithPhoneNumber:(NSString *)phoneNumber;
- (void)showQRCodeStepWithLink:(NSString *)link;
- (void)showPasswordStep;
/// A number Telegram has never seen stops here until an account is made.
- (void)showRegisterStep;
/// Telegram wants an email on the account before it sends a code.
- (void)showEmailStep;
/// The number is too dear to text: says that Premium has to be bought first,
/// and offers a letter to support.
- (void)showPaidSignIn:(NSDictionary *)state;
/// The code Telegram mailed to that address.
- (void)showEmailCodeStep;

@end

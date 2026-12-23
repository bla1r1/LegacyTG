//
// TGAccountQRViewController.h - displays QR code for a username or user link
//
#import "TGViewController.h"

@interface TGAccountQRViewController : TGViewController

@property (nonatomic, copy) NSString *code;
/// Whose card it is; its theme is drawn behind the code.
@property (nonatomic, assign) int64_t userId;

@end

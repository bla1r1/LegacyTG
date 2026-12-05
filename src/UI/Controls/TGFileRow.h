//
// TGFileRow.h - one file in a message: a disc or a picture, its name and size.
//
#import <UIKit/UIKit.h>
#import "TGIcons.h"

@interface TGFileRow : UIControl

@property (nonatomic, readonly) UIImageView *previewView;
@property (nonatomic, assign) NSInteger fileId;
@property (nonatomic, assign) long long bytes;

- (instancetype)initWithFrame:(CGRect)frame name:(NSString *)name hasPreview:(BOOL)hasPreview
					   accent:(UIColor *)accent detail:(UIColor *)detail plate:(UIColor *)plate;
- (void)showState:(TGFileDiscState)state progress:(float)progress;

@end

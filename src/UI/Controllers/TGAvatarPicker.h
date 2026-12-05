//
// TGAvatarPicker.h - every "set photo" of a profile, a group or a contact:
// the camera, the library or an emoji, the square the round picture is cut from,
// and for a movie the silent seconds a video avatar is, ten at most.
//
#import <UIKit/UIKit.h>

@interface TGAvatarPicker : NSObject

/// `onRemove` adds the red Remove Photo row. `onPick` gets a file to upload (a
/// square JPEG, an MP4 for a movie, or a TGStickerPhoto string) and the still to show until it is there;
/// it runs after the crop screen has closed. A cancel runs nothing.
+ (void)pickFrom:(UIViewController *)host
	  sourceView:(UIView *)sourceView
		onRemove:(void (^)(void))onRemove
		  onPick:(void (^)(NSString *path, UIImage *still))onPick;

/// What follows the system picker: the crop screen over what it handed back.
+ (void)cropInfo:(NSDictionary *)info from:(UIViewController *)host
		  onPick:(void (^)(NSString *path, UIImage *still))onPick;

@end

/// The crop screen on its own, for a picture that is already at hand.
@interface TGAvatarCropViewController : UIViewController
- (instancetype)initWithImage:(UIImage *)image;
/// The movie `image` is the first frame of; nil for a photo.
@property (nonatomic, strong) NSURL *movie;
@property (nonatomic, copy) void (^onDone)(NSString *path, UIImage *still);
@end

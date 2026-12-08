//
// TGWallpaperPreviewController.h - official WallpaperGalleryController:
// the background full screen under two sample bubbles, the Blurred and
// Motion options, the dark-theme dimming, and the Set / Apply buttons.
//
// The screen that opens it owns the picture and what Set does; this only
// draws and reports the choice, so the gallery, a library photo, a chat's
// wallpaper and a suggested one all look and answer alike.
//
#import <UIKit/UIKit.h>

@interface TGWallpaperPreviewController : UIViewController

- (instancetype)initWithImage:(UIImage *)image;

/// A thumbnail first, the full picture once it has downloaded.
@property (nonatomic, strong) UIImage *image;
/// A picture offers Blurred; a pattern or colour offers Motion only.
@property (nonatomic, assign) BOOL offersBlur;
/// Off for a bundled texture: it lives on this device, with no TDLib type.
@property (nonatomic, assign) BOOL offersMotion;
@property (nonatomic, assign) BOOL blurred;
@property (nonatomic, assign) BOOL moving;
/// The slider official shows in the dark theme, 0-100.
@property (nonatomic, assign) BOOL showsDimming;
@property (nonatomic, assign) NSInteger dimming;
@property (nonatomic, copy) NSString *topText;
@property (nonatomic, copy) NSString *bottomText;
/// One full-width button each, top to bottom ("Set", or "Apply for Me" and
/// "Apply for Me and Name").
@property (nonatomic, copy) NSArray *actionTitles;
/// The button's index; read blurred, moving and dimming from `preview`.
@property (nonatomic, copy) void (^onAction)(TGWallpaperPreviewController *preview, NSInteger index);

/// Turns the buttons off while the request is out.
- (void)setBusy:(BOOL)busy;

@end

#import "TGAvatarPicker.h"
#import <AVFoundation/AVFoundation.h>
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGUIFormat.h"
#import "TGAvatarTrimBar.h"
#import "TGEmojiAvatarViewController.h"
#import "TGProfilePhotos.h"
#import "TGProfileStore.h"

static const CGFloat kCropMaxZoom = 4.0f;
// What Telegram takes as a video avatar: square, silent, 10 s, 2 MB.
static const CGFloat kAvatarMovieSide = 480.0f;
static const NSTimeInterval kAvatarMovieSeconds = 10.0;
static const long long kAvatarMovieBytes = 2 * 1024 * 1024;

static NSString *TGAvatarUnique(void) {
	// A new name each time: TDLib reads the file after this returns.
	return [[NSProcessInfo processInfo] globallyUniqueString];
}

/// The movie without its sound: what plays under the circle and what is sent.
static AVComposition *TGSilentMovie(NSURL *url) {
	AVURLAsset *asset = [AVURLAsset URLAssetWithURL:url options:nil];
	AVAssetTrack *source = [[asset tracksWithMediaType:AVMediaTypeVideo] firstObject];
	AVMutableComposition *silent = [AVMutableComposition composition];
	AVMutableCompositionTrack *track = [silent addMutableTrackWithMediaType:AVMediaTypeVideo
			preferredTrackID:kCMPersistentTrackID_Invalid];
	if (!source || ![track insertTimeRange:CMTimeRangeMake(kCMTimeZero, asset.duration)
								   ofTrack:source atTime:kCMTimeZero error:NULL])
		return nil;
	track.preferredTransform = source.preferredTransform;
	return silent;
}

/// `unit` is the cut square in fractions of the upright frame. `done` gets nil
/// when the movie could not be written; it runs on the main thread.
static void TGExportAvatarMovie(AVComposition *movie, CGRect unit, TGTrim trim, void (^done)(NSString *path)) {
	AVAssetTrack *source = [[movie tracksWithMediaType:AVMediaTypeVideo] firstObject];
	if (!source){
		done(nil);
		return;
	}
	// The camera writes sideways and says so in the transform; a video
	// composition does not apply it by itself.
	CGAffineTransform upright = source.preferredTransform;
	CGRect shown = CGRectApplyAffineTransform((CGRect){CGPointZero, source.naturalSize}, upright);
	CGFloat cut = unit.size.width * shown.size.width;
	CGFloat side = MIN(kAvatarMovieSide, floorf(cut / 16.0f) * 16.0f);   // encoders want 16s
	if (side < 160.0f)
		side = 160.0f;
	CGAffineTransform move = CGAffineTransformConcat(upright, CGAffineTransformMakeTranslation(
			-shown.origin.x - unit.origin.x * shown.size.width,
			-shown.origin.y - unit.origin.y * shown.size.height));
	move = CGAffineTransformConcat(move, CGAffineTransformMakeScale(side / cut, side / cut));
	AVMutableVideoCompositionLayerInstruction *layer =
			[AVMutableVideoCompositionLayerInstruction videoCompositionLayerInstructionWithAssetTrack:source];
	[layer setTransform:move atTime:kCMTimeZero];
	AVMutableVideoCompositionInstruction *instruction =
			[AVMutableVideoCompositionInstruction videoCompositionInstruction];
	instruction.timeRange = CMTimeRangeMake(kCMTimeZero, movie.duration);
	instruction.layerInstructions = @[layer];
	AVMutableVideoComposition *square = [AVMutableVideoComposition videoComposition];
	square.renderSize = CGSizeMake(side, side);
	square.frameDuration = CMTimeMake(1, 30);
	square.instructions = @[instruction];

	AVAssetExportSession *export = [[AVAssetExportSession alloc]
			initWithAsset:movie presetName:AVAssetExportPresetMediumQuality];
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
			TGAvatarMovieName(TGAvatarUnique(), trim.cover - trim.start)];
	export.timeRange = CMTimeRangeMake(CMTimeMakeWithSeconds(trim.start, 600),
			CMTimeMakeWithSeconds(trim.end - trim.start, 600));
	export.outputURL = [NSURL fileURLWithPath:path];
	export.outputFileType = AVFileTypeMPEG4;
	export.videoComposition = square;
	export.fileLengthLimit = kAvatarMovieBytes;
	export.shouldOptimizeForNetworkUse = YES;
	[export exportAsynchronouslyWithCompletionHandler:^{
		BOOL written = export.status == AVAssetExportSessionStatusCompleted;
		if (!written)
			NSLog(@"TGAvatarPicker: export %@", export.error);
		dispatch_async(dispatch_get_main_queue(), ^{ done(written ? path : nil); });
	}];
}

/// The dark round the circle. Drawn once per size: no mask layer over a
/// scrolling picture.
@interface TGAvatarCropShade : UIView
/// Kept clear at the bottom, for the strip of a movie.
@property (nonatomic, assign) CGFloat below;
@end

@implementation TGAvatarCropShade

- (void)drawRect:(CGRect)rect {
	CGFloat side = MIN(self.bounds.size.width, self.bounds.size.height);
	CGRect circle = CGRectMake(TGCenteredOrigin(self.bounds.size.width, side),
			TGCenteredOrigin(self.bounds.size.height - self.below, side), side, side);
	UIBezierPath *path = [UIBezierPath bezierPathWithRect:self.bounds];
	[path appendPath:[UIBezierPath bezierPathWithOvalInRect:circle]];
	path.usesEvenOddFillRule = YES;
	[[[TGTheme shared] holdDimColour] setFill];
	[path fill];
}

@end

@interface TGAvatarCropViewController () <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *image;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIImageView *picture;
@property (nonatomic, strong) TGAvatarCropShade *shade;
@property (nonatomic, strong) AVComposition *silent;
@property (nonatomic, strong) AVPlayer *player;
@property (nonatomic, strong) AVPlayerLayer *playing;
@property (nonatomic, strong) id playerWatch;
@property (nonatomic, strong) TGAvatarTrimBar *bar;
@property (nonatomic, strong) UILabel *coverLabel;
@end

@implementation TGAvatarCropViewController

- (instancetype)initWithImage:(UIImage *)image {
	if ((self = [super initWithNibName:nil bundle:nil]))
		_image = image;
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;
	if ([self respondsToSelector:@selector(setAutomaticallyAdjustsScrollViewInsets:)])
		self.automaticallyAdjustsScrollViewInsets = NO;
	self.view.backgroundColor = [[TGTheme shared] mediaViewerBackdropColour];
	self.view.clipsToBounds = YES;
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleDone
			target:self action:@selector(done)];
	self.picture = [[UIImageView alloc] initWithImage:self.image];
	self.scroll = [[UIScrollView alloc] initWithFrame:CGRectZero];
	self.scroll.delegate = self;
	self.scroll.clipsToBounds = NO;
	self.scroll.alwaysBounceVertical = self.scroll.alwaysBounceHorizontal = YES;
	self.scroll.showsVerticalScrollIndicator = self.scroll.showsHorizontalScrollIndicator = NO;
	[self.scroll addSubview:self.picture];
	[self.view addSubview:self.scroll];
	self.shade = [[TGAvatarCropShade alloc] initWithFrame:self.view.bounds];
	self.shade.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.shade.contentMode = UIViewContentModeRedraw;
	self.shade.opaque = NO;
	self.shade.backgroundColor = [UIColor clearColor];
	self.shade.userInteractionEnabled = NO;
	[self.view addSubview:self.shade];
	if (self.movie)
		[self addMovie];
}

/// The movie plays in the picture's place, so the crop zooms both alike.
- (void)addMovie {
	self.silent = TGSilentMovie(self.movie);
	if (!self.silent)
		return;   // the first frame stays, and Done says it could not be written
	self.player = [AVPlayer playerWithPlayerItem:[AVPlayerItem playerItemWithAsset:self.silent]];
	self.player.actionAtItemEnd = AVPlayerActionAtItemEndPause;
	self.playing = [AVPlayerLayer playerLayerWithPlayer:self.player];
	self.playing.videoGravity = AVLayerVideoGravityResizeAspectFill;
	[self.picture.layer addSublayer:self.playing];

	self.bar = [[TGAvatarTrimBar alloc] initWithAsset:self.silent longest:kAvatarMovieSeconds];
	[self.view addSubview:self.bar];
	self.coverLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	self.coverLabel.text = TGLocalized(@"Choose Cover");
	self.coverLabel.font = TGFontCaption();
	self.coverLabel.textColor = [[TGTheme shared] onMediaColour];
	self.coverLabel.backgroundColor = [UIColor clearColor];
	self.coverLabel.textAlignment = NSTextAlignmentCenter;
	[self.view addSubview:self.coverLabel];
	self.shade.below = [self movieRoom];

	__weak typeof(self) weakSelf = self;
	self.bar.dragged = ^(TGTrimPart part, NSTimeInterval time, BOOL done){
		[weakSelf.player pause];
		// The frame under the finger; a cover stays in view once chosen.
		if (done && part != TGTrimCover)
			[weakSelf playFromStart];
		else
			[weakSelf.player seekToTime:CMTimeMakeWithSeconds(time, 600)
						toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
	};
	self.playerWatch = [self.player addPeriodicTimeObserverForInterval:CMTimeMake(1, 20) queue:NULL
															usingBlock:^(CMTime now){
		TGAvatarCropViewController *me = weakSelf;
		if (me.player.rate > 0 && CMTimeGetSeconds(now) >= me.bar.trim.end - 0.05)
			[me playFromStart];
	}];
}

- (void)playFromStart {
	[self.player seekToTime:CMTimeMakeWithSeconds(self.bar.trim.start, 600)
			toleranceBefore:kCMTimeZero toleranceAfter:kCMTimeZero];
	[self.player play];
}

- (CGFloat)movieRoom {
	return self.bar ? [TGAvatarTrimBar height] + TGMetricLineCaption + TGDoubled(TGMetricPad) : 0;
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self playFromStart];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.player pause];
}

- (void)dealloc {
	_scroll.delegate = nil;
	if (_playerWatch)
		[_player removeTimeObserver:_playerWatch];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
}

/// The scroll view is the square itself, so its edges stop the picture where
/// the circle would show nothing.
- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGSize room = self.view.bounds.size, size = self.image.size;
	CGFloat side = MIN(room.width, room.height);
	CGFloat height = room.height - [self movieRoom];
	self.coverLabel.frame = CGRectMake(0, height, room.width, TGMetricLineCaption);
	self.bar.frame = CGRectMake(TGMetricGutter, height + TGMetricLineCaption + TGMetricPad,
			room.width - TGDoubled(TGMetricGutter), [TGAvatarTrimBar height]);
	if (side <= 0 || size.width < 1 || size.height < 1 || self.scroll.bounds.size.width == side)
		return;
	CGFloat least = side / MIN(size.width, size.height);
	self.scroll.zoomScale = 1;
	self.scroll.frame = CGRectMake(TGCenteredOrigin(room.width, side),
			TGCenteredOrigin(height, side), side, side);
	self.picture.frame = (CGRect){CGPointZero, size};
	self.playing.frame = self.picture.bounds;
	self.scroll.contentSize = size;
	self.scroll.minimumZoomScale = least;
	self.scroll.maximumZoomScale = least * kCropMaxZoom;
	self.scroll.zoomScale = least;
	self.scroll.contentOffset = CGPointMake(TGHalf(size.width * least - side),
			TGHalf(size.height * least - side));
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
	return self.picture;
}

- (void)done {
	CGRect unit = TGCropSquare(self.image.size, self.scroll.contentOffset,
			self.scroll.zoomScale, self.scroll.bounds.size.width);
	CGSize size = self.image.size;
	CGRect cut = CGRectMake(unit.origin.x * size.width, unit.origin.y * size.height,
			unit.size.width * size.width, unit.size.height * size.height);
	CGFloat side = MIN(TGMetricUploadPhotoSide, floorf(cut.size.width));
	CGFloat scale = side / cut.size.width;
	UIImage *picture = [self coverFrame] ?: self.image;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, TGMetricScaleFull);
	[picture drawInRect:CGRectMake(-cut.origin.x * scale, -cut.origin.y * scale,
			size.width * scale, size.height * scale)];
	UIImage *still = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();

	if (self.movie){
		[self.player pause];
		self.bar.userInteractionEnabled = NO;
		self.scroll.userInteractionEnabled = NO;
		self.navigationItem.rightBarButtonItem = [TGBarItem activityItem];
		TGExportAvatarMovie(self.silent, unit, self.bar.trim, ^(NSString *path){ [self finish:path still:still]; });
		return;
	}
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
			[NSString stringWithFormat:@"avatar-%@.jpg", TGAvatarUnique()]];
	BOOL written = [UIImageJPEGRepresentation(still, TGCompressionQualityStandard)
			writeToFile:path atomically:YES];
	[self finish:(written ? path : nil) still:still];
}

/// The frame chosen on the strip; nil for a photo.
- (UIImage *)coverFrame {
	if (!self.silent)
		return nil;
	AVAssetImageGenerator *frames = [AVAssetImageGenerator assetImageGeneratorWithAsset:self.silent];
	frames.appliesPreferredTrackTransform = YES;
	frames.requestedTimeToleranceBefore = frames.requestedTimeToleranceAfter = kCMTimeZero;
	frames.maximumSize = CGSizeMake(TGDoubled(TGMetricUploadPhotoSide), TGDoubled(TGMetricUploadPhotoSide));
	CGImageRef frame = [frames copyCGImageAtTime:CMTimeMakeWithSeconds(self.bar.trim.cover, 600)
									  actualTime:NULL error:NULL];
	UIImage *image = frame ? [UIImage imageWithCGImage:frame] : nil;
	CGImageRelease(frame);
	return image;
}

- (void)finish:(NSString *)path still:(UIImage *)still {
	UIViewController *modal = self.navigationController ?: self;
	if (!modal.presentingViewController || modal.isBeingDismissed)
		return;   // cancelled while the movie was being written
	if (!path){
		self.scroll.userInteractionEnabled = YES;
		self.bar.userInteractionEnabled = YES;
		self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleDone
				target:self action:@selector(done)];
		[TGAlertSheet showMessage:@"An error occurred." title:nil inView:self.view];
		return;
	}
	void (^onDone)(NSString *, UIImage *) = self.onDone;
	[modal dismissViewControllerAnimated:YES completion:^{
		if (onDone)
			onDone(path, still);
	}];
}

@end

@implementation TGAvatarPicker

+ (void)pickFrom:(UIViewController *)host
	  sourceView:(UIView *)sourceView
		onRemove:(void (^)(void))onRemove
		  onPick:(void (^)(NSString *, UIImage *))onPick {
	BOOL camera = [UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera];
	NSMutableArray *rows = [NSMutableArray array];
	if (camera)
		[rows addObject:@"Take Photo or Video"];
	[rows addObject:@"Photo or Video"];
	// Signing up there is no account yet to ask for the emoji.
	NSInteger emojiRow = [[TGProfileStore shared].me[@"id"] longLongValue] ? (NSInteger)rows.count : -1;
	if (emojiRow > 0)
		[rows addObject:@"Use an Emoji"];
	if (onRemove)
		[rows addObject:@"Remove Photo"];
	__weak UIViewController *weakHost = host;
	__weak UIView *weakSource = sourceView;
	void (^chosen)(NSInteger) = ^(NSInteger index){
		if (index < 0 || index >= (NSInteger)rows.count)
			return;
		if (onRemove && index == (NSInteger)rows.count - 1){
			onRemove();
			return;
		}
		if (index == emojiRow){
			TGEmojiAvatarViewController *emoji = [[TGEmojiAvatarViewController alloc] init];
			emoji.onDone = onPick;
			[TGPresent presentModal:emoji kind:TGModalForm from:weakHost];
			return;
		}
		[TGPresent pickMediaFrom:weakHost
						  source:(camera && index == 0 ? TGMediaSourceCamera : TGMediaSourceLibrary)
						  videos:YES sourceView:weakSource onPick:^(NSDictionary *info){
			[self cropInfo:info from:weakHost onPick:onPick];
		}];
	};
	if (rows.count == 1)
		chosen(0);
	else
		[TGAlertSheet showChoices:rows title:nil destructiveIndex:(onRemove ? (NSInteger)rows.count - 1 : -1)
						   inView:host.view onChoice:chosen];
}

+ (void)cropInfo:(NSDictionary *)info from:(UIViewController *)host
		  onPick:(void (^)(NSString *, UIImage *))onPick {
	UIImage *image = info[UIImagePickerControllerOriginalImage];
	NSURL *movie = image ? nil : info[UIImagePickerControllerMediaURL];
	if (movie){
		AVAssetImageGenerator *frames = [AVAssetImageGenerator assetImageGeneratorWithAsset:
				[AVURLAsset URLAssetWithURL:movie options:nil]];
		frames.appliesPreferredTrackTransform = YES;
		CGImageRef first = [frames copyCGImageAtTime:kCMTimeZero actualTime:NULL error:NULL];
		if (first){
			image = [UIImage imageWithCGImage:first];
			CGImageRelease(first);
		}
	}
	// Twice the picture that is sent: room to zoom in, and a camera frame of
	// 8 MP never reaches the scroll view of a 256 MB phone.
	CGFloat side = TGDoubled(TGMetricUploadPhotoSide);
	image = [TGIcons decodedImage:image fittingSize:CGSizeMake(side, side)
							 fill:NO scale:TGMetricScaleFull];
	if (!image){
		[TGAlertSheet showMessage:@"An error occurred." title:nil inView:host.view];
		return;
	}
	TGAvatarCropViewController *crop = [[TGAvatarCropViewController alloc] initWithImage:image];
	crop.movie = movie;
	crop.onDone = onPick;
	[TGPresent presentModal:crop kind:TGModalForm from:host];
}

@end

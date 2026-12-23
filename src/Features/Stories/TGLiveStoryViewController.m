#import "TGLiveStoryViewController.h"
#import "TGLocalization.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGIcons.h"
#import "TGAlertSheet.h"
#import "TGStoryStore.h"
#import "TGCallStore.h"
#import "TGPresent.h"
#import "TGObservers.h"
#import "TGCapabilities.h"
#import "TGGroupCallEngine.h"
#import "TGCallVideoEngine.h"
#import "TGStreamSegmentPlayer.h"
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat kLiveBtnSide = 40.0f;
static const CGFloat kLiveGlyphSide = 22.0f;
static const CGFloat kLiveBottomBarHeight = 56.0f;
static const CGFloat kLiveBadgeHeight = 24.0f;
static const CGFloat kLiveBadgeWidth = 54.0f;
static const CGFloat kLiveModeWidth = 58.0f;
static const CGFloat kLiveEndWidth = 54.0f;
static const CGFloat kLiveMinActionWidth = 80.0f;
static const CGFloat kLiveMinTitleWidth = 40.0f;
static const CGFloat kLiveCommentRowHeight = 32.0f;
static const NSInteger kLiveMaxPinnedShown = 2;
static const NSInteger kLiveMaxCommentsShown = 5;

@interface TGLiveStoryViewController ()
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) int32_t groupCallId;
@property (nonatomic, assign) int32_t storyId;
@property (nonatomic, strong) NSDictionary *call;
@property (nonatomic, strong) NSDictionary *streamer;
@property (nonatomic, copy) NSString *rtmpUrl;
@property (nonatomic, copy) NSString *streamKey;
@property (nonatomic, copy) NSString *statusNote;
@property (nonatomic, assign) BOOL rtmpMode;
@property (nonatomic, assign) BOOL hosting;
@property (nonatomic, assign) BOOL watching;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL navBarWasHidden;

// Pre-broadcast camera preview (handed off to TGGroupCallEngine once live)
@property (nonatomic, strong) AVCaptureSession *previewSession;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, assign) AVCaptureDevicePosition previewPosition;
@property (nonatomic, strong) TGStreamSegmentPlayer *segmentPlayer;

// Full-screen canvas & overlays
@property (nonatomic, strong) UIView *stageContainer;
@property (nonatomic, weak) UIView *activeStageView;
@property (nonatomic, strong) UILabel *placeholderLabel;

@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UILabel *liveBadge;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIButton *closeButton;

@property (nonatomic, strong) UIView *commentsOverlay;
@property (nonatomic, strong) NSArray *visibleComments;

@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UIButton *primaryActionButton;
@property (nonatomic, strong) UIButton *flipButton;
@property (nonatomic, strong) UIButton *modeButton;
@property (nonatomic, strong) UIButton *muteButton;
@property (nonatomic, strong) UIButton *starButton;
@property (nonatomic, strong) UIButton *speakerButton;
@property (nonatomic, strong) UIButton *endButton;
@end

@implementation TGLiveStoryViewController

- (instancetype)initWithChatId:(int64_t)chatId groupCallId:(int32_t)groupCallId {
	self = [super initWithNibName:nil bundle:nil];
	if (self) {
		_chatId = chatId;
		_groupCallId = groupCallId;
		_previewPosition = AVCaptureDevicePositionFront;
		self.title = TGLocalized(@"Live Stream");
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
	return UIStatusBarStyleLightContent;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [[TGTheme shared] mediaViewerBackdropColour];
	[self buildCanvas];
	[self observe];
	[self refreshOverlay];

	if (self.groupCallId > 0) {
		[self loadCallMetadata];
		[self watchLiveStory];
	} else {
		[self startLocalPreview];
	}
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	self.navBarWasHidden = self.navigationController.navigationBarHidden;
	[self.navigationController setNavigationBarHidden:YES animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(rebuildCommentsOverlay) object:nil];
	[self.navigationController setNavigationBarHidden:self.navBarWasHidden animated:animated];
}

- (void)dealloc {
	[self stopLocalPreview];
	[self stopMedia];
}

#pragma mark - canvas & layout

- (UIButton *)makeCircleButtonWithImage:(UIImage *)image title:(NSString *)title action:(SEL)action {
	UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
	btn.backgroundColor = [[TGTheme shared] scrimColour];
	btn.layer.cornerRadius = TGCornerCapsule(kLiveBtnSide);
	btn.clipsToBounds = YES;
	if (image) {
		[btn setImage:image forState:UIControlStateNormal];
	}
	if (title.length) {
		[btn setTitle:title forState:UIControlStateNormal];
		[btn setTitleColor:[[TGTheme shared] onMediaColour] forState:UIControlStateNormal];
		btn.titleLabel.font = TGFontSubhead();
	}
	[btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return btn;
}

- (void)buildCanvas {
	TGTheme *theme = [TGTheme shared];

	self.stageContainer = [[UIView alloc] initWithFrame:self.view.bounds];
	self.stageContainer.backgroundColor = [theme mediaViewerBackdropColour];
	self.stageContainer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:self.stageContainer];

	self.placeholderLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	self.placeholderLabel.backgroundColor = [UIColor clearColor];
	self.placeholderLabel.textColor = [theme onMediaColour];
	self.placeholderLabel.font = TGFontSubhead();
	self.placeholderLabel.textAlignment = NSTextAlignmentCenter;
	self.placeholderLabel.numberOfLines = 2;
	[self.stageContainer addSubview:self.placeholderLabel];

	// Top overlay bar
	self.topBar = [[UIView alloc] initWithFrame:CGRectZero];
	self.topBar.backgroundColor = [UIColor clearColor];
	[self.view addSubview:self.topBar];

	self.liveBadge = [[UILabel alloc] initWithFrame:CGRectZero];
	self.liveBadge.backgroundColor = [theme destructiveColour];
	self.liveBadge.textColor = [theme onMediaColour];
	self.liveBadge.font = TGFontCaption();
	self.liveBadge.textAlignment = NSTextAlignmentCenter;
	self.liveBadge.layer.cornerRadius = TGMetricCornerControl;
	self.liveBadge.clipsToBounds = YES;
	[self.topBar addSubview:self.liveBadge];

	self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	self.titleLabel.backgroundColor = [UIColor clearColor];
	self.titleLabel.textColor = [theme onMediaColour];
	self.titleLabel.font = TGFontHeader();
	[self.topBar addSubview:self.titleLabel];

	self.subtitleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
	self.subtitleLabel.backgroundColor = [UIColor clearColor];
	self.subtitleLabel.textColor = [theme onMediaColour];
	self.subtitleLabel.font = TGFontCaption();
	[self.topBar addSubview:self.subtitleLabel];

	self.moreButton = [self makeCircleButtonWithImage:
			[TGIcons glyphNamed:@"more" colour:[theme onMediaColour] side:kLiveGlyphSide]
												title:nil action:@selector(showMoreMenu)];
	[self.topBar addSubview:self.moreButton];

	self.closeButton = [self makeCircleButtonWithImage:
			[TGIcons glyphNamed:@"close" colour:[theme onMediaColour] side:kLiveGlyphSide]
												 title:nil action:@selector(closeTapped)];
	[self.topBar addSubview:self.closeButton];

	// Comments & pinned paid messages overlay
	self.commentsOverlay = [[UIView alloc] initWithFrame:CGRectZero];
	self.commentsOverlay.backgroundColor = [UIColor clearColor];
	[self.view addSubview:self.commentsOverlay];

	// Bottom bar
	self.bottomBar = [[UIView alloc] initWithFrame:CGRectZero];
	self.bottomBar.backgroundColor = [theme scrimColour];
	[self.view addSubview:self.bottomBar];

	self.primaryActionButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.primaryActionButton.backgroundColor = [theme accentColour];
	[self.primaryActionButton setTitleColor:[theme onMediaColour] forState:UIControlStateNormal];
	self.primaryActionButton.titleLabel.font = TGFontHeader();
	self.primaryActionButton.layer.cornerRadius = TGMetricCornerControl;
	self.primaryActionButton.clipsToBounds = YES;
	[self.primaryActionButton addTarget:self action:@selector(primaryActionTapped)
	                   forControlEvents:UIControlEventTouchUpInside];
	[self.bottomBar addSubview:self.primaryActionButton];

	self.flipButton = [self makeCircleButtonWithImage:
			[TGIcons glyphNamed:@"flip" colour:[theme onMediaColour] side:kLiveGlyphSide]
												title:nil action:@selector(flipCameraTapped)];
	[self.bottomBar addSubview:self.flipButton];

	self.modeButton = [self makeCircleButtonWithImage:nil title:@"RTMP" action:@selector(toggleRtmpMode)];
	[self.bottomBar addSubview:self.modeButton];

	self.muteButton = [self makeCircleButtonWithImage:
			[TGIcons microphoneOffOfSide:kLiveGlyphSide colour:[theme onMediaColour]]
												title:nil action:@selector(toggleMute)];
	[self.bottomBar addSubview:self.muteButton];

	self.starButton = [self makeCircleButtonWithImage:nil title:@"★" action:@selector(starMenuTapped)];
	[self.bottomBar addSubview:self.starButton];

	self.speakerButton = [self makeCircleButtonWithImage:nil title:@"🔊" action:@selector(toggleSpeaker)];
	[self.bottomBar addSubview:self.speakerButton];

	self.endButton = [self makeCircleButtonWithImage:nil title:TGLocalized(@"End") action:@selector(endLiveStory)];
	self.endButton.backgroundColor = [theme destructiveColour];
	[self.bottomBar addSubview:self.endButton];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;
	if (w <= 0 || h <= 0) return;

	self.stageContainer.frame = bounds;
	if (self.previewLayer)
		self.previewLayer.frame = self.stageContainer.bounds;
	if (self.activeStageView)
		self.activeStageView.frame = self.stageContainer.bounds;
	self.placeholderLabel.frame = CGRectInset(bounds, TGMetricPadLarge, TGMetricPadLarge);

	CGFloat topInset = TGMetricPadLarge;
	if ([self respondsToSelector:@selector(topLayoutGuide)])
		topInset = MAX(topInset, self.topLayoutGuide.length + TGMetricPadSmall);

	self.topBar.frame = CGRectMake(0, topInset, w, kLiveBtnSide + TGMetricPadSmall);
	CGFloat pad = TGMetricPad;
	self.closeButton.frame = CGRectMake(w - pad - kLiveBtnSide, 0, kLiveBtnSide, kLiveBtnSide);
	self.moreButton.frame = CGRectMake(CGRectGetMinX(self.closeButton.frame) - TGMetricPadSmall - kLiveBtnSide,
	                                   0, kLiveBtnSide, kLiveBtnSide);

	self.liveBadge.frame = CGRectMake(pad, TGMetricPadSmall, kLiveBadgeWidth, kLiveBadgeHeight);
	CGFloat textX = CGRectGetMaxX(self.liveBadge.frame) + TGMetricPadSmall;
	CGFloat textW = MAX(kLiveMinTitleWidth, CGRectGetMinX(self.moreButton.frame) - TGMetricPadSmall - textX);
	self.titleLabel.frame = CGRectMake(textX, 0, textW, TGMetricLineBody);
	self.subtitleLabel.frame = CGRectMake(textX, TGMetricLineBody, textW, TGMetricLineCaption);

	self.bottomBar.frame = CGRectMake(0, h - kLiveBottomBarHeight, w, kLiveBottomBarHeight);
	CGFloat btnY = TGCenteredOrigin(kLiveBottomBarHeight, kLiveBtnSide);

	if (!self.groupCallId) {
		self.flipButton.hidden = self.rtmpMode;
		self.modeButton.hidden = NO;
		self.muteButton.hidden = YES;
		self.starButton.hidden = YES;
		self.speakerButton.hidden = YES;
		self.endButton.hidden = YES;

		self.flipButton.frame = CGRectMake(pad, btnY, kLiveBtnSide, kLiveBtnSide);
		self.modeButton.frame = CGRectMake(w - pad - kLiveModeWidth, btnY, kLiveModeWidth, kLiveBtnSide);
		CGFloat leftEdge = self.flipButton.hidden ? pad : (CGRectGetMaxX(self.flipButton.frame) + TGMetricPadSmall);
		CGFloat primaryW = MAX(kLiveMinActionWidth, CGRectGetMinX(self.modeButton.frame) - TGMetricPadSmall - leftEdge);
		self.primaryActionButton.frame = CGRectMake(leftEdge, btnY, primaryW, kLiveBtnSide);
	} else if (self.hosting) {
		self.modeButton.hidden = YES;
		self.starButton.hidden = YES;
		self.speakerButton.hidden = YES;
		self.flipButton.hidden = ![TGGroupCallEngine shared].videoBroadcastActive;
		self.muteButton.hidden = NO;
		self.endButton.hidden = NO;

		self.endButton.frame = CGRectMake(w - pad - kLiveEndWidth, btnY, kLiveEndWidth, kLiveBtnSide);
		self.muteButton.frame = CGRectMake(CGRectGetMinX(self.endButton.frame) - TGMetricPadSmall - kLiveBtnSide,
		                                   btnY, kLiveBtnSide, kLiveBtnSide);
		CGFloat rightEdge = CGRectGetMinX(self.muteButton.frame);
		if (!self.flipButton.hidden) {
			self.flipButton.frame = CGRectMake(rightEdge - TGMetricPadSmall - kLiveBtnSide,
			                                   btnY, kLiveBtnSide, kLiveBtnSide);
			rightEdge = CGRectGetMinX(self.flipButton.frame);
		}
		CGFloat primaryW = MAX(kLiveMinActionWidth, rightEdge - TGMetricPadSmall - pad);
		self.primaryActionButton.frame = CGRectMake(pad, btnY, primaryW, kLiveBtnSide);
	} else {
		self.modeButton.hidden = YES;
		self.flipButton.hidden = YES;
		self.muteButton.hidden = YES;
		self.endButton.hidden = ![self.call[@"isOwned"] boolValue];
		self.starButton.hidden = NO;
		self.speakerButton.hidden = NO;

		CGFloat rightEdge = w - pad;
		if (!self.endButton.hidden) {
			self.endButton.frame = CGRectMake(rightEdge - kLiveEndWidth, btnY, kLiveEndWidth, kLiveBtnSide);
			rightEdge = CGRectGetMinX(self.endButton.frame) - TGMetricPadSmall;
		}
		self.speakerButton.frame = CGRectMake(rightEdge - kLiveBtnSide, btnY, kLiveBtnSide, kLiveBtnSide);
		self.starButton.frame = CGRectMake(CGRectGetMinX(self.speakerButton.frame) - TGMetricPadSmall - kLiveBtnSide,
		                                   btnY, kLiveBtnSide, kLiveBtnSide);
		CGFloat commentW = MAX(kLiveMinActionWidth, CGRectGetMinX(self.starButton.frame) - TGMetricPadSmall - pad);
		self.primaryActionButton.frame = CGRectMake(pad, btnY, commentW, kLiveBtnSide);
	}

	[self layoutCommentsOverlay];
}

- (void)layoutCommentsOverlay {
	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat pad = TGMetricPad;
	NSUInteger count = self.visibleComments.count;
	if (!count) {
		self.commentsOverlay.frame = CGRectZero;
		self.commentsOverlay.hidden = YES;
		return;
	}
	self.commentsOverlay.hidden = NO;
	CGFloat totalH = count * (kLiveCommentRowHeight + TGMetricPadSmall);
	CGFloat maxH = MAX(kLiveCommentRowHeight, CGRectGetMinY(self.bottomBar.frame) - CGRectGetMaxY(self.topBar.frame) - TGMetricPadLarge);
	CGFloat overlayH = MIN(totalH, maxH);
	self.commentsOverlay.frame = CGRectMake(pad, CGRectGetMinY(self.bottomBar.frame) - TGMetricPadSmall - overlayH,
	                                        w - TGDoubled(pad), overlayH);

	CGFloat y = overlayH;
	NSArray *subviews = self.commentsOverlay.subviews;
	for (NSInteger i = (NSInteger)subviews.count - 1; i >= 0; i--) {
		UIView *pill = subviews[(NSUInteger)i];
		y -= kLiveCommentRowHeight;
		pill.frame = CGRectMake(0, y, self.commentsOverlay.bounds.size.width, kLiveCommentRowHeight);
		y -= TGMetricPadSmall;
	}
}

#pragma mark - observers & metadata

- (void)observe {
	__weak typeof(self) weakSelf = self;
	[TGObservers observe:TGGroupCallChangedNotification owner:self usingBlock:^(NSNotification *note) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		int32_t cid = [note.userInfo[TGGroupCallIdKey] intValue];
		if (cid && me.groupCallId && cid != me.groupCallId) return;
		if (cid) me.groupCallId = cid;
		NSDictionary *val = note.userInfo[TGGroupCallValueKey];
		if ([val isKindOfClass:[NSDictionary class]])
			me.call = val;
		[me refreshOverlay];
	}];
	[TGObservers observe:TGGroupCallMessagesChangedNotification owner:self usingBlock:^(NSNotification *note) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		int32_t cid = [note.userInfo[TGGroupCallIdKey] intValue];
		if (cid && cid != me.groupCallId) return;
		NSString *err = note.userInfo[TGGroupCallErrorKey];
		if (err.length) me.statusNote = err;
		[me rebuildCommentsOverlay];
	}];
	[TGObservers observe:TGGroupCallEngineStateChangedNotification owner:self usingBlock:^(NSNotification *note) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		[me updateVideoStage];
		[me refreshOverlay];
	}];
	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		TGTheme *theme = [TGTheme shared];
		me.view.backgroundColor = [theme mediaViewerBackdropColour];
		me.stageContainer.backgroundColor = [theme mediaViewerBackdropColour];
		me.bottomBar.backgroundColor = [theme scrimColour];
		[me refreshOverlay];
	}];
}

- (void)loadCallMetadata {
	if (!self.groupCallId) return;
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared] groupCall:self.groupCallId completion:^(NSDictionary *call, NSString *error) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (call) me.call = call;
		else if (error.length) me.statusNote = error;
		[me refreshOverlay];
	}];
	[[TGStoryStore shared] liveStoryStreamerForCall:self.groupCallId completion:^(NSDictionary *streamer, NSString *error) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (streamer) {
			me.streamer = streamer;
			[me refreshOverlay];
		}
	}];
}

#pragma mark - local camera preview (pre-broadcast)

- (AVCaptureDevice *)cameraForPosition:(AVCaptureDevicePosition)position {
	for (AVCaptureDevice *d in [AVCaptureDevice devicesWithMediaType:AVMediaTypeVideo]) {
		if (d.position == position) return d;
	}
	return [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
}

- (void)startLocalPreview {
	if (self.previewSession || self.rtmpMode) return;
	AVCaptureDevice *cam = [self cameraForPosition:self.previewPosition];
	AVCaptureDeviceInput *input = cam ? [AVCaptureDeviceInput deviceInputWithDevice:cam error:nil] : nil;
	AVCaptureSession *session = [[AVCaptureSession alloc] init];
	if (!input || ![session canAddInput:input]) {
		self.placeholderLabel.text = TGLocalized(@"Camera unavailable");
		self.placeholderLabel.hidden = NO;
		return;
	}
	[session addInput:input];
	AVCaptureVideoPreviewLayer *layer = [AVCaptureVideoPreviewLayer layerWithSession:session];
	layer.videoGravity = AVLayerVideoGravityResizeAspectFill;
	layer.frame = self.stageContainer.bounds;
	[self.stageContainer.layer insertSublayer:layer atIndex:0];
	self.previewSession = session;
	self.previewLayer = layer;
	self.placeholderLabel.hidden = YES;
	[session startRunning];
}

- (void)stopLocalPreview {
	if (self.previewSession) {
		[self.previewSession stopRunning];
		self.previewSession = nil;
	}
	if (self.previewLayer) {
		[self.previewLayer removeFromSuperlayer];
		self.previewLayer = nil;
	}
}

#pragma mark - video stage

- (void)attachStageView:(UIView *)stageView {
	if (self.activeStageView == stageView) return;
	[self.activeStageView removeFromSuperview];
	self.activeStageView = stageView;
	if (stageView) {
		stageView.frame = self.stageContainer.bounds;
		stageView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		[self.stageContainer insertSubview:stageView atIndex:0];
	}
}

- (void)updateVideoStage {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	if (self.hosting && engine.groupCallId == self.groupCallId && engine.videoBroadcastActive &&
	    engine.videoEngine.localPreviewView) {
		[self stopLocalPreview];
		[self attachStageView:engine.videoEngine.localPreviewView];
		self.placeholderLabel.hidden = YES;
		return;
	}
	if (self.watching && self.segmentPlayer.playing && self.segmentPlayer.videoView) {
		[self stopLocalPreview];
		[self attachStageView:self.segmentPlayer.videoView];
		self.placeholderLabel.hidden = (self.segmentPlayer.segmentsPlayed > 0);
		return;
	}
	if (self.watching && engine.groupCallId == self.groupCallId && engine.videoEngine.remoteVideoView) {
		[self stopLocalPreview];
		[self attachStageView:engine.videoEngine.remoteVideoView];
		self.placeholderLabel.hidden = engine.remoteVideoActive;
		return;
	}
	if (!self.groupCallId && !self.rtmpMode) {
		[self attachStageView:nil];
		[self startLocalPreview];
		return;
	}
	[self attachStageView:nil];
	self.placeholderLabel.hidden = NO;
}

- (void)stopMedia {
	self.hosting = NO;
	self.watching = NO;
	[self.segmentPlayer stop];
	self.segmentPlayer = nil;
	if ([TGGroupCallEngine shared].groupCallId == self.groupCallId && self.groupCallId != 0) {
		[[TGGroupCallEngine shared] stop];
	}
	[self attachStageView:nil];
}

#pragma mark - overlay state

- (void)refreshOverlay {
	TGTheme *theme = [TGTheme shared];
	if (!self.groupCallId) {
		self.liveBadge.text = self.rtmpMode ? @"RTMP" : @"LIVE";
		self.liveBadge.backgroundColor = self.rtmpMode ? [theme accentColour] : [theme destructiveColour];
		self.titleLabel.text = TGLocalized(@"Live Stream");
		self.subtitleLabel.text = self.rtmpMode
				? TGLocalized(@"Stream from OBS or external encoder")
				: ([TGCapabilities canEncodeVideoCall]
						? TGLocalized(@"Ready to broadcast")
						: TGLocalized(@"Audio broadcast (H.264 hardware required for video)"));
		[self.primaryActionButton setTitle:TGLocalized(@"Start Live Stream") forState:UIControlStateNormal];
		self.primaryActionButton.backgroundColor = [theme destructiveColour];
		self.modeButton.backgroundColor = self.rtmpMode ? [theme accentColour] : [theme scrimColour];
		if (self.rtmpMode) {
			self.placeholderLabel.text = TGLocalized(@"RTMP mode\nTap Start Live Stream to get your stream key");
			self.placeholderLabel.hidden = NO;
		}
	} else {
		self.liveBadge.text = @"LIVE";
		self.liveBadge.backgroundColor = [theme destructiveColour];
		NSString *name = self.streamer[@"name"];
		if (!name.length) name = self.call[@"title"];
		self.titleLabel.text = name.length ? name : TGLocalized(@"Live Stream");

		NSMutableArray *sub = [NSMutableArray array];
		NSInteger viewers = [self.call[@"participantCount"] integerValue];
		if (viewers > 0)
			[sub addObject:[NSString stringWithFormat:@"%ld watching", (long)viewers]];
		TGGroupCallEngine *engine = [TGGroupCallEngine shared];
		if (self.segmentPlayer.playing) {
			[sub addObject:self.segmentPlayer.segmentsPlayed > 0
					? TGLocalized(@"Playing") : TGLocalized(@"Buffering...")];
		} else if (engine.groupCallId == self.groupCallId) {
			if (engine.state == TGGroupCallEngineStateConnecting)
				[sub addObject:TGLocalized(@"Connecting...")];
			else if (engine.state == TGGroupCallEngineStateConnected)
				[sub addObject:self.hosting ? TGLocalized(@"Broadcasting") : TGLocalized(@"Connected")];
			else if (engine.state == TGGroupCallEngineStateReconnecting)
				[sub addObject:TGLocalized(@"Reconnecting...")];
			else if (engine.state == TGGroupCallEngineStateFailed)
				[sub addObject:TGLocalized(@"Connection failed")];
		}
		int64_t given = [[TGCallStore shared] starsGivenInCall:self.groupCallId];
		if (given > 0)
			[sub addObject:[NSString stringWithFormat:@"★ %lld", given]];
		if (self.statusNote.length)
			[sub addObject:self.statusNote];
		self.subtitleLabel.text = [sub componentsJoinedByString:@" · "];
		self.placeholderLabel.text = self.subtitleLabel.text.length ? self.subtitleLabel.text : TGLocalized(@"Connecting...");

		[self.primaryActionButton setTitle:TGLocalized(@"Comment...") forState:UIControlStateNormal];
		self.primaryActionButton.backgroundColor = [theme scrimColour];
		self.muteButton.backgroundColor = engine.muted ? [theme destructiveColour] : [theme scrimColour];
		self.speakerButton.backgroundColor = engine.speakerEnabled ? [theme accentColour] : [theme scrimColour];
	}

	[self rebuildCommentsOverlay];
	[self.view setNeedsLayout];
}

- (void)rebuildCommentsOverlay {
	for (UIView *sub in [self.commentsOverlay.subviews copy])
		[sub removeFromSuperview];
	if (!self.groupCallId) {
		self.visibleComments = @[];
		[self layoutCommentsOverlay];
		return;
	}

	NSArray *all = [[TGCallStore shared] groupCallMessageSnapshot:self.groupCallId];
	NSArray *pinned = [TGStreamSegmentPlayer pinnedPaidMessagesFrom:all];
	NSArray *regular = [TGStreamSegmentPlayer regularCommentsFrom:all];

	NSMutableArray *shown = [NSMutableArray array];
	NSInteger pinLimit = MIN((NSInteger)pinned.count, kLiveMaxPinnedShown);
	for (NSInteger i = 0; i < pinLimit; i++)
		[shown addObject:pinned[(NSUInteger)i]];

	NSInteger startIdx = MAX(0, (NSInteger)regular.count - kLiveMaxCommentsShown);
	for (NSInteger i = startIdx; i < (NSInteger)regular.count; i++)
		[shown addObject:regular[(NSUInteger)i]];

	self.visibleComments = shown;
	TGTheme *theme = [TGTheme shared];
	for (NSUInteger i = 0; i < shown.count; i++) {
		NSDictionary *msg = shown[i];
		int64_t stars = [msg[@"paidStarCount"] longLongValue];
		NSString *sender = msg[@"senderName"] ?: TGLocalized(@"Member");
		NSString *text = msg[@"text"] ?: @"";
		NSString *line = stars > 0 && !text.length
				? [NSString stringWithFormat:@" ★ %lld · %@", stars, sender]
				: stars > 0
				? [NSString stringWithFormat:@" ★ %lld · %@: %@", stars, sender, text]
				: [NSString stringWithFormat:@" %@: %@", sender, text];
		UIButton *pill = [UIButton buttonWithType:UIButtonTypeCustom];
		pill.tag = (NSInteger)i;
		pill.backgroundColor = stars <= 0 ? [theme scrimColour]
				: msg[@"colour"] ? TGColourFromRGB([msg[@"colour"] intValue]) : [theme accentColour];
		pill.layer.cornerRadius = TGMetricCornerControl;
		pill.clipsToBounds = YES;
		pill.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
		[pill setTitle:line forState:UIControlStateNormal];
		[pill setTitleColor:[theme onMediaColour] forState:UIControlStateNormal];
		pill.titleLabel.font = TGFontCaption();
		pill.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[pill addTarget:self action:@selector(commentPillTapped:) forControlEvents:UIControlEventTouchUpInside];
		[self.commentsOverlay addSubview:pill];
	}
	[self layoutCommentsOverlay];

	// A pin runs out on its own: look again when the first of them does.
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:_cmd object:nil];
	NSTimeInterval next = 0;
	for (NSDictionary *pin in pinned)
		if ([pin[@"pinnedUntil"] doubleValue] > 0)
			next = next > 0 ? MIN(next, [pin[@"pinnedUntil"] doubleValue]) : [pin[@"pinnedUntil"] doubleValue];
	if (next > 0 && self.view.window)
		[self performSelector:_cmd withObject:nil afterDelay:MAX(1, next - [[NSDate date] timeIntervalSince1970])];
}

#pragma mark - actions

- (void)closeTapped {
	[self stopLocalPreview];
	if (self.groupCallId && (self.watching || self.hosting)) {
		int32_t cid = self.groupCallId;
		[self stopMedia];
		[[TGCallStore shared] leaveGroupCall:cid completion:nil];
	}
	if (self.navigationController && self.navigationController.viewControllers.count > 1)
		[self.navigationController popViewControllerAnimated:YES];
	else if (self.presentingViewController)
		[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)primaryActionTapped {
	if (!self.groupCallId) {
		[self startLiveStory];
	} else {
		int64_t minStars = [self.call[@"paidMessageStarCount"] longLongValue];
		[self composeCommentWithPaidStars:minStars];
	}
}

- (void)toggleRtmpMode {
	self.rtmpMode = !self.rtmpMode;
	if (self.rtmpMode)
		[self stopLocalPreview];
	else
		[self startLocalPreview];
	[self refreshOverlay];
}

- (void)flipCameraTapped {
	if (self.hosting) {
		[[TGGroupCallEngine shared] switchCamera];
		return;
	}
	self.previewPosition = (self.previewPosition == AVCaptureDevicePositionFront)
			? AVCaptureDevicePositionBack : AVCaptureDevicePositionFront;
	[self stopLocalPreview];
	[self startLocalPreview];
}

- (void)toggleMute {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	[engine setMuted:!engine.muted];
	[self refreshOverlay];
}

- (void)toggleSpeaker {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	[engine setSpeaker:!engine.speakerEnabled];
	[self refreshOverlay];
}

- (void)commentPillTapped:(UIButton *)sender {
	NSInteger idx = sender.tag;
	if (idx < 0 || idx >= (NSInteger)self.visibleComments.count) return;
	[self showActionsForComment:self.visibleComments[(NSUInteger)idx]];
}

- (void)starMenuTapped {
	NSArray *titles = @[
		TGLocalized(@"Send Paid Pin"),
		TGLocalized(@"Add 1★ Pending Reaction"),
		TGLocalized(@"Commit Pending Reactions"),
		TGLocalized(@"Cancel Pending Reactions"),
	];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles destructiveIndex:-1
	                 fromView:self.starButton onController:self onChoice:^(NSInteger index) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (index == 0) [me choosePaidPinStars];
		else if (index == 1) [me addPendingReaction];
		else if (index == 2) [me commitPendingReactions];
		else if (index == 3) [me removePendingReactions];
	}];
}

- (void)showMoreMenu {
	NSMutableArray *titles = [NSMutableArray array];
	NSMutableArray *keys = [NSMutableArray array];
	if (self.groupCallId) {
		[titles addObject:TGLocalized(@"Top Members")];
		[keys addObject:@"donors"];
		[titles addObject:TGLocalized(@"Send Message As...")];
		[keys addObject:@"sender"];
	}
	[titles addObject:TGLocalized(@"Get RTMP URL")];
	[keys addObject:@"rtmp"];
	[titles addObject:TGLocalized(@"Replace RTMP URL")];
	[keys addObject:@"replaceRtmp"];
	if (self.groupCallId && (self.hosting || [self.call[@"isOwned"] boolValue])) {
		[titles addObject:TGLocalized(@"End Live Stream")];
		[keys addObject:@"end"];
	}
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles destructiveIndex:-1
	                 fromView:self.moreButton onController:self onChoice:^(NSInteger index) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me || index < 0 || index >= (NSInteger)keys.count) return;
		NSString *key = keys[(NSUInteger)index];
		if ([key isEqualToString:@"donors"]) [me loadTopDonors];
		else if ([key isEqualToString:@"sender"]) [me loadMessageSenders];
		else if ([key isEqualToString:@"rtmp"]) [me loadRtmpUrl];
		else if ([key isEqualToString:@"replaceRtmp"]) [me replaceRtmpUrl];
		else if ([key isEqualToString:@"end"]) [me endLiveStory];
	}];
}

#pragma mark - start, watch and host

- (void)startLiveStory {
	if (self.busy) return;
	self.busy = YES;
	BOOL rtmp = self.rtmpMode;
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] startLiveStoryInChat:self.chatId
										privacy:@"everyone"
										userIds:@[]
								 protectContent:NO
										   rtmp:rtmp
								 enableMessages:YES
							   paidMessageStars:0
									 completion:^(NSDictionary *answer){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		me.busy = NO;
		if (![answer[@"ok"] boolValue]){
			[TGAlertSheet showMessage:answer[@"error"] ?: TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Live Stream") inView:me.view];
			return;
		}
		NSDictionary *story = answer[@"story"] ?: @{};
		me.groupCallId = [answer[@"groupCallId"] intValue];
		me.storyId = [story[@"storyId"] intValue];
		me.statusNote = nil;
		[me loadCallMetadata];
		[me refreshOverlay];
		if (rtmp)
			[me loadRtmpUrl];
		else
			[me startHosting];
	}];
}

- (void)watchLiveStory {
	if (!self.groupCallId || self.busy) return;
	if ([self.call[@"isRtmpStream"] boolValue]) {
		[self startSegmentPlayback];
		return;
	}
	self.busy = YES;
	int32_t audioSourceId = 0;
	NSString *localPayload = nil;
	NSString *prepErr = nil;
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	if (![engine prepareJoinWithVideo:NO audioSourceId:&audioSourceId
	                          payload:&localPayload error:&prepErr]) {
		self.busy = NO;
		self.statusNote = prepErr ?: TGLocalized(@"An error occurred.");
		[self refreshOverlay];
		return;
	}
	[engine setMuted:YES];
	[engine setSpeaker:YES];
	[engine prepareVideoReceiver];

	__weak typeof(self) weakSelf = self;
	engine.onRemoteVideoChanged = ^(BOOL active) {
		[weakSelf updateVideoStage];
	};
	[[TGStoryStore shared] joinLiveStoryCall:self.groupCallId
	                           audioSourceId:audioSourceId
	                                 payload:localPayload
	                                 isMuted:YES
	                          isVideoEnabled:NO
	                              completion:^(NSString *serverPayload, NSString *error) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		me.busy = NO;
		if (!serverPayload.length) {
			[[TGGroupCallEngine shared] stop];
			me.statusNote = error ?: TGLocalized(@"An error occurred.");
			[me refreshOverlay];
			return;
		}
		NSString *startErr = nil;
		if (![[TGGroupCallEngine shared] startWithServerPayload:serverPayload
		                                            groupCallId:me.groupCallId
		                                                  error:&startErr]) {
			[[TGGroupCallEngine shared] stop];
			[me startSegmentPlayback];
			return;
		}
		me.watching = YES;
		me.statusNote = nil;
		[me updateVideoStage];
		[me refreshOverlay];
	}];
}

- (void)startSegmentPlayback {
	[self stopMedia];
	TGStreamSegmentPlayer *player = [[TGStreamSegmentPlayer alloc] init];
	__weak typeof(self) weakSelf = self;
	player.fetchStreams = ^(int32_t cid, void (^done)(NSArray *, NSString *)) {
		[[TGCallStore shared] groupCallStreams:cid completion:done];
	};
	player.fetchSegment = ^(int32_t cid, int64_t offset, NSInteger scale,
	                        NSInteger channelId, NSString *quality,
	                        void (^done)(NSData *, NSString *)) {
		[[TGCallStore shared] groupCallStreamSegment:cid timeOffset:offset scale:scale
		                                   channelId:channelId quality:quality completion:done];
	};
	player.onError = ^(NSString *error) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		me.statusNote = error;
		[me refreshOverlay];
	};
	player.onSegmentPlayed = ^(NSUInteger count) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		me.statusNote = nil;
		[me updateVideoStage];
		if (count == 1 || count % 5 == 0)
			[me refreshOverlay];
	};
	self.segmentPlayer = player;
	self.watching = YES;
	[player startWithGroupCallId:self.groupCallId];
	[self updateVideoStage];
	[self refreshOverlay];
}

- (void)startHosting {
	if (!self.groupCallId || self.busy) return;
	BOOL canVideo = [TGCapabilities canEncodeVideoCall];
	self.busy = YES;
	[self stopLocalPreview];

	int32_t audioSourceId = 0;
	NSString *localPayload = nil;
	NSString *prepErr = nil;
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	if (![engine prepareJoinWithVideo:canVideo audioSourceId:&audioSourceId
	                          payload:&localPayload error:&prepErr]) {
		self.busy = NO;
		[TGAlertSheet showMessage:prepErr ?: TGLocalized(@"An error occurred.")
		                    title:TGLocalized(@"Live Stream") inView:self.view];
		return;
	}
	[engine setMuted:NO];
	[engine setSpeaker:YES];

	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] joinLiveStoryCall:self.groupCallId
	                           audioSourceId:audioSourceId
	                                 payload:localPayload
	                                 isMuted:NO
	                          isVideoEnabled:canVideo
	                              completion:^(NSString *serverPayload, NSString *error) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		me.busy = NO;
		if (!serverPayload.length) {
			[[TGGroupCallEngine shared] stop];
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
			                    title:TGLocalized(@"Live Stream") inView:me.view];
			return;
		}
		NSString *startErr = nil;
		TGGroupCallEngine *eng = [TGGroupCallEngine shared];
		if (![eng startWithServerPayload:serverPayload groupCallId:me.groupCallId error:&startErr]) {
			[eng stop];
			[TGAlertSheet showMessage:startErr ?: TGLocalized(@"An error occurred.")
			                    title:TGLocalized(@"Live Stream") inView:me.view];
			return;
		}
		if (canVideo) {
			if (![eng startVideoBroadcast]) {
				me.statusNote = TGLocalized(@"Camera unavailable; audio only.");
			}
		} else {
			me.statusNote = TGLocalized(@"Audio broadcast only.");
		}
		me.hosting = YES;
		[me updateVideoStage];
		[me refreshOverlay];
	}];
}

- (void)endLiveStory {
	if (!self.groupCallId) return;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Are you sure you want to end this live stream?")
	                    title:TGLocalized(@"End Live Stream")
	                   action:TGLocalized(@"End Live Stream")
	              destructive:YES
	                   inView:self.view
	                onConfirm:^{
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		int32_t cid = me.groupCallId;
		[me stopMedia];
		[[TGCallStore shared] endGroupCall:cid completion:^(BOOL ok, NSString *error) {
			TGLiveStoryViewController *again = weakSelf;
			if (!again) return;
			if (!ok) {
				[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
				                    title:TGLocalized(@"End Live Stream") inView:again.view];
				return;
			}
			again.groupCallId = 0;
			again.call = nil;
			[again closeTapped];
		}];
	}];
}

#pragma mark - comments & paid pins

- (void)composeCommentWithPaidStars:(int64_t)paidStars {
	NSString *title = paidStars > 0
			? [NSString stringWithFormat:@"Paid Pin (%lld ★)", paidStars]
			: TGLocalized(@"Send Comment");
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:title message:nil
	            placeholder:TGLocalized(@"Message") text:nil action:TGLocalized(@"Send")
	                 inView:self.view onSubmit:^(NSString *text) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me || !text.length) return;
		NSInteger limit = [[TGCallStore shared] maxCommentLengthForStars:paidStars owner:me.hosting];
		if (limit > 0 && (NSInteger)text.length > limit) {
			[TGAlertSheet showMessage:TGLocalizedFormat(@"%@ is too long.", TGLocalized(@"Message"))
			                    title:title inView:me.view];
			return;
		}
		[[TGCallStore shared] sendGroupCallMessage:text inCall:me.groupCallId
		                             paidStarCount:paidStars
		                                completion:^(BOOL ok, NSString *error) {
			TGLiveStoryViewController *again = weakSelf;
			if (!again) return;
			if (!ok) {
				[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
				                    title:title inView:again.view];
				return;
			}
			[again rebuildCommentsOverlay];
		}];
	}];
}

- (void)choosePaidPinStars {
	int64_t minStars = MAX(10, [self.call[@"paidMessageStarCount"] longLongValue]);
	NSArray *amounts = @[@(minStars), @(MAX(50, minStars)), @(MAX(100, minStars)), @(MAX(500, minStars))];
	NSMutableArray *titles = [NSMutableArray array];
	for (NSNumber *n in amounts)
		[titles addObject:[NSString stringWithFormat:@"%lld ★", [n longLongValue]]];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles destructiveIndex:-1
	                 fromView:self.starButton onController:self onChoice:^(NSInteger index) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me || index < 0 || index >= (NSInteger)amounts.count) return;
		[me composeCommentWithPaidStars:[amounts[(NSUInteger)index] longLongValue]];
	}];
}

- (void)showActionsForComment:(NSDictionary *)message {
	NSMutableArray *titles = [NSMutableArray arrayWithObject:TGLocalized(@"Copy")];
	NSMutableArray *keys = [NSMutableArray arrayWithObject:@"copy"];
	if ([message[@"canBeDeleted"] boolValue] || [self.call[@"canDeleteMessages"] boolValue]) {
		[titles addObject:TGLocalized(@"Delete Message")];
		[keys addObject:@"delete"];
		[titles addObject:TGLocalized(@"Report Spam")];
		[keys addObject:@"report"];
	}
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenuTitles:titles destructiveIndex:-1
	                 fromView:nil onController:self onChoice:^(NSInteger index) {
		TGLiveStoryViewController *me = weakSelf;
		if (!me || index < 0 || index >= (NSInteger)keys.count) return;
		NSString *key = keys[(NSUInteger)index];
		if ([key isEqualToString:@"copy"]) {
			[UIPasteboard generalPasteboard].string = message[@"text"] ?: @"";
		} else {
			BOOL report = [key isEqualToString:@"report"];
			[[TGCallStore shared] deleteGroupCallMessages:@[message[@"messageId"] ?: @(0)]
			                                       inCall:me.groupCallId reportSpam:report
			                                   completion:^(BOOL ok, NSString *error) {
				if (!ok && weakSelf) {
					[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
					                    title:TGLocalized(@"Delete Message") inView:weakSelf.view];
				}
			}];
		}
	}];
}

#pragma mark - donors, reactions & RTMP

- (void)loadRtmpUrl {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] liveStoryRtmpUrlForChat:self.chatId
										completion:^(NSDictionary *url, NSString *error){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (!url){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
								title:@"RTMP URL" inView:me.view];
			return;
		}
		me.rtmpUrl = url[@"url"] ?: @"";
		me.streamKey = url[@"streamKey"] ?: @"";
		NSString *full = [NSString stringWithFormat:@"%@/%@", me.rtmpUrl, me.streamKey];
		[UIPasteboard generalPasteboard].string = full;
		[TGAlertSheet showMessage:[NSString stringWithFormat:@"URL: %@\nKey: %@\n\nCopied to clipboard.",
		                           me.rtmpUrl, me.streamKey]
		                    title:@"RTMP Stream" inView:me.view];
	}];
}

- (void)replaceRtmpUrl {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:TGLocalized(@"Do you want to revoke the stream key?")
						title:@"Replace RTMP URL"
					   action:TGLocalized(@"Replace")
				  destructive:YES
					   inView:self.view
					onConfirm:^{
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		[[TGStoryStore shared] replaceLiveStoryRtmpUrlForChat:me.chatId
												   completion:^(NSDictionary *url, NSString *error){
			if (!url){
				[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
									title:@"RTMP URL" inView:me.view];
				return;
			}
			me.rtmpUrl = url[@"url"] ?: @"";
			me.streamKey = url[@"streamKey"] ?: @"";
			[UIPasteboard generalPasteboard].string =
					[NSString stringWithFormat:@"%@/%@", me.rtmpUrl, me.streamKey];
			[TGAlertSheet showMessage:TGLocalized(@"Stream key replaced and copied.")
			                    title:@"RTMP Stream" inView:me.view];
		}];
	}];
}

- (void)loadMessageSenders {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] liveStoryAvailableMessageSendersForCall:self.groupCallId
														completion:^(NSArray *senders, NSString *error){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (!senders.count){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Send Message As...") inView:me.view];
			return;
		}
		NSMutableArray *titles = [NSMutableArray array];
		for (NSDictionary *sender in senders)
			[titles addObject:[NSString stringWithFormat:@"%@%@",
					sender[@"name"] ?: TGLocalized(@"Sender"),
					[sender[@"needsPremium"] boolValue] ? @" · Premium" : @""]];
		[TGAlertSheet showChoices:titles title:TGLocalized(@"Send Message As...")
					destructiveIndex:-1 inView:me.view onChoice:^(NSInteger choice){
			if (choice < 0 || choice >= (NSInteger)senders.count)
				return;
			NSDictionary *sender = senders[(NSUInteger)choice];
			[[TGStoryStore shared] setLiveStoryMessageSender:sender
													 forCall:me.groupCallId
												  completion:^(BOOL ok, NSString *why){
				[TGAlertSheet showMessage:ok
						? TGLocalized(@"Saved")
						: (why ?: TGLocalized(@"An error occurred."))
									title:TGLocalized(@"Send Message As...") inView:me.view];
			}];
		}];
	}];
}

- (void)loadTopDonors {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] liveStoryTopDonorsForCall:self.groupCallId
										  completion:^(NSDictionary *donors, NSString *error){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (!donors){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Top Members") inView:me.view];
			return;
		}
		NSMutableArray *lines = [NSMutableArray arrayWithObject:
				[NSString stringWithFormat:@"Total: %@ ★", donors[@"totalStarCount"] ?: @(0)]];
		for (NSDictionary *donor in donors[@"donors"] ?: @[]) {
			[lines addObject:[NSString stringWithFormat:@"%@ — %@ ★",
			                  donor[@"name"] ?: TGLocalized(@"Member"),
			                  donor[@"stars"] ?: @(0)]];
		}
		[TGAlertSheet showMessage:[lines componentsJoinedByString:@"\n"]
		                    title:TGLocalized(@"Top Members") inView:me.view];
	}];
}

- (void)addPendingReaction {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] addPendingLiveStoryReactionInCall:self.groupCallId
													   stars:1
												  completion:^(BOOL ok, NSString *error){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (!ok){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Live Stream Reaction") inView:me.view];
			return;
		}
		me.statusNote = TGLocalized(@"1★ pending");
		[me refreshOverlay];
	}];
}

- (void)commitPendingReactions {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] commitPendingLiveStoryReactionsInCall:self.groupCallId
													  completion:^(BOOL ok, NSString *error){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (!ok){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Live Stream Reaction") inView:me.view];
			return;
		}
		me.statusNote = TGLocalized(@"Reactions sent");
		[me refreshOverlay];
	}];
}

- (void)removePendingReactions {
	__weak typeof(self) weakSelf = self;
	[[TGStoryStore shared] removePendingLiveStoryReactionsInCall:self.groupCallId
													  completion:^(BOOL ok, NSString *error){
		TGLiveStoryViewController *me = weakSelf;
		if (!me) return;
		if (!ok){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.")
								title:TGLocalized(@"Live Stream Reaction") inView:me.view];
			return;
		}
		me.statusNote = nil;
		[me refreshOverlay];
	}];
}

@end

#import "TGMediaViewer.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import "TGMediaPlayerView.h"
#import "TGSoftVideoPlayer.h"

/// The sender turned saving off: no Save, no Share, no forward of this item.
static inline BOOL TGViewerItemLocked(NSDictionary *item) {
	id saveable = item[@"canBeSaved"];
	return [saveable isKindOfClass:NSNumber.class] && ![saveable boolValue];
}

/// iOS 6 with its gloss, whatever the app's own drawn chrome is set to.
static inline BOOL TGViewerIsGlossy(void) {
	return NSFoundationVersionNumber <= NSFoundationVersionNumber_iOS_6_1;
}

@interface TGMediaViewer () <UIScrollViewDelegate, UIGestureRecognizerDelegate,
		UINavigationBarDelegate>
@property (nonatomic, strong) NSArray *items;
@property (nonatomic, assign) NSInteger index;
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) BOOL isAlbum;

@property (nonatomic, strong) TGMediaViewer *self_;   // held up while on screen
@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UIView *backdrop;
@property (nonatomic, strong) UIScrollView *pager;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIView *bottomBar;
@property (nonatomic, strong) UIView *statusPlate;
@property (nonatomic, assign) BOOL statusBarWasHidden;
@property (nonatomic, strong) UILabel *nameLabel;
/// "2 of 5", a tag under the top bar.
@property (nonatomic, strong) UILabel *counterLabel;
@property (nonatomic, strong) UILabel *dateLabel;
/// The system's own bars: on iOS 6 they bring the black gloss, the bevelled Back
/// and the etched glyphs, from 7 the flat ones.
@property (nonatomic, strong) UINavigationBar *navigationBar;
@property (nonatomic, strong) UIBarButtonItem *moreItem;
@property (nonatomic, strong) UIToolbar *toolbar;
/// Under the caption, the scrubber and the strip; from iOS 7 under the toolbar too.
@property (nonatomic, strong) UIView *bottomPlate;
/// Message ids this account may delete, as TDLib answered: @YES or @NO.
@property (nonatomic, strong) NSMutableDictionary *deletable;
@property (nonatomic, strong) UIScrollView *captionScroll;
@property (nonatomic, strong) UILabel *captionLabel;
@property (nonatomic, strong) UIScrollView *thumbStrip;
@property (nonatomic, strong) NSMutableArray *thumbButtons;
@property (nonatomic, assign) BOOL chromeHidden;
/// Where the drag that may dismiss the viewer started, and the page it is
/// carrying. Zero width means no drag is in progress.
@property (nonatomic, assign) CGPoint dragOrigin;
@property (nonatomic, assign) BOOL dragging;

/// The bubble the picture grew from. Weak: the chat owns it, and a cell can be
/// reused or gone by the time the viewer closes. `startIndex` is the page it
/// stands for - the zoom back only makes sense while that page is still up.
@property (nonatomic, weak) UIView *sourceView;
@property (nonatomic, assign) NSInteger startIndex;
@property (nonatomic, assign) BOOL sourceHidden;
@property (nonatomic, assign) BOOL dismissing;
/// Pages whose picture is a thumbnail standing in for the original, so Share
/// and Save do not hand out the blurry copy.
@property (nonatomic, strong) NSMutableSet *placeholderPages;
/// Work in flight per page (poster, original, video file). A counted set,
/// because a video page has the poster and the movie coming at once.
@property (nonatomic, strong) NSCountedSet *loading;

/// One page per item, built lazily: twenty full-size pictures at once is more
/// memory than this device has.
@property (nonatomic, strong) NSMutableDictionary *pages;     // index -> UIView
@property (nonatomic, strong) NSMutableDictionary *originals; // index -> UIImage
@property (nonatomic, strong) NSMutableSet *requested;

/// AVPlayer rather than MPMoviePlayerController, which is a view controller
/// with opinions: it brings its own chrome, its own rotation, and a
/// currentPlaybackTime that seeks to the nearest keyframe, so dragging the
/// scrubber jumped in half-second steps. A layer plays where it is put.
@property (nonatomic, strong) AVPlayer *player;
/// The software player replaces AVPlayer only after the latter refuses a
/// file on a Vintage device. It sits in the same page and uses the same
/// transport buttons.
@property (nonatomic, strong) TGSoftVideoPlayer *softPlayer;
@property (nonatomic, copy) NSString *currentMoviePath;
@property (nonatomic, assign) BOOL triedMovieCopy;
@property (nonatomic, assign) BOOL triedSoftMovie;
@property (nonatomic, strong) AVPlayerLayer *playerLayer;
@property (nonatomic, strong) TGMediaPlayerView *playerView;
@property (nonatomic, assign) NSInteger moviePage;
@property (nonatomic, strong) NSTimer *movieTimer;
@property (nonatomic, assign) BOOL movieLoops;
/// The video the viewer was opened on has had its automatic start.
@property (nonatomic, assign) BOOL openedMovie;
/// What the play button says. The system pauses a player by itself (a call, the
/// home button), and the tick catches the button up.
@property (nonatomic, assign) BOOL shownPlaying;
@property (nonatomic, strong) UISlider *scrubber;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *positionLabel;
/// Back 15 s, play and forward 15 s in the middle of a video.
@property (nonatomic, strong) UIView *transport;
@property (nonatomic, strong) UIButton *backButton;
@property (nonatomic, strong) UIButton *aheadButton;
- (NSDictionary *)currentItem;
- (NSNumber *)currentFileId;
/// There is a file to save: TDLib's, or one of the in-app browser's page.
- (BOOL)currentHasFile;
/// The item's file on disk, or nil. Every page, player and Save goes through here.
- (void)fileOfItem:(NSDictionary *)item completion:(void (^)(NSString *path))done;
- (void)saveCurrent;
- (void)moreTapped;
- (void)shareCurrent;
- (void)forwardCurrent;
- (void)copyCaption;
- (void)addCurrentToDownloads;
- (void)showFileInfo;
- (void)deleteCurrentFromDevice;
- (void)present;
- (void)dismiss;
- (void)dismissWithZoom:(BOOL)zoom;
- (void)toggleMovie;
- (void)startMovieAtPath:(NSString *)path;
- (void)stopMovie;
- (void)refreshChrome;
- (void)layoutBottomBar;
- (BOOL)canDeleteCurrent;
- (void)toggleChrome;
- (void)gotoPage:(NSInteger)idx animated:(BOOL)animated;
- (void)loadPagesAround:(NSInteger)centre;
- (void)beginLoadingPage:(NSInteger)page;
- (void)endLoadingPage:(NSInteger)page;
- (void)showOriginal:(UIImage *)image inPicture:(UIImageView *)picture page:(NSInteger)page;
- (void)fetchOriginalForPage:(NSInteger)page into:(UIImageView *)picture;
- (void)relayoutViewer;
- (void)buildChrome;
- (void)buildThumbStrip;
- (void)updateThumbStripSelection:(BOOL)animated;
- (void)fetchThumbnailForIndex:(NSUInteger)idx into:(UIButton *)btn;
- (void)thumbTapped:(UIButton *)btn;
- (void)fadeChromeText;
- (void)tapAt:(UITapGestureRecognizer *)tap;
- (void)presentShareItems:(NSArray *)items;
- (UIViewController *)hostController;
- (NSNumber *)fileIdForItem:(NSDictionary *)item;
- (void)showStickerPacksOfFile:(NSInteger)fileId;
- (void)runOpenTransition;
- (void)fadeInChrome;
- (void)landedWithGhost:(UIImageView *)ghost thumbnail:(UIImage *)thumb;
- (UIImageView *)closingGhostTarget:(CGRect *)target;
- (void)restoreSource;
- (void)movieFailed;
- (void)movieTicked;
- (void)scrubberMoved;
- (void)movieFinished;
- (void)showVideoFormatAlert;
- (void)startSoftPlaybackAfterFailure;
- (void)startSoftMovieAtPath:(NSString *)path;
- (NSTimeInterval)movieDuration;
- (NSTimeInterval)moviePosition;
- (void)showPlaying:(BOOL)playing;
- (BOOL)moviePlaying;
- (void)seekBy:(NSTimeInterval)seconds;
- (void)setChromeAlpha:(CGFloat)alpha;
- (void)showChromeHidden:(BOOL)hidden;
- (void)refreshTransport;
- (UIScrollView *)currentPage;
@end

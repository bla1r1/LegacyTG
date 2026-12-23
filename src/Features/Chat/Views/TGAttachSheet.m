#import "TGAttachSheet.h"
#import "TGOptions.h"
#import "TGObservers.h"
#import "TGLocalization.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGTextDraw.h"
#import "TGAlertSheet.h"
#import <AssetsLibrary/AssetsLibrary.h>
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGBarItem.h"
#import "TGControls.h"
#import "TGLabel.h"

/// Format a video asset duration in seconds as "0:15" or "1:02:03".
static NSString *TGAttachDurationText(NSTimeInterval duration) {
	NSInteger secs = (NSInteger)llround(MAX(0.0, duration));
	NSInteger h = secs / 3600;
	NSInteger m = (secs % 3600) / 60;
	NSInteger s = secs % 60;
	if (h > 0)
		return [NSString stringWithFormat:@"%ld:%02ld:%02ld", (long)h, (long)m, (long)s];
	return [NSString stringWithFormat:@"%ld:%02ld", (long)m, (long)s];
}

/// The most photos the grid reads. A C array of this size holds the tick
/// order, so ticking a tile never allocates.
enum { kMaxPhotos = 60 };

static const CGFloat kRow          = TGMetricRow;
/// Two thirds of the screen: tall enough for two rows of tiles on a 480 pt
/// iPod, short enough that the chat still shows behind it.
static const CGFloat kSheetShare   = 2.0f / 3.0f;
static const CGFloat kGridGap      = 1.0f;
static const CGFloat kGridColumns  = 3.0f;
static const CGFloat kCameraGlyph  = 32.0f;
/// About two screens of thumbnails. Anything older is read from its asset
/// again, which costs less than the memory on a 256 MB device.
static const NSUInteger kThumbCacheLimit = 24;

static const CGFloat kCaptionBarH  = 40.0f;
static const CGFloat kDurBadgeH    = 16.0f;
static NSString *const kTileIdentifier = @"tile";

#pragma mark - grid tile

/// One square of the grid: a photo/video, or the camera. Opaque all the way down
/// so scrolling composites nothing but the small tick and optional video duration.
@interface TGAttachTile : UICollectionViewCell
@property (nonatomic, strong) UIImageView *photo;
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) UIImageView *check;
@property (nonatomic, strong) UILabel *durationLabel;
- (void)showGlyph:(UIImage *)glyph;
- (void)showPhoto:(UIImage *)photo tick:(UIImage *)tick duration:(NSString *)duration;
- (void)popCheck;
@end

@implementation TGAttachTile

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;
	UIColor *plain = [[TGTheme shared] fileTileColour];
	self.backgroundColor = plain;
	self.contentView.backgroundColor = plain;

	self.photo = [[UIImageView alloc] initWithFrame:CGRectZero];
	self.photo.opaque = YES;
	self.photo.backgroundColor = plain;
	[self.contentView addSubview:self.photo];

	self.glyph = [[UIImageView alloc] initWithFrame:CGRectZero];
	self.glyph.contentMode = UIViewContentModeCenter;
	[self.contentView addSubview:self.glyph];

	self.check = [[UIImageView alloc] initWithFrame:CGRectZero];
	[self.contentView addSubview:self.check];

	self.durationLabel = TGLabelWith(TGLabelMicro, CGRectZero, nil);
	self.durationLabel.font = TGFontMicroStrong();
	self.durationLabel.textColor = [[TGTheme shared] onMediaColour];
	self.durationLabel.backgroundColor = [[TGTheme shared] mediaOverlayColour];
	self.durationLabel.textAlignment = NSTextAlignmentCenter;
	self.durationLabel.layer.cornerRadius = TGMetricCornerSmall;
	self.durationLabel.clipsToBounds = YES;
	self.durationLabel.hidden = YES;
	[self.contentView addSubview:self.durationLabel];
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGRect b = self.contentView.bounds;
	self.photo.frame = b;
	self.glyph.frame = b;
	self.check.frame = CGRectMake(b.size.width - TGMetricAttachTick - TGMetricPadSmall,
			TGMetricPadSmall, TGMetricAttachTick, TGMetricAttachTick);
	if (!self.durationLabel.hidden) {
		CGSize s = TGLineTextSize(self.durationLabel.text ?: @"", self.durationLabel.font);
		CGFloat dw = ceilf(s.width) + TGDoubled(TGMetricPadSmall);
		self.durationLabel.frame = CGRectMake(b.size.width - dw - TGMetricPadSmall,
				b.size.height - kDurBadgeH - TGMetricPadSmall, dw, kDurBadgeH);
	}
}

- (void)showGlyph:(UIImage *)glyph {
	self.photo.image = nil;
	self.photo.hidden = YES;
	self.check.hidden = YES;
	self.durationLabel.hidden = YES;
	self.glyph.hidden = NO;
	self.glyph.image = glyph;
}

- (void)showPhoto:(UIImage *)photo tick:(UIImage *)tick duration:(NSString *)duration {
	self.glyph.hidden = YES;
	self.photo.hidden = NO;
	self.photo.image = photo;
	self.check.hidden = NO;
	self.check.image = tick;
	if (duration.length) {
		self.durationLabel.text = duration;
		self.durationLabel.hidden = NO;
		[self setNeedsLayout];
	} else {
		self.durationLabel.hidden = YES;
	}
}

/// The tick was just added by a tap, so it lands with a small pop. Reused
/// cells get their check without this.
- (void)popCheck {
	CAKeyframeAnimation *pop = [CAKeyframeAnimation animationWithKeyPath:@"transform.scale"];
	pop.values = @[@0.6f, @1.1f, @1.0f];
	pop.duration = TGAnimationDurationNormal;
	[self.check.layer addAnimation:pop forKey:@"tickPop"];
}

- (void)prepareForReuse {
	[super prepareForReuse];
	self.photo.image = nil;
	self.durationLabel.hidden = YES;
	// The reused cell must not carry on popping its previous photo's tick.
	[self.check.layer removeAnimationForKey:@"tickPop"];
}

@end

#pragma mark - sheet

@interface TGAttachSheet () <UICollectionViewDataSource, UICollectionViewDelegate, UITextFieldDelegate>
@property (nonatomic, strong) UIView *sheetCard;
@property (nonatomic, strong) UICollectionView *grid;
@property (nonatomic, strong) UINavigationItem *header;
@property (nonatomic, strong) UIButton *albumButton;
@property (nonatomic, strong) UIView *captionBar;
@property (nonatomic, strong) UITextField *captionField;
@property (nonatomic, strong) UIToolbar *toolbar;
@property (nonatomic, strong) UIBarButtonItem *timerItem;
@property (nonatomic, strong) UIBarButtonItem *optionsItem;
@property (nonatomic, assign) BOOL selectedViewOnce;
@property (nonatomic, assign) NSInteger selectedTimerSeconds;
@property (nonatomic, assign) BOOL sendAsFile;
@property (nonatomic, assign) BOOL sendWithSpoiler;
@property (nonatomic, assign) NSInteger paidStars;
@property (nonatomic, strong) NSArray *choiceItems;
@property (nonatomic, strong) UIBarButtonItem *sendItem;
@property (nonatomic, strong) UILabel *message;
/// Holds the assets alive: an ALAsset is only valid while its library is.
@property (nonatomic, strong) ALAssetsLibrary *library;
@property (nonatomic, strong) NSMutableArray *albums;
@property (nonatomic, assign) NSUInteger selectedAlbumIndex;
@property (nonatomic, strong) NSArray *assets;
/// Keyed by the asset itself. Cleared with the sheet.
@property (nonatomic, strong) NSCache *thumbs;
/// The round tick bitmaps, 0 for the empty ring and n for the filled one
/// numbered n. Drawn on first use, so a sheet that ticks three photos draws four.
@property (nonatomic, strong) NSMutableArray *ticks;
@property (nonatomic, strong) UIImage *cameraGlyph;
@end

@implementation TGAttachSheet {
	/// Tick position of each asset, 0 when it is not ticked.
	NSInteger _order[kMaxPhotos];
	NSInteger _ticked;
	CGFloat _tile;
	CGFloat _gridTop;
	CGFloat _gridHeight;
	BOOL _closing;
}

+ (TGAttachSheet *)showInView:(UIView *)view {
	TGAttachSheet *sheet = [TGAttachSheet sheetForView:view];
	[sheet present];
	// The library answers on the main thread and opening a group is not free,
	// so it waits for the slide-up to finish instead of stuttering it.
	__weak TGAttachSheet *weakSheet = sheet;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
			(int64_t)(TGAnimationDurationMedium * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		[weakSheet loadRecentPhotos];
	});
	return sheet;
}

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (!self)
		return nil;
	self.thumbs = [[NSCache alloc] init];
	self.thumbs.countLimit = kThumbCacheLimit;
	self.ticks = [NSMutableArray arrayWithCapacity:(NSUInteger)kMaxPhotos + 1];
	for (NSUInteger i = 0; i <= (NSUInteger)kMaxPhotos; i++)
		[self.ticks addObject:[NSNull null]];

	CGFloat cardH = floorf(self.bounds.size.height * kSheetShare);
	UIView *card = [self addCardOfHeight:cardH edgeToEdge:YES];
	self.sheetCard = card;
	CGFloat w = card.bounds.size.width;

	[self addHeaderToCard:card width:w];

	_tile = floorf((w - TGDoubled(kGridGap)) / kGridColumns);
	_gridTop = kRow;
	_gridHeight = cardH - TGDoubled(kRow);
	[self addGridToCard:card width:w];

	[self addCaptionBarToCard:card frame:CGRectMake(0, cardH - kRow - kCaptionBarH, w, kCaptionBarH)];
	[self addToolbarToCard:card frame:CGRectMake(0, cardH - kRow, w, kRow)];

	__weak typeof(self) weakSelf = self;
	[TGObservers observe:UIKeyboardWillShowNotification owner:self usingBlock:^(NSNotification *note){
		TGAttachSheet *me = weakSelf;
		if (!me || me->_closing) return;
		CGRect kb = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
		CGRect local = [me convertRect:kb fromView:nil];
		CGFloat kh = MAX(0.0f, CGRectGetMaxY(me.bounds) - CGRectGetMinY(local));
		me.bottomInset = kh;
	}];
	[TGObservers observe:UIKeyboardWillHideNotification owner:self usingBlock:^(NSNotification *note){
		TGAttachSheet *me = weakSelf;
		if (!me || me->_closing) return;
		me.bottomInset = 0.0f;
	}];
	return self;
}

#pragma mark - building

/// The system's own bars, top and bottom: they are glass on iOS 6 and flat from
/// iOS 7 with nothing here having to know which.
- (void)addHeaderToCard:(UIView *)card width:(CGFloat)w {
	UINavigationBar *bar = [[UINavigationBar alloc] initWithFrame:CGRectMake(0, 0, w, kRow)];
	[[TGTheme shared] styleNavigationBar:bar];
	self.header = [[UINavigationItem alloc] initWithTitle:TGLocalized(@"Recent")];
	self.header.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(dismiss)];
	self.albumButton = TGTextButton(TGLocalized(@"Recent"), TGFontHeader(),
			self, @selector(albumTitleTapped));
	self.albumButton.frame = CGRectMake(0, 0, TGMetricShareTitleWidth, kRow);
	[self.albumButton setTitleColor:[[TGTheme shared] barTitleColour] forState:UIControlStateNormal];
	self.header.titleView = self.albumButton;
	bar.items = @[self.header];
	[card addSubview:bar];
}

- (void)addCaptionBarToCard:(UIView *)card frame:(CGRect)frame {
	TGTheme *theme = [TGTheme shared];
	self.captionBar = [[UIView alloc] initWithFrame:frame];
	self.captionBar.backgroundColor = [theme inputBarColour];
	self.captionBar.hidden = YES;

	UIView *hair = [[UIView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, TGMetricHairline)];
	hair.backgroundColor = [theme separatorColour];
	[self.captionBar addSubview:hair];

	UIView *well = [[UIView alloc] initWithFrame:CGRectMake(TGMetricPad, TGMetricPadSmall,
			frame.size.width - TGDoubled(TGMetricPad), frame.size.height - TGDoubled(TGMetricPadSmall))];
	well.backgroundColor = [theme cardBackgroundColour];
	well.layer.cornerRadius = TGMetricCornerMedium;
	well.layer.borderWidth = TGMetricHairline;
	well.layer.borderColor = [theme separatorColour].CGColor;
	[self.captionBar addSubview:well];

	self.captionField = TGKeyCatcher(UIKeyboardTypeDefault, nil, NULL);
	self.captionField.frame = CGRectInset(well.bounds, TGMetricPad, 0);
	self.captionField.font = TGFontBody();
	self.captionField.textColor = [theme primaryTextColour];
	self.captionField.backgroundColor = [UIColor clearColor];
	self.captionField.placeholder = TGLocalized(@"Add a caption...");
	self.captionField.returnKeyType = UIReturnKeySend;
	self.captionField.delegate = self;
	[well addSubview:self.captionField];

	[card addSubview:self.captionBar];
}

- (void)addGridToCard:(UIView *)card width:(CGFloat)w {
	UICollectionViewFlowLayout *layout = [[UICollectionViewFlowLayout alloc] init];
	layout.itemSize = CGSizeMake(_tile, _tile);
	layout.minimumInteritemSpacing = kGridGap;
	layout.minimumLineSpacing = kGridGap;
	layout.scrollDirection = UICollectionViewScrollDirectionVertical;

	self.grid = [[UICollectionView alloc] initWithFrame:CGRectMake(0, _gridTop, w, _gridHeight)
								   collectionViewLayout:layout];
	self.grid.backgroundColor = [[TGTheme shared] cardBackgroundColour];
	self.grid.opaque = YES;
	self.grid.dataSource = self;
	self.grid.delegate = self;
	self.grid.scrollsToTop = NO;
	[self.grid registerClass:[TGAttachTile class] forCellWithReuseIdentifier:kTileIdentifier];
	[card addSubview:self.grid];

	self.cameraGlyph = [TGIcons glyphNamed:@"camera"
									colour:[[TGTheme shared] accentColour]
									  side:kCameraGlyph];
}

- (UIBarButtonItem *)itemWithGlyph:(NSString *)glyph choice:(TGAttachChoice)choice label:(NSString *)label {
	UIBarButtonItem *item = [TGBarItem itemWithGlyph:glyph label:label
			target:self action:@selector(choiceTapped:)];
	item.tag = (NSInteger)choice;
	return item;
}

- (void)addToolbarToCard:(UIView *)card frame:(CGRect)frame {
	self.toolbar = [[UIToolbar alloc] initWithFrame:frame];
	TGTheme *theme = [TGTheme shared];
	self.toolbar.barStyle = [theme isDark] ? UIBarStyleBlack : UIBarStyleDefault;
	if ([self.toolbar respondsToSelector:@selector(setBarTintColor:)]){
		self.toolbar.barTintColor = [theme barColour];
		self.toolbar.translucent = NO;
		self.toolbar.tintColor = [theme barButtonColour];
	} else {
		self.toolbar.tintColor = [theme barColour];
	}
	UIBarButtonItem *(^gap)(void) = ^{
		return [TGBarItem flexibleSpace];
	};
	UIBarButtonItem *more = [TGBarItem itemWithRole:TGBarRoleMore
			target:self action:@selector(moreTapped)];
	self.choiceItems = @[gap(),
			[self itemWithGlyph:@"gallery" choice:TGAttachChoiceGallery label:TGLocalized(@"Gallery")], gap(),
			[self itemWithGlyph:@"folder" choice:TGAttachChoiceDocument label:TGLocalized(@"File")], gap(),
			[self itemWithGlyph:@"location" choice:TGAttachChoiceLocation label:TGLocalized(@"Location")], gap(),
			[self itemWithGlyph:@"contacts" choice:TGAttachChoiceContact label:TGLocalized(@"Contact")], gap(),
			more, gap()];
	self.timerItem = [TGBarItem itemWithTitle:TGLocalized(@"Timer") primary:NO
			target:self action:@selector(timerTapped)];
	self.optionsItem = [TGBarItem itemWithTitle:TGLocalized(@"Options") primary:NO
			target:self action:@selector(sendOptionsTapped)];
	self.sendItem = [TGBarItem itemWithTitle:TGLocalized(@"Send") primary:YES
			target:self action:@selector(sendSelected)];
	self.toolbar.items = self.choiceItems;
	[card addSubview:self.toolbar];
}

/// The rest of the choices, in the system's own list.
- (void)moreTapped {
	UIView *host = self.superview;
	void (^onChoice)(TGAttachChoice) = self.onChoice;
	// File lives in the main toolbar; More holds the secondary attachment types.
	NSMutableArray *titles = [@[
		TGLocalized(@"Music"),
		TGLocalized(@"Poll"),
		TGLocalized(@"Checklist"),
		TGLocalized(@"Article"),
		TGLocalized(@"Add Quick Reply"),
		TGLocalized(@"Stake"),
		TGLocalized(@"Ephemeral Message"),
	] mutableCopy];
	NSMutableArray *rest = [@[
		@(TGAttachChoiceAudio),
		@(TGAttachChoicePoll),
		@(TGAttachChoiceChecklist),
		@(TGAttachChoiceArticle),
		@(TGAttachChoiceQuickReply),
		@(TGAttachChoiceDice),
		@(TGAttachChoiceEphemeral),
	] mutableCopy];
	if (self.hidesPoll){
		[titles removeObjectAtIndex:1];
		[rest removeObjectAtIndex:1];
	}
	NSMutableArray *bots = [NSMutableArray array];
	for (NSDictionary *bot in self.attachmentBots) {
		if (![bot[@"showInAttachmentMenu"] boolValue])
			continue;
		NSString *name = bot[@"name"];
		if ([name isKindOfClass:NSString.class] && name.length) {
			[titles addObject:name];
			[bots addObject:bot];
		}
	}
	NSInteger restCount = (NSInteger)rest.count;
	void (^onBot)(NSDictionary *) = [self.onAttachmentBot copy];
	[self dismiss];
	[TGAlertSheet showChoices:titles
						title:nil destructiveIndex:-1 inView:host onChoice:^(NSInteger choice){
		if (choice >= 0 && choice < restCount) {
			if (onChoice)
				onChoice((TGAttachChoice)[rest[(NSUInteger)choice] integerValue]);
		} else if (choice >= restCount && choice - restCount < (NSInteger)bots.count) {
			if (onBot)
				onBot(bots[(NSUInteger)(choice - restCount)]);
		}
	}];
}

- (void)timerTapped {
	UIView *host = self.superview ?: self;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:@[
			TGLocalized(@"Off"),
			TGLocalized(@"View Once"),
			@"10 s", @"30 s", @"1 min"
		]
						title:nil
			 destructiveIndex:-1
					   inView:host
					 onChoice:^(NSInteger index){
		TGAttachSheet *me = weakSelf;
		if (!me || index < 0)
			return;
		me.selectedViewOnce = (index > 0);
		me.selectedTimerSeconds = index == 2 ? 10 : (index == 3 ? 30 : (index == 4 ? 60 : 0));
		NSString *label = index == 0 ? TGLocalized(@"Timer")
				: (index == 1 ? @"1x"
				: (index == 2 ? @"10 s"
				: (index == 3 ? @"30 s" : @"1 min")));
		me.timerItem.title = label;
	}];
}

- (void)sendOptionsTapped {
	UIView *host = self.superview ?: self;
	__weak typeof(self) weakSelf = self;
	NSString *fileChoice = self.sendAsFile
			? TGLocalized(@"Send as Photo")
			: TGLocalized(@"Send Without Compression");
	NSMutableArray *choices = [NSMutableArray arrayWithObject:fileChoice];
	if (!self.sendAsFile) {
		[choices addObject:(self.sendWithSpoiler
				? TGLocalized(@"Remove Spoiler")
				: TGLocalized(@"Hide with Spoiler"))];
		if (self.allowsPaid)
			[choices addObject:self.paidStars ? TGLocalized(@"Edit Price") : TGLocalized(@"Make This Content Paid")];
	}
	[TGAlertSheet showChoices:choices
						title:nil
			 destructiveIndex:-1
					   inView:host
					 onChoice:^(NSInteger index){
		TGAttachSheet *me = weakSelf;
		if (!me || index < 0)
			return;
		if (index == 0) {
			me.sendAsFile = !me.sendAsFile;
			if (me.sendAsFile){
				me.sendWithSpoiler = NO;
				me.paidStars = 0;
			}
		} else if (index == 1 && !me.sendAsFile) {
			me.sendWithSpoiler = !me.sendWithSpoiler;
		} else if (index == 2) {
			[me askPrice];
			return;
		}
		[me showOptions];
	}];
}

- (void)showOptions {
	NSString *price = [NSString stringWithFormat:@"%ld", (long)self.paidStars];
	self.optionsItem.title = self.sendAsFile ? TGLocalized(@"File")
			: self.paidStars ? TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", price, self.paidStars)
			: self.sendWithSpoiler ? TGLocalized(@"Spoiler") : TGLocalized(@"Options");
}

/// 0 or an empty field makes the media free again.
- (void)askPrice {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:TGLocalized(@"Paid Content")
					message:TGLocalized(@"Users will have to transfer this amount of Stars to your channel in order to view this media.")
				placeholder:TGLocalized(@"Stars to Unlock")
					   text:self.paidStars ? [NSString stringWithFormat:@"%ld", (long)self.paidStars] : nil
					 action:TGLocalized(@"Make This Media Paid")
					 inView:self.superview ?: self onSubmit:^(NSString *text){
		TGAttachSheet *me = weakSelf;
		me.paidStars = (NSInteger)MIN(MAX(0, [text longLongValue]), TGOptionInteger("paid_media_message_star_count_max", 10000));
		[me showOptions];
	}];
}

- (void)albumTitleTapped {
	if (_ticked > 0 || self.albums.count <= 1)
		return;
	NSMutableArray *names = [NSMutableArray arrayWithCapacity:self.albums.count];
	for (ALAssetsGroup *g in self.albums) {
		NSString *name = [g valueForProperty:ALAssetsGroupPropertyName] ?: TGLocalized(@"Recent");
		[names addObject:[NSString stringWithFormat:@"%@ (%ld)", name, (long)g.numberOfAssets]];
	}
	UIView *host = self.superview ?: self;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:names title:nil destructiveIndex:-1 inView:host onChoice:^(NSInteger idx){
		TGAttachSheet *me = weakSelf;
		if (!me || idx < 0 || idx >= (NSInteger)me.albums.count)
			return;
		me.selectedAlbumIndex = (NSUInteger)idx;
		[me loadAssetsFromAlbum:me.albums[(NSUInteger)idx]];
	}];
}

- (NSString *)currentAlbumTitle {
	if (self.selectedAlbumIndex < self.albums.count) {
		ALAssetsGroup *g = self.albums[self.selectedAlbumIndex];
		NSString *name = [g valueForProperty:ALAssetsGroupPropertyName];
		if (name.length)
			return self.albums.count > 1 ? [name stringByAppendingString:@" ▾"] : name;
	}
	return TGLocalized(@"Recent");
}

/// What the bars say follows what is ticked: a count for a title, caption bar
/// above the toolbar, and Send where the choices were.
- (void)refreshBarsWithAdded:(BOOL)added {
	self.sendItem.title = TGLocalizedFormat(@"Send %@", @(_ticked));
	NSString *barTitle = _ticked ? TGLocalizedFormat(@"%@ Selected", @(_ticked))
								 : [self currentAlbumTitle];
	[self.albumButton setTitle:barTitle forState:UIControlStateNormal];
	self.albumButton.userInteractionEnabled = (_ticked == 0 && self.albums.count > 1);

	BOOL showCaption = _ticked > 0;
	self.captionBar.hidden = !showCaption;
	CGRect gf = self.grid.frame;
	gf.size.height = _gridHeight - (showCaption ? kCaptionBarH : 0.0f);
	self.grid.frame = gf;

	if (_ticked == 1) {
		NSMutableArray *items = [NSMutableArray arrayWithObject:[TGBarItem flexibleSpace]];
		if (self.allowsSelfDestruct) {
			[items addObject:self.timerItem];
			[items addObject:[TGBarItem flexibleSpace]];
		}
		[items addObject:self.optionsItem];
		[items addObject:[TGBarItem flexibleSpace]];
		[items addObject:self.sendItem];
		[items addObject:[TGBarItem flexibleSpace]];
		[self.toolbar setItems:items animated:YES];
	} else if (_ticked > 1) {
		self.selectedViewOnce = NO;
		self.selectedTimerSeconds = 0;
		self.timerItem.title = TGLocalized(@"Timer");
		[self.toolbar setItems:@[[TGBarItem flexibleSpace], self.optionsItem,
				[TGBarItem flexibleSpace], self.sendItem, [TGBarItem flexibleSpace]] animated:YES];
	} else if (!added && _ticked == 0){
		[self.captionField resignFirstResponder];
		self.captionField.text = @"";
		self.selectedViewOnce = NO;
		self.selectedTimerSeconds = 0;
		self.sendAsFile = NO;
		self.sendWithSpoiler = NO;
		self.paidStars = 0;
		self.timerItem.title = TGLocalized(@"Timer");
		self.optionsItem.title = TGLocalized(@"Options");
		[self.toolbar setItems:self.choiceItems animated:YES];
	}
}

/// The check in a tile's corner as a bitmap, so a tile with one costs a blit
/// and not a layer with a corner radius.
- (UIImage *)tickForPosition:(NSInteger)position {
	if (position < 0 || position > kMaxPhotos)
		position = 0;
	id cached = self.ticks[position];
	if (cached != [NSNull null])
		return cached;

	TGTheme *theme = [TGTheme shared];
	CGFloat side = TGMetricAttachTick;
	CGFloat stroke = TGMetricBorderMedium;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	UIBezierPath *disc = [UIBezierPath bezierPathWithOvalInRect:
			CGRectInset(CGRectMake(0, 0, side, side), TGHalf(stroke), TGHalf(stroke))];
	// The empty ring is dimmed inside so it shows on a white photo too.
	UIColor *fill = position ? [theme accentColour] : [theme scrimColour];
	[fill setFill];
	[disc fill];
	[[theme onMediaColour] setStroke];
	disc.lineWidth = stroke;
	[disc stroke];
	if (position){
		NSString *number = [NSString stringWithFormat:@"%ld", (long)position];
		UIFont *font = TGFontMicroStrong();
		CGSize size = TGLineTextSize(number, font);
		TGDrawText(number, CGRectMake(0, TGCenteredOrigin(side, size.height), side, size.height),
				font, [theme onAccentColour], NSTextAlignmentCenter, nil);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	self.ticks[position] = image;
	return image;
}

#pragma mark - life

- (void)dismiss {
	_closing = YES;
	[super dismiss];
}

/// The sheet is gone from the screen: hand back the thumbnails and the
/// library. Done here and not in -dismiss because TGSheet can also drop a sheet
/// without the animation.
- (void)didMoveToWindow {
	[super didMoveToWindow];
	if (self.window)
		return;
	_closing = YES;
	self.grid.dataSource = nil;
	self.grid.delegate = nil;
	[self.thumbs removeAllObjects];
	self.assets = nil;
	self.library = nil;
}

#pragma mark - recent photos

- (void)loadRecentPhotos {
	if (_closing)
		return;
	self.library = [[ALAssetsLibrary alloc] init];
	self.albums = [NSMutableArray array];
	NSMutableArray *groups = [NSMutableArray array];
	__block BOOL finished = NO;
	__weak typeof(self) weakSelf = self;
	void (^finish)(BOOL) = ^(BOOL denied){
		if (finished)
			return;
		finished = YES;
		dispatch_async(dispatch_get_main_queue(), ^{
			TGAttachSheet *me = weakSelf;
			if (!me || me->_closing) return;
			if (denied) {
				[me libraryDidRead:@[] denied:YES];
				return;
			}
			// Put Saved Photos / Camera Roll first.
			NSMutableArray *ordered = [NSMutableArray array];
			for (ALAssetsGroup *g in groups) {
				if ([[g valueForProperty:ALAssetsGroupPropertyType] unsignedIntegerValue] == ALAssetsGroupSavedPhotos)
					[ordered insertObject:g atIndex:0];
				else
					[ordered addObject:g];
			}
			me.albums = ordered;
			me.selectedAlbumIndex = 0;
			if (ordered.count)
				[me loadAssetsFromAlbum:ordered[0]];
			else
				[me libraryDidRead:@[] denied:NO];
		});
	};
	[self.library enumerateGroupsWithTypes:ALAssetsGroupAll usingBlock:^(ALAssetsGroup *group, BOOL *stop){
		if (!group){
			finish(NO);
			return;
		}
		[group setAssetsFilter:[ALAssetsFilter allAssets]];
		if (group.numberOfAssets > 0)
			[groups addObject:group];
	} failureBlock:^(NSError *error){
		finish(YES);
	}];
}

- (void)loadAssetsFromAlbum:(ALAssetsGroup *)group {
	NSMutableArray *found = [NSMutableArray array];
	[group setAssetsFilter:[ALAssetsFilter allAssets]];
	[group enumerateAssetsWithOptions:NSEnumerationReverse usingBlock:^(ALAsset *asset, NSUInteger index, BOOL *stopAssets){
		if (!asset)
			return;
		[found addObject:asset];
		if (found.count >= (NSUInteger)kMaxPhotos)
			*stopAssets = YES;
	}];
	memset(_order, 0, sizeof(_order));
	_ticked = 0;
	[self.thumbs removeAllObjects];
	[self.albumButton setTitle:[self currentAlbumTitle] forState:UIControlStateNormal];
	self.albumButton.userInteractionEnabled = (self.albums.count > 1);
	[self libraryDidRead:found denied:NO];
}

- (void)libraryDidRead:(NSArray *)found denied:(BOOL)denied {
	if (_closing)
		return;
	self.assets = found;
	[self.grid reloadData];
	if (denied)
		[self showMessage:TGLocalized(@"Allow Access")];
	else if (!found.count)
		[self showMessage:TGLocalized(@"None")];
	else if (self.message) {
		[self.message removeFromSuperview];
		self.message = nil;
	}
}

/// One line under the camera tile, where the photos would have been.
- (void)showMessage:(NSString *)text {
	CGFloat top = _gridTop + _tile + kGridGap;
	self.message = TGLabelWith(TGLabelSubhead, CGRectMake(TGMetricPadLarge, top,
			self.grid.bounds.size.width - TGDoubled(TGMetricPadLarge),
			_gridTop + _gridHeight - top), nil);
	self.message.text = text;
	self.message.numberOfLines = 1;
	self.message.textAlignment = NSTextAlignmentCenter;
	[self.grid.superview addSubview:self.message];
}

- (UIImage *)thumbnailOfAsset:(ALAsset *)asset {
	UIImage *image = [self.thumbs objectForKey:asset];
	if (image)
		return image;
	// asset.thumbnail is already square and decoded, so the tile scales it as
	// it is and nothing is cropped or redrawn here.
	CGImageRef thumb = asset.thumbnail;
	if (!thumb)
		return nil;
	image = [UIImage imageWithCGImage:thumb];
	[self.thumbs setObject:image forKey:asset];
	return image;
}

#pragma mark - collection view

- (NSInteger)collectionView:(UICollectionView *)view numberOfItemsInSection:(NSInteger)section {
	return 1 + (NSInteger)MIN(self.assets.count, (NSUInteger)kMaxPhotos);
}

- (UICollectionViewCell *)collectionView:(UICollectionView *)view cellForItemAtIndexPath:(NSIndexPath *)indexPath {
	TGAttachTile *tile = [view dequeueReusableCellWithReuseIdentifier:kTileIdentifier
														 forIndexPath:indexPath];
	if (indexPath.item == 0){
		[tile showGlyph:self.cameraGlyph];
		return tile;
	}
	NSInteger index = indexPath.item - 1;
	ALAsset *asset = self.assets[index];
	NSString *dur = nil;
	if ([[asset valueForProperty:ALAssetPropertyType] isEqualToString:ALAssetTypeVideo]) {
		id rawDur = [asset valueForProperty:ALAssetPropertyDuration];
		if ([rawDur isKindOfClass:NSNumber.class])
			dur = TGAttachDurationText([rawDur doubleValue]);
	}
	[tile showPhoto:[self thumbnailOfAsset:asset]
			   tick:[self tickForPosition:_order[index]]
		   duration:dur];
	return tile;
}

- (void)collectionView:(UICollectionView *)view didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
	// Selection here is the sheet's own list, which has an order; UIKit's
	// selected state has none, so it is undone at once.
	[view deselectItemAtIndexPath:indexPath animated:NO];
	if (indexPath.item == 0){
		[self finishWithChoice:TGAttachChoiceCamera];
		return;
	}
	[self toggleAssetAtIndex:indexPath.item - 1];
}

- (void)toggleAssetAtIndex:(NSInteger)index {
	if (index < 0 || index >= kMaxPhotos || index >= (NSInteger)self.assets.count)
		return;
	BOOL added = NO;
	if (_order[index]){
		// Everything ticked after it moves up one, so the numbers read 1..n
		// with no gap, which is also the order the album goes out in.
		NSInteger removed = _order[index];
		_order[index] = 0;
		for (NSInteger i = 0; i < kMaxPhotos; i++){
			if (_order[i] > removed)
				_order[i]--;
		}
		_ticked--;
	} else {
		_order[index] = ++_ticked;
		added = YES;
	}

	for (TGAttachTile *tile in [self.grid visibleCells]){
		NSIndexPath *path = [self.grid indexPathForCell:tile];
		if (path && path.item > 0){
			tile.check.image = [self tickForPosition:_order[path.item - 1]];
			if (added && path.item - 1 == index)
				[tile popCheck];
		}
	}

	[self refreshBarsWithAdded:added];
}

#pragma mark - actions

- (void)choiceTapped:(UIBarButtonItem *)item {
	[self finishWithChoice:(TGAttachChoice)item.tag];
}

- (void)finishWithChoice:(TGAttachChoice)choice {
	void (^onChoice)(TGAttachChoice) = self.onChoice;
	[self dismiss];
	if (onChoice)
		onChoice(choice);
}

/// The screen-sized rendition of every ticked tile, in the order they were
/// ticked. It is already rotated upright and is what Telegram compresses a
/// photo down to anyway. Reading them is not instant, which is why it happens
/// on the tap that sends and not on each tick.
- (void)sendSelected {
	NSMutableArray *images = [NSMutableArray array];
	for (NSInteger position = 1; position <= _ticked; position++){
		for (NSInteger i = 0; i < kMaxPhotos && i < (NSInteger)self.assets.count; i++){
			if (_order[i] != position)
				continue;
			ALAsset *asset = self.assets[i];
			CGImageRef full = asset.defaultRepresentation.fullScreenImage;
			if (full)
				[images addObject:[UIImage imageWithCGImage:full]];
			break;
		}
	}
	void (^onSendSelection)(NSArray *, NSString *, BOOL, NSInteger, BOOL, BOOL) = self.onSendSelection;
	void (^onPhotos)(NSArray *) = self.onPhotos;
	void (^onPhoto)(UIImage *) = self.onPhoto;
	void (^onPhotoWithTimer)(UIImage *, BOOL, NSInteger) = self.onPhotoWithTimer;
	NSString *caption = [self.captionField.text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (!caption.length)
		caption = nil;
	void (^onSendPaid)(NSArray *, NSString *, NSInteger) = self.onSendPaid;
	NSInteger paidStars = self.paidStars;
	BOOL viewOnce = self.selectedViewOnce;
	NSInteger seconds = self.selectedTimerSeconds;
	BOOL asFile = self.sendAsFile;
	BOOL hasSpoiler = self.sendWithSpoiler && !asFile;
	[self.captionField resignFirstResponder];
	[self dismiss];
	if (!images.count)
		return;
	if (paidStars && onSendPaid) {
		onSendPaid(images, caption, paidStars);
		return;
	}
	if (onSendSelection) {
		onSendSelection(images, caption, viewOnce, seconds, asFile, hasSpoiler);
		return;
	}
	// One picture is a picture, not an album of one.
	if (images.count == 1 && onPhotoWithTimer)
		onPhotoWithTimer(images[0], viewOnce, seconds);
	else if (images.count == 1 && onPhoto)
		onPhoto(images[0]);
	else if (onPhotos)
		onPhotos(images);
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
	[textField resignFirstResponder];
	if (_ticked > 0)
		[self sendSelected];
	return YES;
}

- (void)dealloc {
	_captionField.delegate = nil;
}

@end

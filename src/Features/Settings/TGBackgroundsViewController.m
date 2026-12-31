//
// TGBackgroundsViewController.m - the chat wallpaper gallery.
//
// The official screen is two actions, a footer, then the account's installed
// backgrounds as a square-tile grid. The thumbnails are baked once: a pattern
// is its fill plus the pattern image, a photo is the downloaded picture.
//
#import "TGBackgroundsViewController.h"
#import "TGBackgroundEditorViewController.h"
#import "TGBackgroundStore.h"
#import "TGAlertSheet.h"
#import "TGSettingsFormatting.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGRows.h"
#import "TGGridRowCell.h"
#import "TGBarItem.h"
#import "TGPresent.h"
#import "TGMediaStore.h"
#import "TGMessageStore.h"
#import "TGWallpaperPreviewController.h"
#import "TGPerformLater.h"
#import <QuartzCore/QuartzCore.h>

/// The current theme's wallpaper is the first cell in the gallery, the way
/// official shows the active background before the collection.
static NSDictionary *TGBThemeWallpaperItem(void) {
	NSString *name = [[TGTheme shared] importedName];
	return @{
		@"id" : @"theme-wallpaper",
		@"title" : name.length ? name : @"Classic",
		@"themeWallpaper" : @YES,
	};
}

/// TDLib's RGB integer as a colour. This is server data - the colour Telegram
/// itself draws the wallpaper with - not a design token.
static UIColor *TGBackgroundColour(NSInteger rgb) {
	CGFloat red   = (CGFloat)((rgb >> 16) & 0xFF) / 255.0f;
	CGFloat green = (CGFloat)((rgb >> 8) & 0xFF) / 255.0f;
	CGFloat blue  = (CGFloat)(rgb & 0xFF) / 255.0f;
	return [UIColor colorWithRed:red green:green blue:blue alpha:1.0f];
}

static CGSize TGBBackgroundThumbSize(void) {
	return CGSizeMake(TGMetricBackgroundThumbSide,
			TGMetricBackgroundThumbSide * TGMetricBackgroundGridAspect);
}

static void TGBDrawFilling(UIImage *image, CGRect rect, CGBlendMode mode) {
	if (!image || image.size.width <= 0 || image.size.height <= 0)
		return;
	CGFloat scale = MAX(rect.size.width / image.size.width,
			rect.size.height / image.size.height);
	CGSize drawn = CGSizeMake(image.size.width * scale, image.size.height * scale);
	CGRect frame = CGRectMake(CGRectGetMinX(rect) + TGCenteredOrigin(rect.size.width, drawn.width),
			CGRectGetMinY(rect) + TGCenteredOrigin(rect.size.height, drawn.height),
			drawn.width, drawn.height);
	[image drawInRect:frame blendMode:mode alpha:TGAlphaOpaque];
}

/// What a tile shows until its picture is there, and all a plain colour needs.
static UIColor *TGBackgroundFill(NSDictionary *background) {
	NSNumber *fill = background[@"fillColour"];
	return fill ? TGBackgroundColour(fill.integerValue) : [[TGTheme shared] groupedBackgroundColour];
}

/// One grid picture, clipped to the cell's rounded rectangle.
static UIImage *TGBackgroundThumbnail(UIColor *fill, UIImage *source) {
	CGSize size = TGBBackgroundThumbSize();
	UIGraphicsBeginImageContextWithOptions(size, YES, 0);
	CGRect rect = CGRectMake(0, 0, size.width, size.height);
	UIBezierPath *clip = [UIBezierPath bezierPathWithRoundedRect:rect
			cornerRadius:TGMetricCornerMedium];
	[clip addClip];
	[fill setFill];
	UIRectFill(rect);
	TGBDrawFilling(source, rect, kCGBlendModeNormal);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@interface TGBackgroundsViewController ()
@property (nonatomic, strong) NSArray *installed;
@property (nonatomic, strong) NSMutableDictionary *previews;
@property (nonatomic, strong) NSMutableSet *requested;
@property (nonatomic, copy) NSString *errorText;
@property (nonatomic, assign) BOOL editingBackgrounds;
@property (nonatomic, assign) BOOL loadedDarkTheme;
@property (nonatomic, assign) BOOL hasLoaded;
@end

@implementation TGBackgroundsViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindGallery;
	self.title = self.chatId ? TGLocalized(@"Choose Wallpaper") : TGLocalized(@"Chat Wallpaper");
	self.installed = @[];
	self.previews = [NSMutableDictionary dictionary];
	self.requested = [NSMutableSet set];
	if (!self.chatId)
		self.navigationItem.rightBarButtonItem = [TGBarItem itemWithRole:TGBarRoleEdit
				target:self action:@selector(toggleEditing)];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(patternThumbnailReady:)
				name:TGBackgroundStoreChangedNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(themeChanged:)
				name:TGThemeChangedNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(themePictureChanged:)
				name:TGThemePicturesChangedNotification object:nil];
	[self applyTheme];
	[self loadInstalled];
}

- (void)patternThumbnailReady:(NSNotification *)note {
	(void)note;
	TGPerformSoon(self, @selector(rebuild), kTGPictureBatch);
}

- (void)themeChanged:(NSNotification *)note {
	(void)note;
	// The theme wallpaper's picture and the light/dark shelf both change.
	[self themePictureChanged:nil];
	if (self.hasLoaded)
		[self loadInstalled];
}

- (void)themePictureChanged:(NSNotification *)note {
	(void)note;
	UIImage *paper = [[TGTheme shared] wallpaper];
	NSDictionary *item = TGBThemeWallpaperItem();
	[self drawTile:item[@"id"] fill:TGBackgroundFill(item) from:^{ return paper; }];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyTheme];
	if (self.hasLoaded)
		[self loadInstalled];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - loading

- (void)loadInstalled {
	BOOL dark = [[TGTheme shared] isDark];
	self.loadedDarkTheme = dark;
	self.hasLoaded = YES;
	__weak typeof(self) weakSelf = self;
	[[TGBackgroundStore shared] installedBackgroundsForDarkTheme:dark
			completion:^(NSArray *backgrounds, NSString *error){
		// getInstalledBackgrounds already carries Telegram's own set.
		weakSelf.installed = TGSettingsBackgroundsForDarkTheme(backgrounds ?: @[], dark);
		weakSelf.errorText = error;
		[weakSelf rebuild];
	}];
}

- (void)rebuild {
	self.sections = [self buildSections];
	[self reloadRows];
}

#pragma mark - sections

- (CGFloat)gridWidth {
	return TGGridContentWidthForTable(self.tableView.bounds.size.width);
}

- (NSInteger)gridColumns {
	return TGGridColumnsForWidth([self gridWidth], TGMetricBackgroundThumbSide);
}

- (NSArray *)buildSections {
	__weak typeof(self) weakSelf = self;
	NSMutableArray *sections = [NSMutableArray array];
	if (self.chatId){
		NSMutableArray *actions = [NSMutableArray arrayWithObject:
				TGTapRow(TGLocalized(@"Choose Wallpaper from Photos"), nil, ^{ [weakSelf presentPicker]; })];
		if (self.chatHasWallpaper)
			[actions addObject:TGRedRow(TGLocalized(@"Remove Wallpaper"), ^{ [weakSelf removeChatWallpaper]; })];
		[sections addObject:TGSection(nil, nil, actions)];
	} else
		[sections addObject:TGSection(nil,
				TGLocalized(@"You can set a custom background image and share it with your friends."),
				@[
			TGTapRow(TGLocalized(@"Set a Color"), nil,
					^{ [weakSelf openEditor]; }),
			TGTapRow(TGLocalized(@"Choose from Photos"), nil,
					^{ [weakSelf presentPicker]; }),
		])];

	if (self.errorText.length)
		[sections addObject:TGSection(nil, nil,
				@[TGRow(TGKindPlain, self.errorText)])];

	// A chat takes only Telegram's backgrounds: the theme picture and the
	// bundled textures exist on this device alone.
	NSMutableArray *items = [NSMutableArray array];
	if (!self.chatId)
		[items addObject:TGBThemeWallpaperItem()];
	[items addObjectsFromArray:TGSettingsWallpaperGridItems(
			self.chatId ? @[] : TGSettingsLocalWallpaperItems(), self.installed)];

	int64_t current = [[TGBackgroundStore shared]
			defaultBackgroundIdForDarkTheme:[[TGTheme shared] isDark]];
	NSMutableArray *tiles = [NSMutableArray array];
	for (NSDictionary *background in items){
		UIImage *image = [self previewForBackground:background];
		NSMutableDictionary *tile = [NSMutableDictionary dictionary];
		if (image)
			tile[TGGridItemImage] = image;
		tile[TGGridItemColour] = TGBackgroundFill(background);
		tile[TGGridItemChecked] = @(TGSettingsBackgroundIsCurrent(background, current, [[TGTheme shared] wallpaperType]));
		[tiles addObject:tile];
	}

	NSInteger columns = [self gridColumns];
	NSMutableArray *rows = [NSMutableArray array];
	for (NSUInteger start = 0; start < tiles.count;
			start += (NSUInteger)columns){
		NSRange range = NSMakeRange(start, MIN((NSUInteger)columns,
				tiles.count - start));
		NSArray *line = [tiles subarrayWithRange:range];
		[rows addObject:TGGridRow(line, columns, ^(NSInteger index){
			NSUInteger absolute = start + (NSUInteger)index;
			TGBackgroundsViewController *me = weakSelf;
			if (me && absolute < items.count)
				[me tappedBackground:items[absolute]];
		})];
	}
	[sections addObject:TGSection(nil, nil, rows)];
	return sections;
}

#pragma mark - previews

/// Draws one tile off the main thread. The five bundled textures alone are five
/// full screens of pixels: drawn with the list they held an iPod touch 4 for
/// 770 ms. A tile that has a picture keeps it until the new one is ready.
- (void)drawTile:(id)identifier fill:(UIColor *)fill from:(UIImage *(^)(void))source {
	__weak typeof(self) weakSelf = self;
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
		UIImage *tile;
		@autoreleasepool { tile = TGBackgroundThumbnail(fill, source()); }
		dispatch_async(dispatch_get_main_queue(), ^{
			TGBackgroundsViewController *me = weakSelf;
			if (!me)
				return;
			me.previews[identifier] = tile;
			TGPerformSoon(me, @selector(rebuild), kTGPictureBatch);
		});
	});
}

/// The picture of a tile, nil while there is none yet.
- (UIImage *)previewForBackground:(NSDictionary *)background {
	id identifier = background[@"id"];
	UIImage *ready = self.previews[identifier];
	if (ready || !identifier)
		return ready;

	// TGBackgroundStore bakes the real .tgv over the fill and says when.
	if ([background[@"typeName"] isEqualToString:@"pattern"]){
		ready = [[TGBackgroundStore shared]
				patternThumbnailForBackground:background
										 size:TGBBackgroundThumbSize()
										 dark:[[TGTheme shared] isDark]];
		if (ready)
			self.previews[identifier] = ready;
		return ready;
	}

	if ([self.requested containsObject:identifier])
		return nil;
	[self.requested addObject:identifier];
	UIColor *fill = TGBackgroundFill(background);
	NSNumber *texture = background[@"localWallpaperType"];
	if (texture){
		[self drawTile:identifier fill:fill from:^{
			return [TGTheme textureImageForType:(TGWallpaperType)texture.integerValue];
		}];
	} else if (background[@"themeWallpaper"]){
		UIImage *paper = [[TGTheme shared] wallpaper];
		[self drawTile:identifier fill:fill from:^{ return paper; }];
	} else {
		__weak typeof(self) weakSelf = self;
		[[TGBackgroundStore shared] loadThumbnailForBackground:background
				completion:^(UIImage *image){
			if (image)
				[weakSelf drawTile:identifier fill:fill from:^{ return image; }];
		}];
	}
	return nil;
}

#pragma mark - actions

- (void)openEditor {
	TGBackgroundEditorViewController *editor =
			[[TGBackgroundEditorViewController alloc] init];
	editor.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:editor animated:YES];
}

- (void)toggleEditing {
	self.editingBackgrounds = !self.editingBackgrounds;
	self.navigationItem.rightBarButtonItem = [TGBarItem
			itemWithRole:(self.editingBackgrounds ? TGBarRoleDone : TGBarRoleEdit)
				  target:self action:@selector(toggleEditing)];
	[self rebuild];
}

- (void)tappedBackground:(NSDictionary *)background {
	if (!self.editingBackgrounds){
		NSNumber *localType = background[@"localWallpaperType"];
		if ([background[@"themeWallpaper"] boolValue] || [localType isKindOfClass:NSNumber.class]){
			[self previewLocal:[localType isKindOfClass:NSNumber.class]
					? (TGWallpaperType)localType.integerValue : TGWallpaperTypeNone];
			return;
		}
		[self previewBackground:background];
		return;
	}

	if ([background[@"themeWallpaper"] boolValue] ||
		[background[@"localWallpaperType"] isKindOfClass:NSNumber.class])
		return;

	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil
						title:TGLocalized(@"Remove Wallpaper")
					   action:TGLocalized(@"Remove") destructive:YES inView:self.view
					onConfirm:^{
		[[TGBackgroundStore shared] removeInstalledBackground:
				[background[@"id"] longLongValue]
				completion:^(BOOL ok, NSString *error){
			if (!ok){
				[TGAlertSheet showMessage:(error ?: TGLocalized(@"An error occurred."))
									 title:TGLocalized(@"Remove Wallpaper")
									inView:weakSelf.view];
				return;
			}
			[weakSelf loadInstalled];
		}];
	}];
}

#pragma mark - photos

- (void)presentPicker {
	if (![UIImagePickerController isSourceTypeAvailable:
			UIImagePickerControllerSourceTypePhotoLibrary])
		return;
	__weak typeof(self) weakSelf = self;
	[TGPresent pickMediaFrom:self source:TGMediaSourceLibrary videos:NO sourceView:nil
					  onPick:^(NSDictionary *info){ [weakSelf didPickMedia:info]; }];
}

/// What the library handed back, once the picker has gone: official's
/// preview, then Telegram uploads it with the chosen blur and motion.
- (void)didPickMedia:(NSDictionary *)info {
	UIImage *image = info[UIImagePickerControllerOriginalImage];
	if (!image)
		return;
	TGWallpaperPreviewController *preview = [self previewWithImage:image blur:YES];
	__weak typeof(self) weakSelf = self;
	preview.onAction = ^(TGWallpaperPreviewController *p, NSInteger index){
		NSString *path = [weakSelf writePicture:image];
		if (!path)
			return;
		[weakSelf apply:@{@"path" : path} preview:p index:index];
	};
	[TGPresent presentModal:preview kind:TGModalBare from:self];
}

#pragma mark - preview

- (TGWallpaperPreviewController *)previewWithImage:(UIImage *)image blur:(BOOL)blur {
	TGWallpaperPreviewController *preview = [[TGWallpaperPreviewController alloc] initWithImage:image];
	preview.offersBlur = blur;
	// TDLib keeps a dimming only on a chat's own background.
	preview.showsDimming = self.chatId && [[TGTheme shared] isDark];
	if (self.chatId){
		preview.topText = TGLocalized(@"Apply the wallpaper in this chat.");
		preview.bottomText = TGLocalized(@"Enjoy the view.");
		NSMutableArray *titles = [NSMutableArray arrayWithObject:self.forEveryone
				? TGLocalized(@"Apply Wallpaper") : TGLocalized(@"Apply for Me")];
		if (self.peerName.length && !self.forEveryone)
			[titles addObject:[TGLocalized(@"Apply for Me and %@")
					stringByReplacingOccurrencesOfString:@"%@" withString:self.peerName]];
		preview.actionTitles = titles;
	}
	return preview;
}

/// The theme picture or a bundled texture: Set only, they have no effects.
- (void)previewLocal:(TGWallpaperType)type {
	UIImage *image = type == TGWallpaperTypeNone ? [[TGTheme shared] wallpaper]
			: [TGTheme textureImageForType:type];
	TGWallpaperPreviewController *preview = [self previewWithImage:image blur:NO];
	preview.offersMotion = NO;
	__weak typeof(self) weakSelf = self;
	preview.onAction = ^(TGWallpaperPreviewController *p, NSInteger index){
		[[TGTheme shared] setWallpaperType:type];
		[TGPresent dismissModal:p];
		[weakSelf rebuild];
	};
	[TGPresent presentModal:preview kind:TGModalBare from:self];
}

- (void)previewBackground:(NSDictionary *)background {
	BOOL picture = [background[@"typeName"] isEqualToString:@"wallpaper"];
	UIImage *start = self.previews[background[@"id"]];
	if (!picture){
		id pattern = [[TGBackgroundStore shared] patternThumbnailForBackground:background
				size:self.view.bounds.size dark:[[TGTheme shared] isDark]];
		if ([pattern isKindOfClass:UIImage.class])
			start = pattern;
	}
	TGWallpaperPreviewController *preview = [self previewWithImage:start blur:picture];
	__weak TGWallpaperPreviewController *weakPreview = preview;
	NSInteger documentId = [background[@"documentId"] integerValue];
	if (picture && documentId > 0)
		[[TGMediaStore shared] downloadFile:documentId priority:16 completion:^(NSString *path){
			UIImage *full = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
			if (full)
				dispatch_async(dispatch_get_main_queue(), ^{ weakPreview.image = full; });
		}];
	__weak typeof(self) weakSelf = self;
	preview.onAction = ^(TGWallpaperPreviewController *p, NSInteger index){
		[weakSelf apply:@{@"backgroundId" : background[@"id"] ?: @0,
						  @"type" : background[@"type"] ?: @{},
						  @"background" : background} preview:p index:index];
	};
	[TGPresent presentModal:preview kind:TGModalBare from:self];
}

- (NSString *)writePicture:(UIImage *)image {
	NSData *jpeg = UIImageJPEGRepresentation(image, 0.85f);
	NSString *path = [NSTemporaryDirectory() stringByAppendingPathComponent:
			[NSString stringWithFormat:@"wallpaper-%.0f.jpg", [NSDate timeIntervalSinceReferenceDate]]];
	return [jpeg writeToFile:path atomically:YES] ? path : nil;
}

/// Set (the default for chats) or Apply for Me / for both (this chat).
- (void)apply:(NSDictionary *)wallpaper preview:(TGWallpaperPreviewController *)preview index:(NSInteger)index {
	[preview setBusy:YES];
	__weak typeof(self) weakSelf = self;
	__weak TGWallpaperPreviewController *weakPreview = preview;
	void (^finish)(NSString *) = ^(NSString *error){
		[weakPreview setBusy:NO];
		if (error){
			[TGAlertSheet showMessage:error title:nil inView:weakPreview.view];
			return;
		}
		[TGPresent dismissModal:weakPreview];
		if (weakSelf.chatId)
			[weakSelf.navigationController popViewControllerAnimated:YES];
		else
			[weakSelf loadInstalled];
	};
	if (self.chatId){
		NSMutableDictionary *request = [wallpaper mutableCopy];
		[request removeObjectForKey:@"background"];
		request[@"blurred"] = @(preview.blurred);
		request[@"moving"] = @(preview.moving);
		request[@"dimming"] = @(preview.showsDimming ? preview.dimming : 0);
		[[TGMessageStore shared] setChatBackground:self.chatId wallpaper:request onlyForSelf:(!self.forEveryone && index == 0)
				completion:^(BOOL ok, NSString *error){
			finish(ok ? nil : (error ?: TGLocalized(@"An error occurred.")));
		}];
		return;
	}
	BOOL dark = [[TGTheme shared] isDark];
	void (^installed)(NSDictionary *, NSString *) = ^(NSDictionary *record, NSString *error){
		// Telegram's default only draws while no bundled texture is chosen.
		if (record)
			[[TGTheme shared] setWallpaperType:TGWallpaperTypeNone];
		finish(record ? nil : (error ?: TGLocalized(@"An error occurred.")));
	};
	if (wallpaper[@"path"]){
		[[TGBackgroundStore shared] setDefaultBackgroundImage:wallpaper[@"path"] blurred:preview.blurred
				moving:preview.moving forDarkTheme:dark completion:installed];
		return;
	}
	NSMutableDictionary *background = [wallpaper[@"background"] mutableCopy];
	background[@"effects"] = @{@"blurred" : @(preview.blurred), @"moving" : @(preview.moving)};
	[[TGBackgroundStore shared] setDefaultBackground:background forDarkTheme:dark completion:installed];
}

- (void)removeChatWallpaper {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil title:TGLocalized(@"Remove Wallpaper") action:TGLocalized(@"Remove")
			destructive:YES inView:self.view onConfirm:^{
		[[TGMessageStore shared] deleteChatBackground:weakSelf.chatId restorePrevious:NO];
		[weakSelf.navigationController popViewControllerAnimated:YES];
	}];
}

@end

// vim:ft=objc

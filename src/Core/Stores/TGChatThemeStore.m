//
// TGChatThemeStore.m - updateEmojiChatThemes records, their two variants and
// the pattern documents behind them.
//
// The parser lives here rather than in a view because two screens draw the
// same card and the chat applies the same palette. A record is flattened once
// into the roles TGTheme already knows, so an emoji theme and an imported file
// reach the drawing code through one shape.
//
#import "TGChatThemeStore.h"
#import "TGClient.h"
#import "TGDownloadPriority.h"
#import "TGPatternImage.h"
#import "TGStylePalette.h"
#import "TGDownloadStore.h"
#if TARGET_OS_IPHONE
#import <Accelerate/Accelerate.h>
#import <ImageIO/ImageIO.h>
#endif


NSString *const TGChatThemeStoreChangedNotification = @"TGChatThemeStoreChanged";

static const NSInteger TGStorePatternIntensityDefault = 50;
// A card is 82 pt and the mask is tiled, so 256 px is enough; 512 px RGBA
// was 1 MB a mask, exactly the 32-bit cache limit, and each new mask evicted
// the last one, which was then asked for and decoded again, forever.
static const CGFloat TGStorePatternSide = 256.0f;

#if TARGET_OS_IPHONE
/// Decoded masks and baked wallpapers kept in Caches, so a launch reads a PNG
/// instead of parsing the SVG and compositing again.
static NSString *TGStoreDiskPath(NSString *name) {
	static NSString *dir;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		dir = [NSSearchPathForDirectoriesInDomains(NSCachesDirectory,
				NSUserDomainMask, YES).firstObject
				stringByAppendingPathComponent:@"ThemePatterns"];
		[[NSFileManager defaultManager] createDirectoryAtPath:dir
				withIntermediateDirectories:YES attributes:nil error:NULL];
	});
	return [dir stringByAppendingPathComponent:
			[name stringByAppendingPathExtension:@"png"]];
}

/// Baked wallpapers. Not "wall-": files under that name were keyed by an
/// address and can never be found again. "mask-" files were keyed by a
/// TDLib file id, which means another pattern under another account. Both
/// are removed at launch; masks are "pattern-<content hash>" now.
static NSString *const TGStoreBakePrefix = @"bake-";

static void TGStoreRemoveOrphanedBakes(void) {
	NSString *dir = [TGStoreDiskPath(@"x") stringByDeletingLastPathComponent];
	NSFileManager *fm = [NSFileManager defaultManager];
	for (NSString *file in [fm contentsOfDirectoryAtPath:dir error:NULL])
		if ([file hasPrefix:@"wall-"] || [file hasPrefix:@"mask-"])
			[fm removeItemAtPath:[dir stringByAppendingPathComponent:file] error:NULL];
}

static UIImage *TGStoreDiskImage(NSString *name) {
	NSData *data = [NSData dataWithContentsOfFile:TGStoreDiskPath(name)];
	return data.length ? [UIImage imageWithData:data] : nil;
}

static void TGStoreDiskWrite(UIImage *image, NSString *name) {
	NSData *png = image ? UIImagePNGRepresentation(image) : nil;
	if (png.length)
		[png writeToFile:TGStoreDiskPath(name) atomically:YES];
}
#endif

@interface TGChatThemeStore ()
+ (NSDictionary *)paletteFromThemeSettings:(NSDictionary *)settings
								  darkHint:(BOOL)darkHint;
- (UIImage *)patternImageForFileId:(NSNumber *)fileId;
- (void)decodePatternAtPath:(NSString *)path fileId:(NSNumber *)fileId;
@end

#if TARGET_OS_IPHONE
#endif

#pragma mark - colour and fill parsing

/// TDLib writes colours as signed 32-bit 0xRRGGBB.
static UIColor *TGStoreColour(id value) {
	if ([value isKindOfClass:NSNumber.class]){
		uint32_t rgb = (uint32_t)[value longLongValue];
		return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0f
							   green:((rgb >> 8) & 0xFF) / 255.0f
								blue:(rgb & 0xFF) / 255.0f
							   alpha:1.0f];
	}
	if ([value isKindOfClass:NSString.class]){
		NSString *hex = [(NSString *)value stringByReplacingOccurrencesOfString:@"#"
																	withString:@""];
		unsigned int rgb = 0;
		if (hex.length >= 6 &&
			[[NSScanner scannerWithString:[hex substringToIndex:6]] scanHexInt:&rgb]){
			return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0f
								   green:((rgb >> 8) & 0xFF) / 255.0f
									blue:(rgb & 0xFF) / 255.0f
								   alpha:1.0f];
		}
	}
	return nil;
}

static NSArray *TGStoreWallpaperColours(NSDictionary *palette) {
	NSArray *colours = palette[@"wallpaperFill"][@"colors"];
	if ([colours isKindOfClass:NSArray.class] && colours.count)
		return colours;
	UIColor *fallback = palette[@"wallpaper"];
	return [fallback isKindOfClass:[UIColor class]] ? @[fallback] : @[];
}

static CGFloat TGStoreLuminance(UIColor *colour) {
	CGFloat r = -1, g = -1, b = -1, a = -1;
	[colour getRed:&r green:&g blue:&b alpha:&a];
	if (r < 0)
		return 0.5f;
	return 0.299f * r + 0.587f * g + 0.114f * b;
}

/// One BackgroundFill as the drawing code needs it: a kind, its stops and the
/// rotation Telegram sent. A fill with no colour answers nil, never a black.
static NSDictionary *TGStoreFill(NSDictionary *fill) {
	if (![fill isKindOfClass:NSDictionary.class])
		return nil;
	NSString *kind = fill[@"@type"];
	NSMutableArray *colours = [NSMutableArray array];
	if ([kind isEqualToString:@"backgroundFillSolid"]){
		UIColor *colour = TGStoreColour(fill[@"color"]);
		if (colour)
			[colours addObject:colour];
	} else if ([kind isEqualToString:@"backgroundFillGradient"]){
		UIColor *top = TGStoreColour(fill[@"top_color"]);
		UIColor *bottom = TGStoreColour(fill[@"bottom_color"]);
		if (top) [colours addObject:top];
		if (bottom) [colours addObject:bottom];
	} else if ([kind isEqualToString:@"backgroundFillFreeformGradient"]){
		NSArray *raw = fill[@"colors"];
		if ([raw isKindOfClass:NSArray.class]){
			for (id value in raw){
				UIColor *colour = TGStoreColour(value);
				if (colour)
					[colours addObject:colour];
			}
		}
	}
	if (!colours.count)
		return nil;
	return @{
		@"kind"   : [kind isKindOfClass:NSString.class] ? kind : @"backgroundFillSolid",
		@"colors" : colours,
		@"angle"  : [fill[@"rotation_angle"] isKindOfClass:NSNumber.class]
				? fill[@"rotation_angle"] : @0,
	};
}

static NSString *TGStoreBaseThemeName(id base) {
	NSString *name = nil;
	if ([base isKindOfClass:NSDictionary.class])
		name = base[@"@type"] ?: base[@"name"];
	else if ([base isKindOfClass:NSString.class])
		name = base;
	return [name isKindOfClass:NSString.class] ? name : @"";
}

static BOOL TGStoreBaseThemeIsDark(id base) {
	NSString *name = [TGStoreBaseThemeName(base) lowercaseString];
	return [name rangeOfString:@"night"].location != NSNotFound ||
			[name rangeOfString:@"dark"].location != NSNotFound;
}

/// The incoming bubble belongs to the base theme, not to the emoji theme's own
/// settings. Telegram's built-in base palettes are small and fixed; the theme
/// only changes what sits behind them.
static void TGStoreApplyBaseIncoming(NSMutableDictionary *palette, BOOL dark) {
	if (dark){
		palette[@"bubbleTheirs"] = [UIColor colorWithRed:0x18 / 255.0f
												  green:0x25 / 255.0f
												   blue:0x33 / 255.0f alpha:1.0f];
		palette[@"bubbleTheirsText"] = [UIColor whiteColor];
		palette[@"text"] = [UIColor whiteColor];
	} else {
		palette[@"bubbleTheirs"] = [UIColor whiteColor];
		palette[@"bubbleTheirsText"] = TGClassicThemeRoleColours()[@"text"];
		palette[@"text"] = TGClassicThemeRoleColours()[@"text"];
	}
}

static NSNumber *TGStoreFileIdFromDocument(NSDictionary *document) {
	if (![document isKindOfClass:NSDictionary.class])
		return nil;
	NSNumber *fileId = document[@"document"][@"id"];
	if (![fileId isKindOfClass:NSNumber.class] || fileId.longLongValue <= 0)
		fileId = document[@"thumbnail"][@"file"][@"id"];
	return [fileId isKindOfClass:NSNumber.class] && fileId.longLongValue > 0
			? fileId : nil;
}

@implementation TGChatThemeStore {
	BOOL _changePosted;
	NSArray *_themes;
	NSCache *_patternCache;
	NSCache *_patternDataCache;
	NSCache *_wallpaperCache;
	NSMutableSet *_requestedPatterns;
	NSMutableSet *_pendingWallpapers;
#if TARGET_OS_IPHONE
#endif
}

+ (NSDictionary *)paletteFromThemeSettings:(NSDictionary *)settings {
	return [self paletteFromThemeSettings:settings darkHint:NO];
}

+ (NSDictionary *)paletteFromThemeSettings:(NSDictionary *)settings
								  darkHint:(BOOL)darkHint {
	if (![settings isKindOfClass:NSDictionary.class])
		return nil;

	BOOL dark = darkHint || TGStoreBaseThemeIsDark(settings[@"base_theme"]);
	NSMutableDictionary *palette = [NSMutableDictionary dictionary];
	palette[@"isDark"] = @(dark);

	UIColor *accent = TGStoreColour(settings[@"accent_color"]);
	NSDictionary *outgoing = TGStoreFill(settings[@"outgoing_message_fill"]);
	NSArray *outgoingColours = outgoing[@"colors"];
	UIColor *outgoingFirst = outgoingColours.firstObject;
	if (!accent)
		accent = outgoingFirst ?: TGClassicThemeRoleColours()[@"accent"];
	palette[@"accent"] = accent;

	if (outgoingFirst){
		palette[@"bubbleMine"] = outgoingFirst;
		if (outgoingColours.count > 1)
			palette[@"bubbleMineGradient"] = outgoingColours;
	} else {
		palette[@"bubbleMine"] = accent;
	}
	palette[@"bubbleMineFill"] = outgoing ?: @{};
	palette[@"bubbleMineText"] = TGStoreLuminance(palette[@"bubbleMine"]) < 0.55f
			? [UIColor whiteColor] : TGClassicThemeRoleColours()[@"text"];

	// TDLib: the colour "must be ignored if has_outgoing_message_accent_color
	// is false" - it is then 0, which drew outgoing links transparent black.
	if ([settings[@"has_outgoing_message_accent_color"] boolValue] &&
			settings[@"outgoing_message_accent_color"])
		palette[@"outgoingAccent"] = TGStoreColour(
				settings[@"outgoing_message_accent_color"]);

	NSDictionary *background = settings[@"background"];
	NSDictionary *type = [background[@"type"] isKindOfClass:NSDictionary.class]
			? background[@"type"] : nil;
	NSDictionary *backgroundFill = TGStoreFill(type[@"fill"]);
	if (!backgroundFill)
		backgroundFill = TGStoreFill(background[@"fill"]);
	if (backgroundFill){
		palette[@"wallpaperFill"] = backgroundFill;
		palette[@"wallpaper"] = [backgroundFill[@"colors"] firstObject] ?: accent;
	} else {
		palette[@"wallpaper"] = accent;
	}
	palette[@"chatBackground"] = palette[@"wallpaper"];

	NSNumber *patternFileId = TGStoreFileIdFromDocument(background[@"document"]);
	if (patternFileId)
		palette[@"patternFileId"] = patternFileId;
	NSNumber *intensity = type[@"intensity"];
	palette[@"patternIntensity"] = [intensity isKindOfClass:NSNumber.class]
			? intensity : @(TGStorePatternIntensityDefault);
	palette[@"patternInverted"] = @([type[@"is_inverted"] boolValue]);

	TGStoreApplyBaseIncoming(palette, dark);

	// Night Mode paints the whole client from the dark base theme, not only
	// the chat. Without these roles a dark emoji theme would keep Classic's
	// white settings cards under white text.
	if (dark){
		UIColor *bar = TGStoreColour(@0x17212b);
		UIColor *paper = TGStoreColour(@0x0e1621);
		UIColor *card = TGStoreColour(@0x17212b);
		UIColor *field = TGStoreColour(@0x232e3c);
		UIColor *muted = TGStoreColour(@0x708499);
		palette[@"bar"] = bar;
		palette[@"barTitle"] = [UIColor whiteColor];
		palette[@"barSubtitle"] = muted;
		palette[@"barButton"] = accent;
		palette[@"tabBar"] = bar;
		palette[@"listBackground"] = bar;
		palette[@"groupedBackground"] = paper;
		palette[@"cardBackground"] = card;
		palette[@"primaryText"] = [UIColor whiteColor];
		palette[@"secondaryText"] = muted;
		palette[@"separator"] = paper;
		palette[@"inputBar"] = bar;
		palette[@"inputField"] = field;
		palette[@"searchBarBackground"] = bar;
		palette[@"service"] = field;
		palette[@"serviceText"] = [UIColor whiteColor];
	}
	return palette;
}

+ (BOOL)recordHasDarkVariant:(NSDictionary *)record {
	if (![record isKindOfClass:NSDictionary.class])
		return NO;
	NSDictionary *settings = record[@"dark_settings"];
	if (![settings isKindOfClass:NSDictionary.class] || !settings.count)
		return NO;
	return [self paletteFromThemeSettings:settings darkHint:YES].count > 0;
}

+ (NSDictionary *)paletteForThemeRecord:(NSDictionary *)record dark:(BOOL)dark {
	if (![record isKindOfClass:NSDictionary.class])
		return nil;
	NSDictionary *settings = dark ? record[@"dark_settings"] : record[@"light_settings"];
	if (![settings isKindOfClass:NSDictionary.class] || !settings.count)
		settings = record[@"light_settings"];
	return [self paletteFromThemeSettings:settings darkHint:dark];
}

+ (NSArray *)parseThemes:(NSArray *)records {
	NSMutableArray *themes = [NSMutableArray array];
	if (![records isKindOfClass:NSArray.class])
		return themes;
	for (NSDictionary *record in records){
		if (![record isKindOfClass:NSDictionary.class])
			continue;
		NSString *name = record[@"name"];
		if (![name isKindOfClass:NSString.class] || !name.length)
			continue;
		NSDictionary *light = [self paletteForThemeRecord:record dark:NO];
		if (!light.count)
			continue;
		NSDictionary *dark = [self paletteForThemeRecord:record dark:YES];
		BOOL hasDark = [self recordHasDarkVariant:record] && dark.count > 0;
		NSMutableDictionary *entry = [@{
			@"id"      : TGChatThemeIdForName(name),
			@"name"    : name,
			@"emoji"   : @YES,
			@"light"   : light,
			@"hasDark" : @(hasDark),
		} mutableCopy];
		if (hasDark)
			entry[@"dark"] = dark;
		[themes addObject:entry];
	}
	return themes;
}

#pragma mark - the store

+ (TGChatThemeStore *)shared {
	static TGChatThemeStore *store = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ store = [[TGChatThemeStore alloc] init]; });
	return store;
}

- (id)init {
	self = [super init];
	if (!self)
		return nil;
	_patternCache = [[NSCache alloc] init];
	_patternDataCache = [[NSCache alloc] init];
	_wallpaperCache = [[NSCache alloc] init];
	_requestedPatterns = [NSMutableSet set];
	_pendingWallpapers = [NSMutableSet set];
	// 32-bit budget: masks 1 MB, pattern documents 1 MB, baked wallpapers
	// 6 MB, the two Settings caches 3 MB each and the background store's 2 MB.
	// Sixteen megabytes in total.
	NSUInteger limit = sizeof(void *) == 4 ? 6 * 1024 * 1024 : 64 * 1024 * 1024;
	_patternCache.totalCostLimit = sizeof(void *) == 4
			? 4 * 1024 * 1024 : 16 * 1024 * 1024;
	_patternDataCache.totalCostLimit = sizeof(void *) == 4
			? 1 * 1024 * 1024 : 16 * 1024 * 1024;
	_wallpaperCache.totalCostLimit = limit;
#if TARGET_OS_IPHONE
	dispatch_async(TGPatternWorkQueue(), ^{ TGStoreRemoveOrphanedBakes(); });
#endif
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(appearanceChanged:)
				name:TGAppearanceDefaultsChangedNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(accountDidSwitch:)
				name:TGAccountDidSwitchNotification object:nil];
	return self;
}

/// Masks and pattern documents are keyed by TDLib file id, which every
/// account's database numbers from the start: after a switch the same id is
/// another theme's pattern. The baked wallpapers are keyed by theme and stay.
- (void)accountDidSwitch:(NSNotification *)note {
	[_patternCache removeAllObjects];
	[_patternDataCache removeAllObjects];
	[_requestedPatterns removeAllObjects];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)appearanceChanged:(NSNotification *)note {
	// The records arrive on the receive thread; the list is only read on the
	// main queue, so the invalidation is handed there too.
	dispatch_async(dispatch_get_main_queue(), ^{
		self->_themes = nil;
		[self postChangedSoon];
	});
}

- (NSArray *)themes {
	if (_themes)
		return _themes;
	_themes = [[self class] parseThemes:[TGClient shared].emojiChatThemes];
	return _themes;
}

- (NSDictionary *)themeNamed:(NSString *)name {
	if (!name.length)
		return nil;
	for (NSDictionary *entry in [self themes])
		if ([entry[@"name"] isEqualToString:name])
			return entry;
	return nil;
}

- (BOOL)themeNamedHasDarkVariant:(NSString *)name {
	return [[self themeNamed:name][@"hasDark"] boolValue];
}

- (NSString *)currentThemeName {
	return [NSUserDefaults.standardUserDefaults stringForKey:TGSettingsEmojiThemeKey];
}

- (void)setCurrentThemeName:(NSString *)name {
	NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
	if (name.length)
		[defaults setObject:name forKey:TGSettingsEmojiThemeKey];
	else
		[defaults removeObjectForKey:TGSettingsEmojiThemeKey];
	[defaults synchronize];
}

- (void)clearCurrentThemeName {
	[self setCurrentThemeName:nil];
}

- (NSDictionary *)paletteForThemeNamed:(NSString *)name dark:(BOOL)dark {
	return [self paletteForEntry:[self themeNamed:name] dark:dark];
}

- (NSDictionary *)paletteForEntry:(NSDictionary *)entry dark:(BOOL)dark {
	if (![entry isKindOfClass:NSDictionary.class])
		return nil;
	NSDictionary *palette = TGChatThemeSettingsForMode(entry, dark);
	return palette.count ? palette : nil;
}

#pragma mark - pattern documents

- (UIImage *)patternImageForThemeNamed:(NSString *)name dark:(BOOL)dark {
	NSDictionary *palette = [self paletteForThemeNamed:name dark:dark];
	NSNumber *fileId = palette[@"patternFileId"];
	if (![fileId isKindOfClass:NSNumber.class] || fileId.longLongValue <= 0)
		return nil;
	return [self patternImageForFileId:fileId];
}

- (UIImage *)patternImageForFileId:(NSNumber *)fileId {
	UIImage *cached = [_patternCache objectForKey:fileId];
	if (cached)
		return cached;
	if ([_requestedPatterns containsObject:fileId])
		return nil;
	[_requestedPatterns addObject:fileId];
	__weak typeof(self) weakSelf = self;
	[[TGDownloadStore shared] downloadFile:fileId.integerValue
			priority:TGDownloadPriorityOnScreen
			completion:^(NSString *path){
		TGChatThemeStore *me = weakSelf;
		if (!me)
			return;
		[me->_requestedPatterns removeObject:fileId];
		if (!path.length)
			return;
		[me decodePatternAtPath:path fileId:fileId];
	}];
	return nil;
}

NSInteger TGChatBackgroundDimming(NSDictionary *chatBackground, BOOL dark) {
	// TDLib keeps the dimming on chatBackground, beside the background, not
	// inside its type; a default background has none.
	if (!dark || ![chatBackground isKindOfClass:NSDictionary.class])
		return 0;
	return MAX(0, MIN(100, [chatBackground[@"dark_theme_dimming"] integerValue]));
}

BOOL TGChatBackgroundIsMoving(NSDictionary *chatBackground) {
	if (![chatBackground isKindOfClass:NSDictionary.class])
		return NO;
	NSDictionary *bg = [chatBackground[@"background"] isKindOfClass:NSDictionary.class]
			? chatBackground[@"background"] : chatBackground;
	NSDictionary *type = [bg[@"type"] isKindOfClass:NSDictionary.class] ? bg[@"type"] : nil;
	return [type[@"is_moving"] boolValue];
}

#if TARGET_OS_IPHONE

/// FNV-1a over the whole document: NSData's own hash reads only the first
/// 80 bytes, which every gzip of an SVG shares.
static uint32_t TGStoreContentHash(NSData *data) {
	uint32_t hash = 2166136261u;
	const uint8_t *bytes = data.bytes;
	for (NSUInteger i = 0; i < data.length; i++)
		hash = (hash ^ bytes[i]) * 16777619u;
	return hash;
}

/// A .tgv starts with gzip's magic; a fixture may hand over the SVG itself.
static BOOL TGStoreDataIsTGPattern(NSData *data) {
	if (data.length < 4)
		return NO;
	const uint8_t *bytes = data.bytes;
	if (bytes[0] == 0x1f && bytes[1] == 0x8b)
		return YES;
	return bytes[0] == '<' && bytes[1] == 's' && bytes[2] == 'v' &&
			bytes[3] == 'g';
}

- (void)decodePatternAtPath:(NSString *)path fileId:(NSNumber *)fileId {
	__weak typeof(self) weakSelf = self;
	dispatch_async(TGPatternWorkQueue(), ^{
		TGChatThemeStore *me = weakSelf;
		if (!me)
			return;
		// The document first, whether or not the card mask is on disk: the
		// chat wallpaper is drawn from the SVG at the screen's size. With
		// only the 256 px card mask in hand, every launch after the first
		// stretched that square over the whole screen.
		NSData *data = [NSData dataWithContentsOfFile:path];
		// Named by the document's bytes. Named by the file id, a mask saved
		// under one account was read back as another account's pattern, and
		// kept being so after signing in again.
		NSString *diskName = [NSString stringWithFormat:@"pattern-%08x-%.0f",
				TGStoreContentHash(data), TGStorePatternSide];
		BOOL isPattern = data.length && TGStoreDataIsTGPattern(data);
		if (isPattern){
			NSData *unpacked = TGPatternGunzip(data);
			if (unpacked.length)
				[me->_patternDataCache setObject:unpacked forKey:fileId
										 cost:unpacked.length];
		}
		UIImage *stored = TGStoreDiskImage(diskName);
		if (stored){
			dispatch_async(dispatch_get_main_queue(), ^{
				[me cachePattern:stored fileId:fileId];
			});
			return;
		}
		if (isPattern){
			CGImageRef mask = TGPatternCreateMask(data,
					CGSizeMake(TGStorePatternSide, TGStorePatternSide));
			UIImage *image = mask ? [UIImage imageWithCGImage:mask] : nil;
			if (mask)
				CGImageRelease(mask);
			TGStoreDiskWrite(image, diskName);
			if (image){
				dispatch_async(dispatch_get_main_queue(), ^{
					[me cachePattern:image fileId:fileId];
				});
				return;
			}
		}

		UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
		if (image){
			dispatch_async(dispatch_get_main_queue(), ^{
				[me cachePattern:image fileId:fileId];
			});
			return;
		}
		if (![path.pathExtension.lowercaseString isEqualToString:@"tgs"])
			return;

		void (^render)(NSString *, CGFloat, void (^)(UIImage *)) = me.tgsPatternRenderer;
		if (!render)
			return;
		dispatch_async(dispatch_get_main_queue(), ^{
			render(path, TGStorePatternSide, ^(UIImage *snapshot){
				if (snapshot)
					[me cachePattern:snapshot fileId:fileId];
			});
		});
	});
}



/// The fill alone, for the first frame before the pattern mask is ready and
/// for a theme that has no pattern document at all.
- (UIImage *)fillWallpaperForPalette:(NSDictionary *)palette
								size:(CGSize)size
								 key:(NSString *)key {
	NSString *fillKey = [key stringByAppendingString:@"|fill"];
	UIImage *cached = [_wallpaperCache objectForKey:fillKey];
	if (cached)
		return cached;
	NSDictionary *fill = palette[@"wallpaperFill"];
	CGImageRef fillImage = TGPatternCreateFill(size,
			TGStoreWallpaperColours(palette), fill[@"kind"],
			[fill[@"angle"] doubleValue]);
	UIImage *image = fillImage ? [UIImage imageWithCGImage:fillImage] : nil;
	if (fillImage)
		CGImageRelease(fillImage);
	if (image){
		NSUInteger cost = (NSUInteger)(size.width * size.height * 4);
		[_wallpaperCache setObject:image forKey:fillKey cost:cost];
	}
	return image;
}

- (UIImage *)cardWallpaperForThemeNamed:(NSString *)name
								   dark:(BOOL)dark
								   size:(CGSize)size {
	if (size.width <= 0 || size.height <= 0)
		return nil;
	NSDictionary *palette = [self paletteForThemeNamed:name dark:dark];
	if (!palette)
		return nil;
	NSDictionary *fill = palette[@"wallpaperFill"];
	NSNumber *intensityNumber = palette[@"patternIntensity"];
	UIImage *pattern = [self patternImageForThemeNamed:name dark:dark];
	CGImageRef composite = TGPatternCreateWallpaper(size,
			TGStoreWallpaperColours(palette), fill[@"kind"],
			[fill[@"angle"] doubleValue], pattern.CGImage,
			fabs([intensityNumber doubleValue]) / 100.0f,
			[palette[@"patternInverted"] boolValue] ||
					[intensityNumber doubleValue] < 0);
	UIImage *image = composite ? [UIImage imageWithCGImage:composite] : nil;
	if (composite)
		CGImageRelease(composite);
	return image;
}

- (UIImage *)wallpaperForThemeNamed:(NSString *)name
							   dark:(BOOL)dark
							   size:(CGSize)size {
	if (size.width <= 0 || size.height <= 0)
		return nil;
	NSDictionary *palette = [self paletteForThemeNamed:name dark:dark];
	if (!palette)
		return nil;
	NSNumber *fileId = palette[@"patternFileId"];
	NSData *patternData = [fileId isKindOfClass:NSNumber.class]
			? [_patternDataCache objectForKey:fileId] : nil;
	UIImage *patternMask = [fileId isKindOfClass:NSNumber.class]
			? [self patternImageForFileId:fileId] : nil;
	// Baked in pixels: at the point size a Retina screen showed the pattern
	// at half its resolution, scaled up.
	CGFloat screenScale = [UIScreen mainScreen].scale;
	CGSize pixels = CGSizeMake(size.width * screenScale, size.height * screenScale);
	// The pattern's file id, not the hash of what was decoded from it: a
	// UIImage hashes as its address, so the key changed on every launch, the
	// disk copy was never found, and each launch baked and stored another.
	// Whether the theme has a pattern, not which file id it has here: the
	// id differs between accounts, the theme's pattern does not.
	NSString *key = [NSString stringWithFormat:@"%@|%d|%.0fx%.0f|%d", name,
			dark, pixels.width, pixels.height,
			[fileId isKindOfClass:NSNumber.class]];
	UIImage *cached = [_wallpaperCache objectForKey:key];
	if (cached)
		return cached;

	NSDictionary *fill = palette[@"wallpaperFill"];
	NSNumber *intensityNumber = palette[@"patternIntensity"];
	CGFloat intensity = fabs([intensityNumber doubleValue]) / 100.0f;
	BOOL inverted = [palette[@"patternInverted"] boolValue] ||
			[intensityNumber doubleValue] < 0;
	BOOL hasPattern = patternData.length > 0 || patternMask != nil;

	if (hasPattern && ![_pendingWallpapers containsObject:key]){
		[_pendingWallpapers addObject:key];
		__weak typeof(self) weakSelf = self;
		dispatch_async(TGPatternWorkQueue(), ^{
			TGChatThemeStore *me = weakSelf;
			if (!me)
				return;
			NSUInteger cost = (NSUInteger)(pixels.width * pixels.height * 4);
			NSString *diskName = [NSString stringWithFormat:@"%@%lu",
					TGStoreBakePrefix, (unsigned long)key.hash];
			UIImage *stored = TGStoreDiskImage(diskName);
			if (stored.CGImage)
				stored = [UIImage imageWithCGImage:stored.CGImage
						scale:screenScale orientation:UIImageOrientationUp];
			if (stored){
				dispatch_async(dispatch_get_main_queue(), ^{
					[me->_pendingWallpapers removeObject:key];
					[me->_wallpaperCache setObject:stored forKey:key cost:cost];
					[me postChangedSoon];
				});
				return;
			}
			CGImageRef mask = patternData.length
					? TGPatternCreateMask(patternData, pixels)
					: CGImageRetain(patternMask.CGImage);
			CGImageRef composite = TGPatternCreateWallpaper(pixels,
					TGStoreWallpaperColours(palette), fill[@"kind"],
					[fill[@"angle"] doubleValue], mask, intensity, inverted);
			if (mask)
				CGImageRelease(mask);
			UIImage *image = composite ? [UIImage imageWithCGImage:composite
					scale:screenScale orientation:UIImageOrientationUp] : nil;
			if (composite)
				CGImageRelease(composite);
			TGStoreDiskWrite(image, diskName);
			dispatch_async(dispatch_get_main_queue(), ^{
				[me->_pendingWallpapers removeObject:key];
				if (!image)
					return;
				[me->_wallpaperCache setObject:image forKey:key cost:cost];
				[me postChangedSoon];
			});
		});
	}

	UIImage *image = [self fillWallpaperForPalette:palette size:size key:key];
	if (![fileId isKindOfClass:NSNumber.class] && image){
		NSUInteger cost = (NSUInteger)(size.width * size.height * 4);
		[_wallpaperCache setObject:image forKey:key cost:cost];
	}
	return image;
}

- (void)cachePattern:(UIImage *)image fileId:(NSNumber *)fileId {
	NSUInteger cost = (NSUInteger)(image.size.width * image.size.height * 4);
	[_patternCache setObject:image forKey:fileId cost:cost];
	[self postChangedSoon];
}

- (id)colourForChatBackground:(NSDictionary *)chatBackground {
	if (![chatBackground isKindOfClass:NSDictionary.class])
		return nil;
	NSDictionary *bg = [chatBackground[@"background"] isKindOfClass:NSDictionary.class]
			? chatBackground[@"background"] : chatBackground;
	NSDictionary *type = [bg[@"type"] isKindOfClass:NSDictionary.class] ? bg[@"type"] : nil;
	if ([type[@"@type"] isEqualToString:@"backgroundTypeChatTheme"]) {
		NSString *name = type[@"theme_name"];
		if ([name isKindOfClass:NSString.class] && name.length)
			return [self paletteForThemeNamed:name dark:NO][@"wallpaper"];
	}
	NSDictionary *fill = TGStoreFill(type[@"fill"]);
	return [fill[@"colors"] firstObject];
}

#if TARGET_OS_IPHONE
static UIImage *TGApplyWallpaperEffects(UIImage *source, BOOL blurred, NSInteger dimPercent, CGFloat scale) {
	if (!source || !source.CGImage || (!blurred && dimPercent <= 0))
		return source;
	CGImageRef cg = source.CGImage;
	size_t w = CGImageGetWidth(cg);
	size_t h = CGImageGetHeight(cg);
	if (w == 0 || h == 0)
		return source;
	size_t stride = w * 4;
	size_t bytes = stride * h;
	uint8_t *bufA = (uint8_t *)malloc(bytes);
	if (!bufA)
		return source;
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(bufA, w, h, 8, stride, space,
			kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Little);
	if (!ctx) {
		CGColorSpaceRelease(space);
		free(bufA);
		return source;
	}
	CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);

	if (blurred) {
		uint8_t *bufB = (uint8_t *)malloc(bytes);
		if (bufB) {
			uint32_t kernel = (uint32_t)MAX(9, MIN(45, (int)(MAX(w, h) / 28)));
			if ((kernel & 1) == 0)
				kernel++;
			vImage_Buffer vA = { bufA, (vImagePixelCount)h, (vImagePixelCount)w, stride };
			vImage_Buffer vB = { bufB, (vImagePixelCount)h, (vImagePixelCount)w, stride };
			vImageBoxConvolve_ARGB8888(&vA, &vB, NULL, 0, 0, kernel, kernel, NULL, kvImageEdgeExtend);
			vImageBoxConvolve_ARGB8888(&vB, &vA, NULL, 0, 0, kernel, kernel, NULL, kvImageEdgeExtend);
			free(bufB);
		}
	}
	if (dimPercent > 0) {
		CGFloat alpha = (CGFloat)MIN(100, dimPercent) / 100.0f;
		CGContextSetRGBFillColor(ctx, 0.0f, 0.0f, 0.0f, alpha);
		CGContextFillRect(ctx, CGRectMake(0, 0, w, h));
	}
	CGImageRef outCg = CGBitmapContextCreateImage(ctx);
	CGContextRelease(ctx);
	CGColorSpaceRelease(space);
	free(bufA);
	if (!outCg)
		return source;
	UIImage *out = [UIImage imageWithCGImage:outCg scale:scale orientation:UIImageOrientationUp];
	CGImageRelease(outCg);
	return out ?: source;
}
#endif

id TGWallpaperWithEffects(id image, BOOL blurred, NSInteger dimPercent) {
#if TARGET_OS_IPHONE
	return TGApplyWallpaperEffects(image, blurred, dimPercent, [(UIImage *)image scale]);
#else
	return image;
#endif
}

- (id)wallpaperForChatBackground:(NSDictionary *)chatBackground
							dark:(BOOL)dark
							size:(CGSize)size {
	if (![chatBackground isKindOfClass:NSDictionary.class] ||
		size.width <= 0 || size.height <= 0)
		return nil;
	NSDictionary *bg = [chatBackground[@"background"] isKindOfClass:NSDictionary.class]
			? chatBackground[@"background"] : chatBackground;
	NSDictionary *type = [bg[@"type"] isKindOfClass:NSDictionary.class] ? bg[@"type"] : nil;
	NSString *typeName = type[@"@type"];
	if ([typeName isEqualToString:@"backgroundTypeChatTheme"]) {
		NSString *name = type[@"theme_name"];
		if ([name isKindOfClass:NSString.class] && name.length)
			return [self wallpaperForThemeNamed:name dark:dark size:size];
		return nil;
	}

	if ([typeName isEqualToString:@"backgroundTypeWallpaper"]) {
		NSNumber *fileId = TGStoreFileIdFromDocument(bg[@"document"]);
		if (!fileId)
			return nil;
		BOOL blurred = [type[@"is_blurred"] boolValue];
		NSInteger dimPercent = TGChatBackgroundDimming(chatBackground, dark);
		CGFloat screenScale = [UIScreen mainScreen].scale;
		CGSize pixels = CGSizeMake(size.width * screenScale, size.height * screenScale);
		NSString *cacheKey = [NSString stringWithFormat:@"wallfile|%@|%.0fx%.0f|%d|%ld",
				fileId, pixels.width, pixels.height, blurred ? 1 : 0, (long)dimPercent];
		UIImage *cached = [_wallpaperCache objectForKey:cacheKey];
		if (cached)
			return cached;

		NSDictionary *localInfo = bg[@"document"][@"document"][@"local"];
		NSString *localPath = [localInfo[@"path"] isKindOfClass:NSString.class] ? localInfo[@"path"] : nil;
		BOOL localReady = localPath.length && [localInfo[@"is_downloading_completed"] boolValue] &&
				[[NSFileManager defaultManager] fileExistsAtPath:localPath];

		void (^decodeAndCache)(NSString *) = ^(NSString *path){
			if (!path.length)
				return;
			__weak typeof(self) weakSelf = self;
			dispatch_async(TGPatternWorkQueue(), ^{
				CGFloat maxPx = MAX(pixels.width, pixels.height);
				UIImage *decoded = nil;
				CGDataProviderRef provider = CGDataProviderCreateWithFilename(path.fileSystemRepresentation);
				if (provider) {
					CGImageSourceRef src = CGImageSourceCreateWithDataProvider(provider, NULL);
					if (src) {
						NSDictionary *opts = @{
							(id)kCGImageSourceCreateThumbnailFromImageAlways : @YES,
							(id)kCGImageSourceThumbnailMaxPixelSize : @((int)ceil(maxPx)),
							(id)kCGImageSourceCreateThumbnailWithTransform : @YES,
						};
						CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
						if (cg) {
							decoded = [UIImage imageWithCGImage:cg scale:screenScale orientation:UIImageOrientationUp];
							CGImageRelease(cg);
						}
						CFRelease(src);
					}
					CGDataProviderRelease(provider);
				}
				if (!decoded) {
					UIImage *raw = [[UIImage alloc] initWithContentsOfFile:path];
					if (raw) {
						CGFloat ratio = maxPx / MAX(1.0f, MAX(raw.size.width, raw.size.height));
						if (ratio < 1.0f) {
							CGSize dst = CGSizeMake(floor(raw.size.width * ratio), floor(raw.size.height * ratio));
							UIGraphicsBeginImageContextWithOptions(dst, YES, 1.0f);
							[raw drawInRect:CGRectMake(0, 0, dst.width, dst.height)];
							UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
							UIGraphicsEndImageContext();
							if (scaled && scaled.CGImage) {
								decoded = [UIImage imageWithCGImage:scaled.CGImage scale:screenScale orientation:UIImageOrientationUp];
							}
						} else {
							decoded = raw;
						}
					}
				}
				if (decoded && (blurred || dimPercent > 0)) {
					decoded = TGApplyWallpaperEffects(decoded, blurred, dimPercent, screenScale);
				}
				if (!decoded) {
					dispatch_async(dispatch_get_main_queue(), ^{
						TGChatThemeStore *me = weakSelf;
						if (me) [me->_pendingWallpapers removeObject:cacheKey];
					});
					return;
				}
				NSUInteger cost = (NSUInteger)(decoded.size.width * screenScale * decoded.size.height * screenScale * 4);
				dispatch_async(dispatch_get_main_queue(), ^{
					TGChatThemeStore *me = weakSelf;
					if (!me) return;
					[me->_pendingWallpapers removeObject:cacheKey];
					[me->_wallpaperCache setObject:decoded forKey:cacheKey cost:cost];
					[me postChangedSoon];
				});
			});
		};

		if (![_pendingWallpapers containsObject:cacheKey]) {
			[_pendingWallpapers addObject:cacheKey];
			if (localReady) {
				decodeAndCache(localPath);
			} else {
				__weak typeof(self) weakSelf = self;
				[[TGDownloadStore shared] downloadFile:fileId.integerValue completion:^(NSString *path){
					dispatch_async(dispatch_get_main_queue(), ^{
						TGChatThemeStore *me = weakSelf;
						if (!me) return;
						if (path.length) {
							decodeAndCache(path);
						} else {
							[me->_pendingWallpapers removeObject:cacheKey];
						}
					});
				}];
			}
		}
		return nil;
	}
	NSDictionary *fill = TGStoreFill(type[@"fill"]);
	NSArray *colours = fill[@"colors"];
	if (!colours.count)
		return nil;
	CGFloat screenScale = [UIScreen mainScreen].scale;
	CGSize pixels = CGSizeMake(size.width * screenScale, size.height * screenScale);
	NSString *key = [NSString stringWithFormat:@"chatbg|%@|%.0fx%.0f",
			bg[@"id"] ?: @"", pixels.width, pixels.height];
	UIImage *cached = [_wallpaperCache objectForKey:key];
	if (cached)
		return cached;
	CGImageRef fillImage = TGPatternCreateFill(pixels, colours, fill[@"kind"],
			[fill[@"angle"] doubleValue]);
	UIImage *image = fillImage ? [UIImage imageWithCGImage:fillImage
			scale:screenScale orientation:UIImageOrientationUp] : nil;
	if (fillImage)
		CGImageRelease(fillImage);
	if (image) {
		NSUInteger cost = (NSUInteger)(pixels.width * pixels.height * 4);
		[_wallpaperCache setObject:image forKey:key cost:cost];
	}
	return image;
}

#else

- (void)decodePatternAtPath:(NSString *)path fileId:(NSNumber *)fileId {
	(void)path;
	(void)fileId;
}

- (UIImage *)wallpaperForThemeNamed:(NSString *)name
							   dark:(BOOL)dark
							   size:(CGSize)size {
	(void)name;
	(void)dark;
	(void)size;
	return nil;
}

- (UIImage *)cardWallpaperForThemeNamed:(NSString *)name
								   dark:(BOOL)dark
								   size:(CGSize)size {
	(void)name;
	(void)dark;
	(void)size;
	return nil;
}

- (id)colourForChatBackground:(NSDictionary *)chatBackground {
	(void)chatBackground;
	return nil;
}

- (id)wallpaperForChatBackground:(NSDictionary *)chatBackground
							dark:(BOOL)dark
							size:(CGSize)size {
	(void)chatBackground;
	(void)dark;
	(void)size;
	return nil;
}

#endif

/// Every finished bake used to post at once, and each post repainted the
/// page, which asked for images again; a cache eviction then restarted the
/// cycle. One post per 0.1 s is all a repaint needs.
- (void)postChangedSoon {
	if (_changePosted)
		return;
	_changePosted = YES;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		self->_changePosted = NO;
		[[NSNotificationCenter defaultCenter] postNotificationName:TGChatThemeStoreChangedNotification object:self];
	});
}

@end

// vim:ft=objc

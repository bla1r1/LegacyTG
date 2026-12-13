#import "TGStyle.h"

// The scale, and the only place in the app allowed to name a point size.
#define TGSizeHero     28.0f
#define TGSizeTitle    22.0f
#define TGSizeHeader   17.0f
#define TGSizeRow      16.0f
#define TGSizeBody     15.0f
#define TGSizeSubhead  14.0f
#define TGSizeCaption  13.0f
#define TGSizeMeta     12.0f
#define TGSizeMicro    11.0f
#define TGSizeGlyph    22.0f
#define TGSizeGlyphSm  18.0f
#define TGSizePlate    10.0f
#define TGSizeSwitchTag 9.0f
#define TGSizeEmoji    28.0f
#define TGSizeEmojiSm  20.0f
#define TGSizeEmojiLg  36.0f

static CGFloat sTextScaleDelta = 0.0f;

void TGStyleSetTextScaleDelta(CGFloat delta) {
	if (delta < -3.0f)
		delta = -3.0f;
	else if (delta > 6.0f)
		delta = 6.0f;
	sTextScaleDelta = delta;
}

CGFloat TGStyleTextScaleDelta(void) {
	return sTextScaleDelta;
}

static inline CGFloat TGScaledPointSize(CGFloat base) {
	CGFloat scaled = roundf(base + sTextScaleDelta);
	return scaled < 10.0f ? 10.0f : scaled;
}

UIFont *TGFontHero(void)          { return [UIFont systemFontOfSize:TGSizeHero]; }
UIFont *TGFontTitle(void)         { return [UIFont boldSystemFontOfSize:TGSizeTitle]; }
UIFont *TGFontProfileName(void) {
	// iOS 6 has Helvetica Neue Medium; bold stands in where it is missing.
	return [UIFont fontWithName:@"HelveticaNeue-Medium" size:TGSizeHero] ?: [UIFont boldSystemFontOfSize:TGSizeHero];
}
UIFont *TGFontProfileStatus(void) { return [UIFont systemFontOfSize:TGSizeHeader]; }
UIFont *TGFontHeader(void)        { return [UIFont boldSystemFontOfSize:TGScaledPointSize(TGSizeHeader)]; }
UIFont *TGFontInput(void)         { return [UIFont systemFontOfSize:TGScaledPointSize(TGSizeHeader)]; }
UIFont *TGFontRow(void)           { return [UIFont systemFontOfSize:TGScaledPointSize(TGSizeRow)]; }
UIFont *TGFontRowStrong(void)     { return [UIFont boldSystemFontOfSize:TGScaledPointSize(TGSizeRow)]; }
UIFont *TGFontBody(void)          { return [UIFont systemFontOfSize:TGScaledPointSize(TGSizeBody)]; }
UIFont *TGFontBodyStrong(void)    { return [UIFont boldSystemFontOfSize:TGScaledPointSize(TGSizeBody)]; }
UIFont *TGFontSubhead(void)       { return [UIFont systemFontOfSize:TGScaledPointSize(TGSizeSubhead)]; }
UIFont *TGFontSubheadStrong(void) { return [UIFont boldSystemFontOfSize:TGScaledPointSize(TGSizeSubhead)]; }
UIFont *TGFontCaption(void)       { return [UIFont systemFontOfSize:TGScaledPointSize(TGSizeCaption)]; }
UIFont *TGFontCaptionStrong(void) { return [UIFont boldSystemFontOfSize:TGScaledPointSize(TGSizeCaption)]; }
UIFont *TGFontMeta(void)          { return [UIFont systemFontOfSize:TGScaledPointSize(TGSizeMeta)]; }
UIFont *TGFontMetaStrong(void)    { return [UIFont boldSystemFontOfSize:TGScaledPointSize(TGSizeMeta)]; }
UIFont *TGFontMicro(void)         { return [UIFont systemFontOfSize:TGSizeMicro]; }
UIFont *TGFontMicroStrong(void)   { return [UIFont boldSystemFontOfSize:TGSizeMicro]; }

UIFont *TGFontListTitle(void)     { return TGFontMediumAtSize(TGScaledPointSize(TGSizeRow)); }

UIFont *TGFontGlyph(void)         { return [UIFont systemFontOfSize:TGSizeGlyph]; }
UIFont *TGFontGlyphSmall(void)    { return [UIFont systemFontOfSize:TGSizeGlyphSm]; }
UIFont *TGFontPlate(void)         { return [UIFont boldSystemFontOfSize:TGSizePlate]; }
UIFont *TGFontSwitchTag(void)     { return [UIFont boldSystemFontOfSize:TGSizeSwitchTag]; }
NSString *TGEmojiFaceName(void) {
#if TARGET_OS_IPHONE
	if (NSFoundationVersionNumber > NSFoundationVersionNumber_iOS_6_1 &&
			NSFoundationVersionNumber < NSFoundationVersionNumber_iOS_8_0)
		return @"AppleColorEmoji";
#endif
	return @"AppleColorEmojiCompat";
}

UIFont *TGFontEmoji(void) {
	return [UIFont fontWithName:TGEmojiFaceName() size:TGSizeEmoji]
		?: [UIFont fontWithName:@"AppleColorEmoji" size:TGSizeEmoji]
		?: [UIFont fontWithName:@"Apple Color Emoji" size:TGSizeEmoji]
		?: [UIFont systemFontOfSize:TGSizeEmoji];
}
UIFont *TGFontEmojiSmall(void) {
	return [UIFont fontWithName:TGEmojiFaceName() size:TGSizeEmojiSm]
		?: [UIFont fontWithName:@"AppleColorEmoji" size:TGSizeEmojiSm]
		?: [UIFont fontWithName:@"Apple Color Emoji" size:TGSizeEmojiSm]
		?: [UIFont systemFontOfSize:TGSizeEmojiSm];
}
UIFont *TGFontEmojiMeta(void)     {
	return [UIFont fontWithName:TGEmojiFaceName() size:TGSizeMeta]
		?: [UIFont fontWithName:@"AppleColorEmoji" size:TGSizeMeta]
		?: [UIFont fontWithName:@"Apple Color Emoji" size:TGSizeMeta]
		?: [UIFont fontWithName:@"OpenMojiColor" size:TGSizeMeta]
		?: [UIFont fontWithName:@"OpenMoji" size:TGSizeMeta]
		?: [UIFont systemFontOfSize:TGSizeMeta];
}
UIFont *TGFontEmojiLarge(void) {
	return [UIFont fontWithName:TGEmojiFaceName() size:TGSizeEmojiLg]
		?: [UIFont fontWithName:@"AppleColorEmoji" size:TGSizeEmojiLg]
		?: [UIFont fontWithName:@"Apple Color Emoji" size:TGSizeEmojiLg]
		?: [UIFont systemFontOfSize:TGSizeEmojiLg];
}

UIColor *TGColourSecretKey(NSInteger index) {
	static const unsigned int rgb[] = {0xFFFFFF, 0xD5E6F3, 0x2D5775, 0x2F99C9};
	unsigned int c = rgb[(NSUInteger)index % 4];
	return [UIColor colorWithRed:((c >> 16) & 0xFF) / 255.0f green:((c >> 8) & 0xFF) / 255.0f
							blue:(c & 0xFF) / 255.0f alpha:1.0f];
}

UIColor *TGColourVideoChat(TGVideoChatColour role) {
	static const uint32_t rgb[] = {
		0x000000, 0, 0x25272E, 0x21477D, 0x34C659, 0x330D0B, 0xFF3B30,
		0x55B3F8, 0x55ADFE, 0x33C659, 0x0BA8A5, 0x3252EF, 0xC64688,
		0x33C758, 0x42A2FF, 0xFFFFFF, 0, 0, 0x4F5352,
	};
	switch (role){
		case TGVideoChatPanel:     return [UIColor colorWithWhite:0.1f alpha:1.0f];
		case TGVideoChatSecondary: return [UIColor colorWithWhite:1.0f alpha:0.5f];
		case TGVideoChatGlyphIdle: return [UIColor colorWithWhite:1.0f alpha:0.4f];
		default: break;
	}
	if (role < 0 || role >= (NSInteger)(sizeof(rgb) / sizeof(rgb[0])))
		return [UIColor whiteColor];
	uint32_t c = rgb[role];
	UIColor *colour = [UIColor colorWithRed:((c >> 16) & 0xFF) / 255.0f green:((c >> 8) & 0xFF) / 255.0f
									   blue:(c & 0xFF) / 255.0f alpha:1.0f];
	return role == TGVideoChatControl ? [colour colorWithAlphaComponent:0.72f] : colour;
}

UIColor *TGColourLink(void) {
	return [UIColor colorWithRed:0.18f green:0.54f blue:0.92f alpha:1.0f];
}

UIColor *TGColourCodeBackground(void) {
	return [UIColor colorWithWhite:0.5f alpha:0.15f];
}

UIColor *TGColourCodeBlockBackground(void) {
	return [UIColor colorWithWhite:0.5f alpha:0.25f];
}

// The icon tile hues, one function each. TGRGB is handy but carries no
// meaning across the twenty-four places that called it; these do.
#define TGTILE(r, g, b) [UIColor colorWithRed:(r) green:(g) blue:(b) alpha:1.0f]
UIColor *TGIconTileViolet(void) { return TGTILE(0.35f, 0.34f, 0.84f); }
UIColor *TGIconTilePurple(void) { return TGTILE(0.53f, 0.24f, 0.75f); }
UIColor *TGIconTileOrchid(void) { return TGTILE(0.69f, 0.32f, 0.87f); }
UIColor *TGIconTileSky(void)    { return TGTILE(0.20f, 0.60f, 0.86f); }
UIColor *TGIconTileAzure(void)  { return TGTILE(0.00f, 0.48f, 1.00f); }
UIColor *TGIconTileCyan(void)   { return TGTILE(0.20f, 0.75f, 0.86f); }
UIColor *TGIconTileGreen(void)  { return TGTILE(0.29f, 0.85f, 0.39f); }
UIColor *TGIconTileAmber(void)  { return TGTILE(1.00f, 0.58f, 0.00f); }
UIColor *TGIconTileGold(void)   { return TGTILE(1.00f, 0.80f, 0.00f); }
UIColor *TGIconTileCoral(void)  { return TGTILE(1.00f, 0.18f, 0.33f); }
UIColor *TGIconTileRed(void)    { return TGTILE(1.00f, 0.23f, 0.18f); }
UIColor *TGIconTileGrey(void)   { return TGTILE(0.56f, 0.56f, 0.58f); }
UIColor *TGIconTileSlate(void)  { return TGTILE(0.45f, 0.45f, 0.50f); }

/// Telegram's seven name colours by slot: red, orange, violet, green, cyan,
/// blue, pink - the order of the schema's built-in accent ids 0-6.
static UIColor *TGColourNameSlot(NSUInteger slot, BOOL dark) {
	static const uint32_t light[7] = {0xCC5049, 0xD67722, 0x955CDB, 0x40A920,
									  0x309EBA, 0x368AD1, 0xC7508B};
	static const uint32_t night[7] = {0xFC5C51, 0xFA790F, 0x895DD5, 0x0FB297,
									  0x00C1A6, 0x3CA5EC, 0xD54FAF};
	uint32_t c = (dark ? night : light)[slot % 7];
	return TGTILE(((c >> 16) & 0xFF) / 255.0f, ((c >> 8) & 0xFF) / 255.0f, (c & 0xFF) / 255.0f);
}

UIColor *TGColourPeerName(int64_t colourId, BOOL dark) {
	// The placeholder palette in TGIcons+Avatars picks through the same
	// [0,7,4,1,6,3,5] order, so a name never disagrees with the circle beside
	// it; its eighth slot repeats red.
	static const NSUInteger order[7] = {0, 7, 4, 1, 6, 3, 5};
	return TGColourNameSlot(order[(NSUInteger)llabs(colourId) % 7] % 7, dark);
}

UIColor *TGColourAccentName(NSInteger accentId, NSArray *accentColors, BOOL dark) {
	if (accentId < 0)
		return nil;
	if (accentId < 7)
		return TGColourNameSlot((NSUInteger)accentId, dark);
	for (NSDictionary *colour in accentColors){
		if (![colour isKindOfClass:NSDictionary.class] ||
				[colour[@"id"] integerValue] != accentId)
			continue;
		NSArray *shades = colour[dark ? @"dark_theme_colors" : @"light_theme_colors"];
		if ([shades isKindOfClass:NSArray.class] && shades.count){
			uint32_t c = (uint32_t)[shades[0] unsignedIntValue];
			return TGTILE(((c >> 16) & 0xFF) / 255.0f, ((c >> 8) & 0xFF) / 255.0f, (c & 0xFF) / 255.0f);
		}
		return TGColourAccentName([colour[@"built_in_accent_color_id"] integerValue], nil, dark);
	}
	return nil;
}

UIColor *TGColourFromRGB(uint32_t c) {
	return TGTILE(((c >> 16) & 0xFF) / 255.0f, ((c >> 8) & 0xFF) / 255.0f, (c & 0xFF) / 255.0f);
}

UIColor *TGColourProfileAccent(NSInteger accentId, NSArray *profileAccentColors, BOOL dark) {
	if (accentId < 0)
		return nil;
	for (NSDictionary *colour in profileAccentColors){
		if (![colour isKindOfClass:NSDictionary.class] ||
				[colour[@"id"] integerValue] != accentId)
			continue;
		NSDictionary *set = colour[dark ? @"dark_theme_colors" : @"light_theme_colors"];
		NSArray *palette = [set isKindOfClass:NSDictionary.class] ? set[@"palette_colors"] : nil;
		if (![palette isKindOfClass:NSArray.class] || !palette.count)
			return nil;
		uint32_t c = (uint32_t)[palette[0] unsignedIntValue];
		return TGTILE(((c >> 16) & 0xFF) / 255.0f, ((c >> 8) & 0xFF) / 255.0f, (c & 0xFF) / 255.0f);
	}
	return nil;
}

UIFont *TGFontAtSize(CGFloat size)       { return [UIFont systemFontOfSize:size]; }
UIFont *TGFontBoldAtSize(CGFloat size)   { return [UIFont boldSystemFontOfSize:size]; }
UIFont *TGFontItalicAtSize(CGFloat size) { return [UIFont italicSystemFontOfSize:size]; }

UIFont *TGFontCodeAtSize(CGFloat size) {
	return [UIFont fontWithName:@"Courier" size:size]
		?: [UIFont fontWithName:@"CourierNewPSMT" size:size]
		?: [UIFont systemFontOfSize:size];
}

UIFont *TGFontMediumAtSize(CGFloat size) {
	// Medium is not a system weight on this OS; ask for the face by name and
	// fall back to bold where it is missing.
	return [UIFont fontWithName:@"HelveticaNeue-Medium" size:size]
		   ?: [UIFont boldSystemFontOfSize:size];
}

@implementation TGWallpaperPreset
+ (instancetype)presetWithName:(NSString *)name color:(UIColor *)color {
	TGWallpaperPreset *p = [[TGWallpaperPreset alloc] init];
	p.name = name;
	p.topColor = color;
	p.bottomColor = color;
	p.isGradient = NO;
	return p;
}
+ (instancetype)presetWithName:(NSString *)name top:(UIColor *)top bottom:(UIColor *)bottom {
	TGWallpaperPreset *p = [[TGWallpaperPreset alloc] init];
	p.name = name;
	p.topColor = top;
	p.bottomColor = bottom;
	p.isGradient = YES;
	return p;
}
@end

static UIColor *TGWallpaperHex(uint32_t hex) {
	return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0f
						   green:((hex >> 8) & 0xFF) / 255.0f
							blue:(hex & 0xFF) / 255.0f
						   alpha:1.0f];
}

NSArray *TGWallpaperPalettePresets(void) {
	static NSArray *presets = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		presets = @[
			[TGWallpaperPreset presetWithName:@"Classic Blue" color:TGWallpaperHex(0x517DA2)],
			[TGWallpaperPreset presetWithName:@"Dark Slate" color:TGWallpaperHex(0x17212B)],
			[TGWallpaperPreset presetWithName:@"Day Sky" top:TGWallpaperHex(0x5C9ECE) bottom:TGWallpaperHex(0xE4F1FA)],
			[TGWallpaperPreset presetWithName:@"Nightfall" top:TGWallpaperHex(0x141E30) bottom:TGWallpaperHex(0x243B55)],
			[TGWallpaperPreset presetWithName:@"Ocean Deep" top:TGWallpaperHex(0x1B3B6F) bottom:TGWallpaperHex(0x212F45)],
			[TGWallpaperPreset presetWithName:@"Sunset Coral" top:TGWallpaperHex(0xFA709A) bottom:TGWallpaperHex(0xFEE140)],
			[TGWallpaperPreset presetWithName:@"Royal Lavender" top:TGWallpaperHex(0x6A11CB) bottom:TGWallpaperHex(0x2575FC)],
			[TGWallpaperPreset presetWithName:@"Emerald Mint" top:TGWallpaperHex(0x0BA360) bottom:TGWallpaperHex(0x3CBA92)],
			[TGWallpaperPreset presetWithName:@"Peach Sunrise" top:TGWallpaperHex(0xED4264) bottom:TGWallpaperHex(0xFFEDBC)],
			[TGWallpaperPreset presetWithName:@"Solid Mint" color:TGWallpaperHex(0x70C1B3)],
			[TGWallpaperPreset presetWithName:@"Solid Charcoal" color:TGWallpaperHex(0x264653)],
			[TGWallpaperPreset presetWithName:@"Solid Amber" color:TGWallpaperHex(0xE76F51)],
		];
	});
	return presets;
}


// vim:ft=objc

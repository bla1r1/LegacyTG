//
// TGGiftViewController.m - detail screen for a received gift.
//
#import "TGGiftViewController.h"
#import "TGGiftViewController+Actions.h"
#import "TGLocalization.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGLottieView.h"
#import "TGIcons.h"
#import "TGCapabilities.h"
#import "TGMessageLayout.h"
#import "TGGiftText.h"
#import "TGRows.h"
#import "TGMessageStore.h"
#import "TGStarsStore.h"
#import "TGAlertSheet.h"
#import "TGSnackbar.h"
#import "TGDownloadPriority.h"
#import "TGUIFormat.h"
#import "TGPageHeaderView.h"
#import "TGBarItem.h"

static const CGFloat kArtSide = TGMetricProfilePhotoSide;
static const CGFloat kRGBDivisor = 255.0f;

static UIImage *TGGiftRadialGradient(int32_t centerColor, int32_t edgeColor, CGFloat side) {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cache = [[NSCache alloc] init];
	});
	NSString *key = [NSString stringWithFormat:@"%x-%x@%g", centerColor, edgeColor, side];
	UIImage *cached = [cache objectForKey:key];
	if (cached)
		return cached;

	CGFloat rC = ((centerColor >> 16) & 0xFF) / kRGBDivisor;
	CGFloat gC = ((centerColor >> 8)  & 0xFF) / kRGBDivisor;
	CGFloat bC = ( centerColor        & 0xFF) / kRGBDivisor;

	CGFloat rE = ((edgeColor >> 16) & 0xFF) / kRGBDivisor;
	CGFloat gE = ((edgeColor >> 8)  & 0xFF) / kRGBDivisor;
	CGFloat bE = ( edgeColor        & 0xFF) / kRGBDivisor;

	CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
	CGFloat components[8] = {
		rC, gC, bC, 1.0f,
		rE, gE, bE, 1.0f
	};
	CGFloat locations[2] = { 0.0f, 1.0f };
	CGGradientRef gradient = CGGradientCreateWithColorComponents(colorSpace, components, locations, 2);

	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, [UIScreen mainScreen].scale);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGPoint center = CGPointMake(TGHalf(side), TGHalf(side));
	CGFloat radius = side;
	CGContextDrawRadialGradient(ctx, gradient, center, 0, center, radius, kCGGradientDrawsAfterEndLocation);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();

	CGGradientRelease(gradient);
	CGColorSpaceRelease(colorSpace);

	if (image)
		[cache setObject:image forKey:key];
	return image;
}

@interface TGGiftViewController ()
@property (nonatomic, copy, readwrite) NSDictionary *gift;
@property (nonatomic, strong) TGLottieView *lottieView;
@property (nonatomic, assign) int64_t requestedUserId;
/// The sender line in the table header. The name may arrive after the header
/// is built, and the header is not a cell, so it is updated in place.
@property (nonatomic, weak) UILabel *senderLabel;
/// The publishing channel's username, once asked for.
@property (nonatomic, copy) NSString *releasedByUsername;
@end

@implementation TGGiftViewController

- (instancetype)initWithGift:(NSDictionary *)gift {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self) {
		_gift = [gift copy] ?: @{};
	}
	return self;
}

- (instancetype)init {
	return [self initWithGift:@{}];
}

- (instancetype)initWithStyle:(UITableViewStyle)style {
	return [self initWithGift:@{}];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[_lottieView stop];
	_lottieView = nil;
}

- (void)changeGift:(NSDictionary *)changes {
	NSMutableDictionary *gift = [self.gift mutableCopy];
	[gift addEntriesFromDictionary:changes];
	self.gift = gift;
	[self rebuildSections];
}

- (NSString *)currentGiftId {
	id rid = self.gift[@"receivedGiftId"];
	if ([rid isKindOfClass:[NSString class]] && [rid length] > 0)
		return rid;
	if ([self.gift[@"isCollectible"] boolValue]) {
		return [NSString stringWithFormat:@"col_%@_%ld", self.gift[@"title"] ?: @"", (long)[self.gift[@"number"] integerValue]];
	}
	return [NSString stringWithFormat:@"reg_%lld_%lld", [self.gift[@"giftId"] longLongValue], [self.gift[@"starCount"] longLongValue]];
}

- (NSString *)giftNote {
	id note = self.gift[@"note"];
	if ([note isKindOfClass:[NSString class]] && [note length] > 0)
		return note;
	id msg = self.gift[@"message"];
	if ([msg isKindOfClass:[NSString class]] && [msg length] > 0)
		return msg;
	return @"";
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.pageKind = TGPageKindDetail;
	self.title = TGLocalized(@"Gift");


	[self applyTheme];
	[self setupTableHeader];
	[self rebuildSections];
	[self requestPublisherIfNeeded];
	[self updateMoreButton];

	// iOS 6 chrome: the navigation bar stays, with Back when pushed and Close
	// when this is the first screen of a sheet. A bar-less page with a
	// floating X was the later iOS look.
	if (self.navigationController.viewControllers.firstObject == self)
		self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleClose
				target:self action:@selector(closeTapped)];

}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self applyTheme];
	if (self.lottieView.loaded && [TGCapabilities canPlayAnimatedStickers] && [TGCapabilities animatedStickersWanted]) {
		[self.lottieView play];
	}
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.lottieView stop];
}

- (void)closeTapped {
	if (self.navigationController.presentingViewController)
		[self.navigationController dismissViewControllerAnimated:YES completion:nil];
	else
		[self.navigationController popViewControllerAnimated:YES];
}

- (void)applyTheme {
	[super applyTheme];
	[[TGTheme shared] styleNavigationBar:self.navigationController.navigationBar];
}

- (NSString *)headerTitleText {
	if ([self.gift[@"isCollectible"] boolValue]) {
		NSString *title = [self.gift[@"title"] isKindOfClass:[NSString class]] ? self.gift[@"title"] : @"";
		NSInteger number = [self.gift[@"number"] integerValue];
		if (title.length > 0 && number > 0) {
			return [NSString stringWithFormat:@"%@ #%ld", title, (long)number];
		} else if (number > 0) {
			return [NSString stringWithFormat:@"#%ld", (long)number];
		} else if (title.length > 0) {
			return title;
		}
		return @"Gift";
	} else {
		NSInteger stars = [self.gift[@"starCount"] integerValue];
		if (stars > 0) {
			return TGLocalizedFormat(@"%@ Stars", @(stars));
		}
		NSString *title = [self.gift[@"title"] isKindOfClass:[NSString class]] ? self.gift[@"title"] : @"";
		return title.length > 0 ? title : @"Gift";
	}
}

- (void)setupTableHeader {
	CGFloat width = self.tableView.bounds.size.width;
	if (width <= 0)
		width = TGMetricScreenWidth;

	// The sender belongs under the art, not in a "From" row below it.
	TGPageHeaderView *header = [[TGPageHeaderView alloc] initWithWidth:width
			artSide:kArtSide title:[self headerTitleText] subtitle:[self senderText]
			text:nil];
	self.senderLabel = header.subtitleLabel;
	UIView *artContainer = header.artView;
	artContainer.layer.cornerRadius = TGMetricCornerCard;
	artContainer.clipsToBounds = YES;

	BOOL isCollectible = [self.gift[@"isCollectible"] boolValue];
	if (isCollectible) {
		UIImageView *bg = [[UIImageView alloc] initWithFrame:artContainer.bounds];
		bg.contentMode = UIViewContentModeScaleAspectFill;
		bg.clipsToBounds = YES;
		[artContainer addSubview:bg];

		int32_t centerColor = [self.gift[@"backdropCenterColor"] intValue];
		int32_t edgeColor = [self.gift[@"backdropEdgeColor"] intValue];
		__weak typeof(bg) weakBg = bg;
		__weak typeof(self) weakSelf = self;
		NSString *giftId = [self currentGiftId];

		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			UIImage *bgImage = TGGiftRadialGradient(centerColor, edgeColor, kArtSide);
			dispatch_async(dispatch_get_main_queue(), ^{
				if (weakSelf && [weakSelf.currentGiftId isEqualToString:giftId]) {
					weakBg.image = bgImage;
				}
			});
		});
	}
	// A regular gift's sticker stands on the page, with no white card under
	// it: only a collectible brings its own backdrop.

	UIImageView *stillView = [[UIImageView alloc] initWithFrame:artContainer.bounds];
	stillView.contentMode = UIViewContentModeScaleAspectFit;
	stillView.clipsToBounds = YES;
	[artContainer addSubview:stillView];

	TGLottieView *lottie = [[TGLottieView alloc] initWithFrame:artContainer.bounds];
	lottie.clipsToBounds = YES;
	[artContainer addSubview:lottie];
	self.lottieView = lottie;

	NSNumber *stillId = isCollectible ? self.gift[@"modelThumbFileId"] : (self.gift[@"thumbFileId"] ?: self.gift[@"stickerThumbFileId"]);
	NSNumber *stickerId = isCollectible ? self.gift[@"modelStickerFileId"] : self.gift[@"stickerFileId"];
	// A gift of Stars with no sticker of its own shows the Star, as the
	// official sheet does, instead of an empty frame.
	if ([stillId integerValue] <= 0 && [stickerId integerValue] <= 0)
		stillView.image = [TGIcons glyphNamed:@"star" colour:TGIconTileGold()
				side:TGHalf(kArtSide)];
	stillView.contentMode = stillView.image ? UIViewContentModeCenter
			: UIViewContentModeScaleAspectFit;

	__weak typeof(self) weakSelf = self;
	__weak typeof(stillView) weakStill = stillView;
	__weak typeof(lottie) weakLottie = lottie;
	NSString *giftId = [self currentGiftId];

	if ([stillId isKindOfClass:[NSNumber class]] && [stillId integerValue] > 0) {
		[[TGMessageStore shared] downloadFile:stillId.integerValue
							   priority:TGDownloadPriorityOnScreen
							 completion:^(NSString *path){
			if (!path.length) return;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
				UIImage *img = [TGIcons decodedImageAtPath:path
											   fittingSize:CGSizeMake(kArtSide, kArtSide)
													  fill:NO
													 scale:[UIScreen mainScreen].scale];
				if (!img) return;
				dispatch_async(dispatch_get_main_queue(), ^{
					if (weakSelf && [weakSelf.currentGiftId isEqualToString:giftId]) {
						weakStill.image = img;
					}
				});
			});
		}];
	}

	if ([stickerId isKindOfClass:[NSNumber class]] && [stickerId integerValue] > 0) {
		[[TGMessageStore shared] downloadFile:stickerId.integerValue
							   priority:TGDownloadPriorityOnScreen
							 completion:^(NSString *path){
			if (!path.length) return;
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!weakSelf || ![weakSelf.currentGiftId isEqualToString:giftId])
					return;
				BOOL canPlay = [TGCapabilities canPlayAnimatedStickers] && [TGCapabilities animatedStickersWanted];
				weakLottie.onStickerReady = ^{
					if (!weakSelf || ![weakSelf.currentGiftId isEqualToString:giftId])
						return;
					if (canPlay) {
						[weakLottie play];
					} else {
						[weakLottie stop];
					}
				};
				if ([weakLottie loadStickerFile:path]) {
					if (canPlay) {
						[weakLottie play];
					} else {
						[weakLottie stop];
					}
				}
			});
		}];
	}

	self.tableView.tableHeaderView = header;
}

- (NSString *)senderText {
	NSString *name = [self senderDisplayName];
	return TGGiftSenderText(name) ?: TGGiftReleasedByText(self.releasedByUsername);
}

/// The channel that published the gift names itself under the title by its
/// username; a gift from a channel without one says nothing there.
- (void)requestPublisherIfNeeded {
	int64_t chatId = [self.gift[@"publisherChatId"] longLongValue];
	if (!chatId)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] chatProfile:chatId completion:^(NSDictionary *info){
		NSString *username = [info[@"username"] isKindOfClass:NSString.class] ? info[@"username"] : @"";
		if (!username.length)
			return;
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftViewController *me = weakSelf;
			if (!me)
				return;
			me.releasedByUsername = username;
			// The header sized itself without the line; build it again.
			if (!me.senderLabel.text.length)
				[me setupTableHeader];
		});
	}];
}

- (void)requestSenderUserIfNeeded:(int64_t)userId {
	if (self.requestedUserId == userId || userId == 0)
		return;
	self.requestedUserId = userId;
	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] ensureUserName:userId completion:^{
		dispatch_async(dispatch_get_main_queue(), ^{
			TGGiftViewController *me = weakSelf;
			if (!me) return;
			// The sender is in the header, not row 0 (which is Date now).
			me.senderLabel.text = [me senderText];
			[me.senderLabel setNeedsLayout];
		});
	}];
}

- (NSString *)senderDisplayName {
	if ([self.gift[@"isPrivate"] boolValue]) {
		return @"Hidden";
	}

	int64_t userId = [self.gift[@"senderUserId"] longLongValue];
	if (userId > 0) {
		NSString *userName = [[TGMessageStore shared] nameForUserId:userId];
		if (userName.length > 0) {
			return userName;
		}
		[self requestSenderUserIfNeeded:userId];
		return @"";
	}

	int64_t chatId = [self.gift[@"senderChatId"] longLongValue];
	if (chatId != 0) {
		NSString *chatTitle = [[TGMessageStore shared] titleForChat:chatId];
		if (chatTitle.length > 0) {
			return chatTitle;
		}
	}

	return @"";
}

/// The name of a person or chat the gift dictionary names as <prefix>UserId
/// or <prefix>ChatId. An unknown user is fetched and the rows rebuilt.
- (NSString *)nameForPrefix:(NSString *)prefix {
	int64_t userId = [self.gift[[prefix stringByAppendingString:@"UserId"]] longLongValue];
	if (userId) {
		NSString *name = [[TGMessageStore shared] nameForUserId:userId];
		if (name.length)
			return name;
		__weak typeof(self) weakSelf = self;
		[[TGMessageStore shared] ensureUserName:userId completion:^{
			dispatch_async(dispatch_get_main_queue(), ^{
				TGGiftViewController *me = weakSelf;
				if (me && [[TGMessageStore shared] nameForUserId:userId].length)
					[me rebuildSections];
			});
		}];
		return @"";
	}
	int64_t chatId = [self.gift[[prefix stringByAppendingString:@"ChatId"]] longLongValue];
	return chatId ? ([[TGMessageStore shared] titleForChat:chatId] ?: @"") : @"";
}

- (NSString *)formattedDate {
	NSNumber *unix = self.gift[@"date"];
	double stamp = [unix isKindOfClass:[NSNumber class]] ? unix.doubleValue : 0;
	return TGAppDate(stamp, NSDateFormatterMediumStyle, NSDateFormatterNoStyle) ?: @"";
}

#pragma mark - rows

- (NSString *)detailForTitle:(NSString *)title {
	if ([title isEqualToString:TGLocalized(@"Date")])
		return [self formattedDate];
	if ([title isEqualToString:TGLocalized(@"Model")])
		return TGGiftAttributeDetail(self.gift[@"modelName"], self.gift[@"modelRarity"]);
	if ([title isEqualToString:TGLocalized(@"Symbol")])
		return TGGiftAttributeDetail(self.gift[@"symbolName"], self.gift[@"symbolRarity"]);
	if ([title isEqualToString:TGLocalized(@"Backdrop")])
		return TGGiftAttributeDetail(self.gift[@"backdropName"], self.gift[@"backdropRarity"]);
	if ([title isEqualToString:TGLocalizedKey(@"Gift.Unique.Owner", @"Owner")]) {
		NSString *name = [self nameForPrefix:@"owner"];
		return name.length ? name : ([self.gift[@"ownerName"] isKindOfClass:NSString.class]
				? self.gift[@"ownerName"] : @"");
	}
	if ([title isEqualToString:TGLocalizedKey(@"Gift.Unique.Telegram", @"Telegram")])
		return [self nameForPrefix:@"host"];
	if ([title isEqualToString:TGLocalizedKey(@"Gift.Unique.Availability", @"Availability")])
		return TGGiftIssuedText([self.gift[@"issuedCount"] longLongValue],
				[self.gift[@"issuedTotal"] longLongValue]);
	if ([self.gift[@"isCollectible"] boolValue])
		return TGGiftValueText(self.gift);
	NSInteger stars = [self.gift[@"starCount"] integerValue];
	// The pack only has the "%@ Stars" form; a one-star gift used to fall
	// back to English through the missing singular.
	return TGLocalizedFormat(@"%@ Stars", @(stars));
}

- (void)rebuildSections {
	NSMutableArray *rows = [NSMutableArray array];
	for (NSString *title in TGGiftDetailRowTitles(self.gift))
		[rows addObject:TGTapRow(title, [self detailForTitle:title], nil)];

	// Official ends the table with who first gave the gift, as a line of text
	// under the rows (GiftViewScreen originalInfo).
	if ([self.gift[@"originalDate"] longLongValue] > 0) {
		NSString *line = TGGiftOriginalText([self nameForPrefix:@"originalSender"],
				[self nameForPrefix:@"originalReceiver"],
				TGAppDate([self.gift[@"originalDate"] doubleValue], NSDateFormatterMediumStyle,
						NSDateFormatterNoStyle) ?: @"",
				self.gift[@"originalText"]);
		NSMutableDictionary *row = [TGTapRow(line, nil, nil) mutableCopy];
		row[TGRowTitleLines] = @0;
		row[TGRowRawTitle] = @YES;
		[rows addObject:row];
	}

	NSString *note = [self giftNote];
	if (note.length){
		NSMutableDictionary *row = [TGTapRow(note, nil, nil) mutableCopy];
		row[TGRowTitleLines] = @0;
		[rows addObject:row];
	}

	__weak typeof(self) shownSelf = self;
	NSString *shown = [self visibilityText];
	NSMutableArray *sections = [NSMutableArray arrayWithObject:shown
			? TGSectionWithFooterLink(nil, shown, rows, ^{ [shownSelf toggleVisibility]; })
			: TGSection(nil, nil, rows)];
	NSArray *ownerRows = [self ownerRows];
	if (ownerRows.count)
		[sections addObject:TGSection(nil, nil, ownerRows)];
	NSString *receivedGiftId = [self.gift[@"receivedGiftId"] isKindOfClass:NSString.class]
			? self.gift[@"receivedGiftId"] : @"";
	if (receivedGiftId.length && [self.gift[@"isCollectible"] boolValue]){
		__weak typeof(self) weakSelf = self;
		[sections addObject:TGSection(nil, nil, @[
			TGTapRow(TGLocalized(@"Sell for Stars"), nil, ^{
				NSTimeInterval from = [weakSelf.gift[@"nextResaleDate"] doubleValue];
				if (from > [[NSDate date] timeIntervalSince1970]) {
					[TGAlertSheet showMessage:TGGiftDayText(TGLocalized(@"You will be able to resell this gift on %@."), from)
										title:TGLocalized(@"Try Later") inView:weakSelf.view];
					return;
				}
				[TGAlertSheet showInput:TGLocalized(@"Sell for Stars")
								message:TGLocalized(@"Enter Star price (0 to cancel resale)")
							placeholder:@"100"
								   text:@""
								 action:TGLocalized(@"Save")
								 inView:weakSelf.view
							   onSubmit:^(NSString *value){
					int64_t stars = [value longLongValue];
					[[TGStarsStore shared] setGiftResaleStarPrice:MAX((int64_t)0, stars)
												  forReceivedGift:receivedGiftId
													   completion:^(BOOL ok, NSString *error){
						dispatch_async(dispatch_get_main_queue(), ^{
							TGGiftViewController *me = weakSelf;
							if (!me)
								return;
							if (ok)
								[TGSnackbar showInView:me.view
												  text:(stars > 0 ? TGLocalized(@"Listed for Stars.")
																  : TGLocalized(@"Removed from resale."))
											   seconds:2 onCommit:nil];
							else
								[TGAlertSheet showMessage:(error.length ? error : TGLocalized(@"An error occurred."))
													title:TGLocalized(@"Sell for Stars") inView:me.view];
						});
					}];
				}];
			}),
		])];
	}

	if (self.onBuy) {
		__weak typeof(self) weakSelf = self;
		[sections addObject:TGSection(nil, nil, @[TGActionRow(self.buyTitle, ^{
			if (weakSelf)
				weakSelf.onBuy(weakSelf);
		})])];
	}

	self.sections = sections;
	[self reloadRows];
}

@end

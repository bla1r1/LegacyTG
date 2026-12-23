#import "TGGroupCallViewController.h"
#import "TGLocalization.h"
#import "TGTheme.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGIcons.h"
#import "TGRows.h"
#import "TGRowsDataSource.h"
#import "TGGroupCallParticipantCell.h"
#import "TGVideoChatSetupViewController.h"
#import "TGCallMessagesViewController.h"
#import "TGVideoChatStreamViewController.h"
#import "TGChatViewController.h"
#import "TGCallStore.h"
#import "TGGroupStore.h"
#import "TGProfileStore.h"
#import "TGGroupCallEngine.h"
#import "TGObservers.h"
#import "TGCapabilities.h"
#import <objc/runtime.h>
#import "TGPeerStore.h"
#import "TGPresent.h"
#import "TGCallVideoEngine.h"
#import "TGBarItem.h"

static const NSInteger kGCCallButtonLabelTag = 0x7710;
static NSString *const kGCMyTile = @"me";

/// Official's video chat screen (VideoChatScreen): black, video tiles on top,
/// the people on a dark card under them, and one row of 56 pt round controls
/// (speaker, video, microphone, leave). Opening it joins the call; it closes
/// when the call ends, as a private call's screen does.
@interface TGGroupCallViewController ()
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIView *header;
@property (nonatomic, strong) TGRowsDataSource *rowSource;
@property (nonatomic, copy) NSString *shownTitle;
@property (nonatomic, strong) UILabel *noteLabel;
@property (nonatomic, strong) UIBarButtonItem *moreItem;
@property (nonatomic, strong) UIButton *videoButton;
@property (nonatomic, strong) UIButton *speakerButton;
@property (nonatomic, strong) UIButton *muteButton;
@property (nonatomic, strong) UIButton *leaveButton;
@property (nonatomic, strong) UIView *tilesView;
@property (nonatomic, strong) NSMutableDictionary *tiles;
@property (nonatomic, copy) NSArray *tileKeys;
@property (nonatomic, copy) NSString *expandedKey;
@property (nonatomic, strong) UIView *previewView;
@property (nonatomic, strong) NSDictionary *call;
@property (nonatomic, strong) NSArray *participants;
@property (nonatomic, copy) NSString *chatTitle;
@property (nonatomic, assign) BOOL isChannel;
@property (nonatomic, copy) NSString *joinPayload;
@property (nonatomic, copy) NSString *loadError;
@property (nonatomic, strong) NSDate *openedAt;
@property (nonatomic, strong) NSTimer *ticker;
@property (nonatomic, assign) BOOL busy;
@property (nonatomic, assign) BOOL triedJoin;
@property (nonatomic, assign) BOOL wasIn;
@property (nonatomic, assign) BOOL closing;
@property (nonatomic, assign) BOOL offered;
@property (nonatomic, assign) BOOL canStartNew;
@end

@implementation TGGroupCallViewController

- (instancetype)initWithChatId:(int64_t)chatId groupCallId:(int32_t)groupCallId {
	self = [super initWithNibName:nil bundle:nil];
	if (self){
		_chatId = chatId;
		_groupCallId = groupCallId;
		_tiles = [NSMutableDictionary dictionary];
		self.title = TGLocalized(@"Video Chat");
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	if ([self respondsToSelector:@selector(setEdgesForExtendedLayout:)])
		self.edgesForExtendedLayout = UIRectEdgeNone;
	self.view.backgroundColor = TGColourVideoChat(TGVideoChatBackground);
	self.moreItem = [TGBarItem itemWithRole:TGBarRoleMore target:self action:@selector(moreTapped)];
	self.navigationItem.rightBarButtonItem = self.moreItem;
	[self buildTable];
	[self buildControls];
	[self observe];
	[self loadChatAndCall];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self startTicker];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self stopTicker];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
	return UIStatusBarStyleLightContent;
}

/// The clock is the only thing on this screen that needs a timer, and a timer
/// retains its target: leaving it running after the screen is popped keeps the
/// controller and the timer alive together. It runs only while the screen is.
- (void)startTicker {
	[self stopTicker];
	self.ticker = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
			selector:@selector(tick) userInfo:nil repeats:YES];
}

- (void)stopTicker {
	[self.ticker invalidate];
	self.ticker = nil;
}

- (void)dealloc {
	[self.ticker invalidate];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UILabel *)labelWithFont:(UIFont *)font colour:(UIColor *)colour {
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
	label.font = font;
	label.textColor = colour;
	label.textAlignment = NSTextAlignmentCenter;
	label.backgroundColor = [UIColor clearColor];
	return label;
}

/// One page that scrolls: the video tiles are the table's header and the
/// people are its rows, as official's participants view scrolls as one.
- (void)buildTable {
	self.header = [[UIView alloc] initWithFrame:CGRectZero];
	self.tilesView = [[UIView alloc] initWithFrame:CGRectZero];
	[self.header addSubview:self.tilesView];
	self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
	self.table.backgroundColor = [UIColor clearColor];
	self.table.separatorColor = [[TGTheme shared] mediaOverlayColour];
	self.table.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	self.rowSource = [[TGRowsDataSource alloc] initWithTableView:self.table];
	self.rowSource.darkSurface = YES;
	[self.view addSubview:self.table];
}

/// One round control with its lower-case label under it, as official's
/// speaker / video / leave.
- (UIButton *)roundButton:(NSString *)title action:(SEL)action {
	CGFloat side = TGMetricGroupCallButton;
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = CGRectMake(0, 0, side, side);
	button.layer.cornerRadius = TGCornerCapsule(side);
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	button.accessibilityLabel = title;
	UILabel *label = [self labelWithFont:TGFontMeta() colour:TGColourVideoChat(TGVideoChatText)];
	label.tag = kGCCallButtonLabelTag;
	label.text = title;
	[self.view addSubview:label];
	objc_setAssociatedObject(button, &kGCCallButtonLabelTag, label, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	[self.view addSubview:button];
	return button;
}

- (UILabel *)labelOfButton:(UIButton *)button {
	return objc_getAssociatedObject(button, &kGCCallButtonLabelTag);
}

- (void)buildControls {
	self.speakerButton = [self roundButton:TGLocalized(@"audio") action:@selector(toggleSpeaker)];
	// The camera is offered where a private video call is: the same encoder
	// gate (TGCapabilities), not an iOS version.
	if ([TGCapabilities canEncodeVideoCall])
		self.videoButton = [self roundButton:TGLocalized(@"video") action:@selector(toggleMyVideo)];
	self.muteButton = [self roundButton:@"" action:@selector(muteTapped)];
	self.leaveButton = [self roundButton:TGLocalized(@"leave") action:@selector(leaveCall)];
	self.noteLabel = [self labelWithFont:TGFontMeta() colour:TGColourVideoChat(TGVideoChatSecondary)];
	[self.view addSubview:self.noteLabel];
}

- (void)observe {
	__weak typeof(self) weakSelf = self;
	void (^changed)(NSNotification *) = ^(NSNotification *note){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		int32_t callId = [note.userInfo[TGGroupCallIdKey] intValue];
		if (callId && me.groupCallId && callId != me.groupCallId)
			return;
		if (callId)
			me.groupCallId = callId;
		// updateGroupCall carries the new record: an ended call has to reach
		// this screen without another request, or it never closes.
		id value = note.userInfo[TGGroupCallValueKey];
		if ([note.name isEqualToString:TGGroupCallChangedNotification] && [value isKindOfClass:NSDictionary.class])
			me.call = value;
		[me reload];
	};
	[TGObservers observe:TGGroupCallChangedNotification owner:self usingBlock:changed];
	[TGObservers observe:TGGroupCallParticipantsChangedNotification owner:self usingBlock:changed];
	[TGObservers observe:TGGroupCallMessagesChangedNotification owner:self usingBlock:changed];
	[TGObservers observe:TGGroupCallEngineStateChangedNotification owner:self usingBlock:^(NSNotification *note){
		[weakSelf reload];
	}];
	[TGObservers observe:TGThemeChangedNotification owner:self usingBlock:^(NSNotification *note){
		[weakSelf reload];
	}];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGRect b = self.view.bounds;
	if (b.size.width <= 0)
		return;
	CGFloat w = b.size.width;
	CGFloat controlsY = b.size.height - TGMetricGroupCallControls;
	CGFloat pad = TGMetricPadLarge;

	CGFloat tableH = MAX(TGMetricZero, controlsY - TGMetricLineCaption - TGMetricPad);
	self.table.frame = CGRectMake(0, 0, w, tableH);
	CGFloat tilesH = [self layoutTilesInWidth:w - TGDoubled(pad) maxHeight:tableH - TGDoubled(pad)];
	self.tilesView.frame = CGRectMake(pad, pad, w - TGDoubled(pad), tilesH);
	CGFloat headerH = tilesH > 0 ? tilesH + TGDoubled(pad) : 0;
	if (self.header.bounds.size.height != headerH || self.header.bounds.size.width != w){
		// A table re-reads its header's height only when it is set again.
		self.header.frame = CGRectMake(0, 0, w, headerH);
		self.table.tableHeaderView = headerH > 0 ? self.header : nil;
	}

	// Official's row: speaker, video, microphone, leave, 56 pt each with at
	// most 33 pt between, centred.
	NSMutableArray *row = [NSMutableArray array];
	[row addObject:self.speakerButton];
	if (self.videoButton) [row addObject:self.videoButton];
	if (!self.muteButton.hidden) [row addObject:self.muteButton];
	[row addObject:self.leaveButton];
	CGFloat side = TGMetricGroupCallButton;
	CGFloat used = side * row.count;
	CGFloat gap = MIN(TGMetricGroupCallGapMax, floorf((w - TGDoubled(pad) - used) / MAX(1, (CGFloat)row.count - 1)));
	CGFloat x = TGHalf(w - used - gap * (row.count - 1));
	CGFloat midY = controlsY + TGHalf(TGMetricGroupCallControls) - TGMetricPadLarge;
	for (UIButton *button in row){
		button.center = CGPointMake(x + TGHalf(side), midY);
		x += side + gap;
		[self placeLabelOfButton:button];
	}
	self.noteLabel.frame = CGRectMake(TGMetricPad, controlsY - TGMetricLineCaption,
			w - TGDoubled(TGMetricPad), TGMetricLineCaption);
	if (self.previewView)
		[self layoutPreview];
}

- (void)placeLabelOfButton:(UIButton *)button {
	UILabel *label = [self labelOfButton:button];
	label.frame = CGRectMake(CGRectGetMidX(button.frame) - TGHalf(TGMetricCallLabelWidth),
			CGRectGetMaxY(button.frame) + TGMetricPadSmall, TGMetricCallLabelWidth, TGMetricCallLabelHeight);
}

/// The bar's title and state line, as a chat shows its name and status.
- (void)showTitle:(NSString *)title {
	if ([title isEqualToString:self.shownTitle] && self.navigationItem.titleView)
		return;
	self.shownTitle = title;
	self.navigationItem.titleView = [TGBarItem titleViewWithTitle:title subtitle:nil target:nil action:NULL];
}

- (void)closeScreen {
	if (self.closing)
		return;
	self.closing = YES;
	[self hidePreview];
	UINavigationController *nav = self.navigationController;
	if (nav.topViewController == self)
		[nav popViewControllerAnimated:YES];
	else if ([nav.viewControllers containsObject:self]){
		NSMutableArray *stack = [nav.viewControllers mutableCopy];
		[stack removeObject:self];
		[nav setViewControllers:stack animated:NO];
	}
}

#pragma mark - loading

- (void)loadChatAndCall {
	if (!self.chatId){
		[self loadCall];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared]chatRecordForChat:self.chatId completion:^(NSDictionary *chat){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		NSString *title = chat[@"title"];
		if (title.length)
			me.chatTitle = title;
		me.isChannel = [chat[@"type"][@"is_channel"] boolValue];
		int32_t fromChat = [chat[@"video_chat"][@"group_call_id"] intValue];
		if (!me.groupCallId && fromChat)
			me.groupCallId = fromChat;
		[me loadCall];
	}];
}

- (void)loadCall {
	if (!self.groupCallId){
		[self offerStart];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]groupCall:self.groupCallId completion:^(NSDictionary *call, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		me.call = call;
		me.loadError = call ? nil : (error ?: TGLocalized(@"An error occurred."));
		if (!call){
			[TGAlertSheet showMessage:me.loadError title:TGLocalized(@"Video Chat") inView:me.view];
			[me reload];
			return;
		}
		if (![call[@"isActive"] boolValue] && [call[@"scheduledStartDate"] intValue] <= 0 && !me.wasIn){
			[me offerStart];
			return;
		}
		if ([call[@"isJoined"] boolValue]){
			[[TGCallStore shared]loadGroupCallParticipants:me.groupCallId limit:100
					completion:^(BOOL ok, NSString *why){ [weakSelf reload]; }];
		}
		[me reload];
	}];
}

/// No call running: official offers Start only to who may start one
/// (VoiceChat.CreateNewVoiceChatText); everyone else has nothing here.
- (void)offerStart {
	if (self.offered || !self.chatId){
		[self closeScreen];
		return;
	}
	self.offered = YES;
	int64_t meId = [[TGProfileStore shared].me[@"id"] longLongValue];
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] chatMember:meId inChat:self.chatId completion:^(NSDictionary *member){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!TGGroupCallCanStart(member[@"status"])){
			[me closeScreen];
			return;
		}
		// The disc becomes Start Now; Back leaves without starting.
		me.canStartNew = YES;
		[me reload];
	}];
}

- (void)startNewCall {
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared] createVideoChatInChat:self.chatId title:nil startDate:0 isRtmp:NO
									 completion:^(int32_t callId, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!callId){
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:me.view];
			[me closeScreen];
			return;
		}
		me.groupCallId = callId;
		me.call = nil;
		me.canStartNew = NO;
		[me loadCall];
	}];
}

- (void)reload {
	if (self.closing)
		return;
	self.participants = [[TGCallStore shared]groupCallParticipantSnapshot:self.groupCallId];
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	if (engine.groupCallId == self.groupCallId && engine.state != TGGroupCallEngineStateIdle)
		[engine syncParticipants:self.participants];
	if ([self.call[@"isJoined"] boolValue])
		self.wasIn = YES;
	if (!self.openedAt && self.call)
		self.openedAt = [NSDate date];
	[self updateHeader];
	[self updateControls];
	[self updateVideo];
	self.rowSource.sections = [self participantSections];
	[self.rowSource reloadRows];
	[self.view setNeedsLayout];
	[self applyStep];
}

/// Official's screen is the joined call: open it and you are in; the call
/// ends or drops you and the screen goes, as a private call's does.
- (void)applyStep {
	if (self.busy)
		return;
	switch (TGGroupCallNextStep(self.call, self.triedJoin, self.wasIn)){
		case TGGroupCallStepJoin:
			[self joinCall];
			break;
		case TGGroupCallStepClose:
			if ([TGGroupCallEngine shared].groupCallId == self.groupCallId)
				[[TGGroupCallEngine shared] stop];
			[self closeScreen];
			break;
		default:
			break;
	}
}

- (void)tick {
	[self updateHeader];
}

static NSString *TGGroupCallClock(NSTimeInterval seconds) {
	NSInteger total = (NSInteger)MAX(0, seconds);
	if (total >= 3600)
		return [NSString stringWithFormat:@"%ld:%02ld:%02ld",
				(long)(total / 3600), (long)((total % 3600) / 60), (long)(total % 60)];
	return [NSString stringWithFormat:@"%02ld:%02ld", (long)(total / 60), (long)(total % 60)];
}

/// "Starts in 5 minutes" rather than a device-locale date: the official line
/// is relative, and "Scheduled for %@" in the pack means message sending.
static NSString *TGGroupCallStartsText(int32_t stamp) {
	if (!stamp)
		return @"";
	NSInteger gap = MAX(0, stamp - (int32_t)[[NSDate date] timeIntervalSince1970]);
	NSInteger count;
	NSString *one, *other;
	if (gap < 3600){
		count = MAX(1, gap / 60);
		one = @"%@ minute";
		other = @"%@ minutes";
	} else if (gap < 86400){
		count = gap / 3600;
		one = @"%@ hour";
		other = @"%@ hours";
	} else {
		count = gap / 86400;
		one = @"%@ day";
		other = @"%@ days";
	}
	NSString *value = [NSString stringWithFormat:@"%ld", (long)count];
	NSString *unit = TGLocalizedPluralValue(one, other, value, count);
	return TGLocalizedFormat(@"Starts in %@", unit);
}

- (void)updateHeader {
	if (!self.isViewLoaded)
		return;
	NSString *title = self.call[@"title"];
	if (!title.length)
		title = self.chatTitle;
	if (!title.length)
		title = TGLocalized(@"Video Chat");
	[self showTitle:title];

	if (!self.call){
		[TGBarItem setSubtitle:(self.groupCallId
				? (self.loadError.length ? self.loadError : TGLocalized(@"Connecting..."))
				: nil) onTitleView:self.navigationItem.titleView];
		self.noteLabel.text = nil;
		return;
	}

	NSInteger count = [self.call[@"participantCount"] integerValue];
	NSMutableArray *line = [NSMutableArray array];
	if ([self.call[@"isActive"] boolValue]){
		[line addObject:TGLocalizedPluralValue(@"%@ participant", @"%@ participants",
				[NSString stringWithFormat:@"%ld", (long)count], count)];
		if ([self.call[@"isJoined"] boolValue]){
			NSInteger duration = [self.call[@"duration"] intValue];
			if (duration <= 0 && self.openedAt)
				duration = (NSInteger)MAX(0, -[self.openedAt timeIntervalSinceNow]);
			if (duration > 0)
				[line addObject:TGGroupCallClock(duration)];
		}
	} else if ([self.call[@"scheduledStartDate"] intValue] > 0){
		[line addObject:TGGroupCallStartsText([self.call[@"scheduledStartDate"] intValue])];
	} else {
		[line addObject:TGLocalized(@"Call Ended")];
	}
	if ([self.call[@"recordDuration"] intValue] > 0){
		[line addObject:TGLocalized([self.call[@"isLiveStory"] boolValue]
				? @"Live stream is being recorded"
				: @"Video chat is being recorded")];
	}
	[TGBarItem setSubtitle:[line componentsJoinedByString:@" · "] onTitleView:self.navigationItem.titleView];

	NSString *note = nil;
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	if (self.busy && ![self.call[@"isJoined"] boolValue])
		note = TGLocalized(@"Connecting...");
	else if ([self.call[@"isJoined"] boolValue] && engine.groupCallId == self.groupCallId){
		if (engine.state == TGGroupCallEngineStateConnecting)
			note = TGLocalized(@"Connecting...");
		else if (engine.state == TGGroupCallEngineStateReconnecting)
			note = TGLocalized(@"Reconnecting...");
		else if (engine.state == TGGroupCallEngineStateFailed)
			note = TGLocalized(@"Connection failed");
	}
	self.noteLabel.text = note;
}

#pragma mark - controls

- (BOOL)selfMuted {
	NSDictionary *me = [[TGCallStore shared] currentGroupCallParticipant:self.groupCallId];
	return !me || [me[@"isMutedForAllUsers"] boolValue] || [me[@"isMutedForCurrentUser"] boolValue];
}

/// Official VideoChatActionButtonComponent: off is a dark translucent disc;
/// on is blue while your microphone is off and green while you talk.
- (void)paintControl:(UIButton *)button on:(BOOL)on live:(BOOL)live glyph:(NSString *)glyph {
	button.backgroundColor = TGColourVideoChat(!on ? TGVideoChatControl
			: (live ? TGVideoChatControlLive : TGVideoChatControlMuted));
	[button setImage:[TGIcons glyphNamed:glyph colour:TGColourVideoChat(TGVideoChatText)
									side:TGMetricCallGlyphSide] forState:UIControlStateNormal];
}

/// VideoChatMicButtonComponent's fill: a top-to-bottom gradient in a circle.
static UIImage *TGGroupCallDisc(TGVideoChatColour top, TGVideoChatColour bottom) {
	static NSMutableDictionary *cache;
	NSNumber *key = @(top * 100 + bottom);
	if (!cache)
		cache = [NSMutableDictionary dictionary];
	if (cache[key])
		return cache[key];
	CGFloat side = TGMetricGroupCallButton;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextAddEllipseInRect(ctx, CGRectMake(0, 0, side, side));
	CGContextClip(ctx);
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	NSArray *colours = @[(id)TGColourVideoChat(top).CGColor, (id)TGColourVideoChat(bottom).CGColor];
	CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colours, NULL);
	CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(0, side), 0);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(space);
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (image)
		cache[key] = image;
	return image;
}

/// The microphone's disc says what a tap does: Unmute while you listen, Tap
/// to Mute while you talk, Start for a scheduled call. Its fill is
/// VideoChatMicButtonComponent's gradient for the state.
- (void)updateControls {
	BOOL joined = [self.call[@"isJoined"] boolValue];
	BOOL active = [self.call[@"isActive"] boolValue];
	BOOL scheduled = !active && [self.call[@"scheduledStartDate"] intValue] > 0;
	BOOL muted = [self selfMuted];
	NSDictionary *mine = [[TGCallStore shared] currentGroupCallParticipant:self.groupCallId];
	BOOL forced = joined && [mine[@"isMutedForAllUsers"] boolValue] && ![mine[@"canUnmuteSelf"] boolValue];
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	BOOL live = joined && !muted;

	BOOL speakerOn = engine.speakerEnabled;
	[self paintControl:self.speakerButton on:speakerOn live:live glyph:(speakerOn ? @"speakerOn" : @"speaker")];
	[self labelOfButton:self.speakerButton].text = TGLocalized(speakerOn ? @"speaker" : @"audio");
	if (self.videoButton)
		[self paintControl:self.videoButton on:engine.videoBroadcastActive live:live glyph:@"video"];
	self.leaveButton.backgroundColor = TGColourVideoChat(TGVideoChatLeave);
	[self.leaveButton setImage:[TGIcons glyphNamed:@"close" colour:TGColourVideoChat(TGVideoChatLeaveGlyph)
											  side:TGMetricCallGlyphSide] forState:UIControlStateNormal];

	NSString *title = nil;
	TGVideoChatColour top = TGVideoChatDiscMutedTop, bottom = TGVideoChatDiscMutedBottom;
	UIImage *mic = nil;
	UIColor *white = TGColourVideoChat(TGVideoChatText);
	if (self.canStartNew && !active && !scheduled){
		title = TGLocalized(@"Start Now");
		top = TGVideoChatDiscForcedTop;
		bottom = TGVideoChatDiscForcedBottom;
	} else if (scheduled){
		title = [self.call[@"canBeManaged"] boolValue] ? TGLocalized(@"Start") : nil;
		top = TGVideoChatDiscForcedTop;
		bottom = TGVideoChatDiscForcedBottom;
	} else if (!joined){
		// Joining on its own: the disc waits grey, as official's connecting.
		title = active ? TGLocalized(@"Connecting...") : nil;
		top = bottom = TGVideoChatPanel;
	} else if (forced){
		title = TGLocalized(([mine[@"isHandRaised"] boolValue]) ? @"You asked to speak" : @"Raise Hand");
		top = TGVideoChatDiscForcedTop;
		bottom = TGVideoChatDiscForcedBottom;
		mic = [TGIcons microphoneOffOfSide:TGMetricCallGlyphSide colour:white];
	} else if (muted){
		title = TGLocalized(@"Unmute");
		mic = [TGIcons microphoneOffOfSide:TGMetricCallGlyphSide colour:white];
	} else {
		title = TGLocalized(@"Tap to Mute");
		top = TGVideoChatDiscLiveTop;
		bottom = TGVideoChatDiscLiveBottom;
		mic = [TGIcons microphoneOfSide:TGMetricCallGlyphSide colour:white];
	}
	if (self.muteButton.hidden != !title)
		[self.view setNeedsLayout];
	self.muteButton.hidden = !title;
	[self labelOfButton:self.muteButton].hidden = !title;
	[self labelOfButton:self.muteButton].text = title;
	[self.muteButton setBackgroundImage:TGGroupCallDisc(top, bottom) forState:UIControlStateNormal];
	[self.muteButton setImage:mic ?: [TGIcons microphoneOfSide:TGMetricCallGlyphSide colour:white]
					 forState:UIControlStateNormal];
	// Controls that need you in the call wait until you are.
	self.speakerButton.enabled = joined;
	self.muteButton.enabled = joined || scheduled || self.canStartNew;
	self.videoButton.enabled = joined;
	self.videoButton.alpha = self.speakerButton.alpha = joined ? TGAlphaOpaque : TGAlphaDisabled;
}

- (void)muteTapped {
	if (self.canStartNew && ![self.call[@"isActive"] boolValue] && [self.call[@"scheduledStartDate"] intValue] <= 0)
		[self startNewCall];
	else if (![self.call[@"isActive"] boolValue] && [self.call[@"scheduledStartDate"] intValue] > 0)
		[self startScheduled];
	else if (![self.call[@"isJoined"] boolValue])
		[self joinCall];
	else {
		NSDictionary *mine = [[TGCallStore shared] currentGroupCallParticipant:self.groupCallId];
		if ([mine[@"isMutedForAllUsers"] boolValue] && ![mine[@"canUnmuteSelf"] boolValue])
			[self toggleSelfHand];
		else
			[self toggleSelfMuted];
	}
}

#pragma mark - video tiles

/// Official puts a tile above the list for everyone with video on: your
/// camera, and the others. The engine carries one incoming picture, which
/// goes to the first of the others; the rest show their photo until the
/// picture comes.
- (void)updateVideo {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	BOOL mineCall = engine.groupCallId == self.groupCallId;
	NSMutableArray *keys = [NSMutableArray array];
	NSMutableDictionary *who = [NSMutableDictionary dictionary];
	if (mineCall && engine.videoBroadcastActive)
		[keys addObject:kGCMyTile];
	for (NSDictionary *participant in self.participants){
		if ([participant[@"isCurrentUser"] boolValue] || ![participant[@"hasVideo"] boolValue])
			continue;
		NSString *key = [NSString stringWithFormat:@"%@", participant[@"senderKey"] ?: participant[@"userId"]];
		[keys addObject:key];
		who[key] = participant;
	}
	if (self.expandedKey && ![keys containsObject:self.expandedKey])
		self.expandedKey = nil;
	if (![keys isEqualToArray:self.tileKeys]){
		for (NSString *key in self.tiles.allKeys)
			if (![keys containsObject:key]){
				[self.tiles[key] removeFromSuperview];
				[self.tiles removeObjectForKey:key];
			}
		self.tileKeys = keys;
	}
	UIView *remote = mineCall && engine.remoteVideoActive ? engine.videoEngine.remoteVideoView : nil;
	BOOL remoteGiven = NO;
	for (NSString *key in keys){
		UIView *tile = self.tiles[key];
		if (!tile){
			tile = [self tileView];
			self.tiles[key] = tile;
			[self.tilesView addSubview:tile];
		}
		UIView *picture = nil;
		NSString *name = nil;
		int64_t peer = 0;
		if ([key isEqualToString:kGCMyTile]){
			picture = engine.videoEngine.localPreviewView;
			name = [[TGProfileStore shared].me[@"first_name"] description];
		} else {
			NSDictionary *participant = who[key];
			name = participant[@"name"];
			peer = [participant[@"userId"] longLongValue] ?: [participant[@"chatId"] longLongValue];
			if (remote && !remoteGiven){
				picture = remote;
				remoteGiven = YES;
			}
		}
		[self fillTile:tile picture:picture name:name peer:peer];
	}
}

- (UIView *)tileView {
	UIView *tile = [[UIView alloc] initWithFrame:CGRectZero];
	tile.backgroundColor = TGColourVideoChat(TGVideoChatPanel);
	tile.layer.cornerRadius = TGMetricCornerCard;
	tile.clipsToBounds = YES;
	UIImageView *avatar = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0,
			TGMetricGroupCallAvatar, TGMetricGroupCallAvatar)];
	avatar.tag = 1;
	[tile addSubview:avatar];
	UILabel *name = [self labelWithFont:TGFontSubheadStrong() colour:TGColourVideoChat(TGVideoChatText)];
	name.textAlignment = NSTextAlignmentLeft;
	name.tag = 2;
	[tile addSubview:name];
	[tile addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tileTapped:)]];
	return tile;
}

- (void)fillTile:(UIView *)tile picture:(UIView *)picture name:(NSString *)name peer:(int64_t)peer {
	UIImageView *avatar = (UIImageView *)[tile viewWithTag:1];
	UILabel *label = (UILabel *)[tile viewWithTag:2];
	label.text = name;
	for (UIView *view in tile.subviews)
		if (view != avatar && view != label && view != picture)
			[view removeFromSuperview];
	if (picture && picture.superview != tile){
		picture.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		picture.frame = tile.bounds;
		[tile insertSubview:picture atIndex:0];
	}
	avatar.hidden = picture != nil;
	if (!picture && peer && !avatar.image){
		[[TGPeerStore shared] loadAvatarForPeer:peer side:TGMetricGroupCallAvatar completion:^(id image){
			if ([image isKindOfClass:UIImage.class])
				avatar.image = image;
		}];
	}
}

/// Official's grid: one tile across, two from the second, 4 pt apart, at
/// most 180 pt high. An opened tile takes the room of the list.
- (CGFloat)layoutTilesInWidth:(CGFloat)width maxHeight:(CGFloat)maxHeight {
	NSArray *keys = self.tileKeys;
	if (!keys.count)
		return 0;
	CGFloat gap = TGMetricPadSmall;
	if (self.expandedKey){
		for (NSString *key in keys){
			UIView *tile = self.tiles[key];
			tile.hidden = ![key isEqualToString:self.expandedKey];
			tile.frame = CGRectMake(0, 0, width, maxHeight);
			[self layoutTileContent:tile];
		}
		return maxHeight;
	}
	NSInteger perRow = keys.count == 1 ? 1 : 2;
	CGFloat itemW = floorf((width - gap * (perRow - 1)) / perRow);
	CGFloat itemH = MIN(TGMetricGroupCallVideo, itemW);
	NSInteger shownRows = (keys.count + perRow - 1) / perRow;
	for (NSUInteger i = 0; i < keys.count; i++){
		UIView *tile = self.tiles[keys[i]];
		NSInteger row = i / perRow, column = i % perRow;
		BOOL lastAlone = i == keys.count - 1 && column == 0 && perRow > 1;
		tile.hidden = row >= shownRows;
		tile.frame = CGRectMake(column * (itemW + gap), row * (itemH + gap), lastAlone ? width : itemW, itemH);
		[self layoutTileContent:tile];
	}
	return shownRows * itemH + (shownRows - 1) * gap;
}

- (void)layoutTileContent:(UIView *)tile {
	CGRect b = tile.bounds;
	// The picture went in while the tile was still 0 x 0; autoresizing
	// cannot grow it from there.
	UIView *picture = tile.subviews.firstObject;
	if (picture && picture.tag != 1 && picture.tag != 2)
		picture.frame = b;
	UIView *avatar = [tile viewWithTag:1];
	avatar.center = CGPointMake(CGRectGetMidX(b), CGRectGetMidY(b));
	avatar.layer.cornerRadius = TGCornerCapsule(TGMetricGroupCallAvatar);
	avatar.clipsToBounds = YES;
	[tile viewWithTag:2].frame = CGRectMake(TGMetricPad, b.size.height - TGMetricLineCaption - TGMetricPad,
			b.size.width - TGDoubled(TGMetricPad), TGMetricLineCaption);
}

- (void)tileTapped:(UITapGestureRecognizer *)tap {
	NSString *key = [self.tiles allKeysForObject:tap.view].firstObject;
	self.expandedKey = [self.expandedKey isEqualToString:key] ? nil : key;
	[self.view setNeedsLayout];
}

#pragma mark - camera preview

/// Official VoiceChatCameraPreviewController: the camera full screen before
/// anything is sent, Cancel at the top, front or back, and one white button.
/// The camera runs for the preview; the picture goes out only on Continue.
- (void)showPreview {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	[engine prepareVideoReceiver];
	if (![engine.videoEngine startCapture]){
		[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:TGLocalized(@"Video Preview") inView:self.view];
		return;
	}
	UIView *preview = [[UIView alloc] initWithFrame:self.view.bounds];
	preview.backgroundColor = TGColourVideoChat(TGVideoChatBackground);
	// The camera stays untagged: in a tile, tag 1 is the avatar, and a
	// tagged camera was hidden as one.
	UIView *camera = engine.videoEngine.localPreviewView;
	camera.tag = 0;
	[camera removeFromSuperview];
	[preview addSubview:camera];

	UILabel *title = [self labelWithFont:TGFontHeader() colour:TGColourVideoChat(TGVideoChatText)];
	title.text = TGLocalized(@"Video Preview");
	title.tag = 2;
	[preview addSubview:title];

	UIButton *cancel = [UIButton buttonWithType:UIButtonTypeCustom];
	[cancel setTitle:TGLocalized(@"Cancel") forState:UIControlStateNormal];
	cancel.titleLabel.font = TGFontInput();
	[cancel setTitleColor:TGColourVideoChat(TGVideoChatText) forState:UIControlStateNormal];
	[cancel addTarget:self action:@selector(hidePreview) forControlEvents:UIControlEventTouchUpInside];
	cancel.tag = 3;
	[preview addSubview:cancel];

	UISegmentedControl *side = [[UISegmentedControl alloc] initWithItems:@[TGLocalized(@"Front Camera"),
			TGLocalized(@"Back Camera")]];
	side.selectedSegmentIndex = engine.videoEngine.cameraPosition == AVCaptureDevicePositionBack ? 1 : 0;
	side.tintColor = TGColourVideoChat(TGVideoChatText);
	[side addTarget:self action:@selector(previewSideChanged:) forControlEvents:UIControlEventValueChanged];
	side.tag = 4;
	[preview addSubview:side];

	UIButton *share = [UIButton buttonWithType:UIButtonTypeCustom];
	share.backgroundColor = TGColourVideoChat(TGVideoChatText);
	[share setTitle:TGLocalized(@"Continue") forState:UIControlStateNormal];
	share.titleLabel.font = TGFontHeader();
	[share setTitleColor:TGColourVideoChat(TGVideoChatButtonText) forState:UIControlStateNormal];
	share.layer.cornerRadius = TGCornerCapsule(TGMetricButtonHeight);
	[share addTarget:self action:@selector(sharePreview) forControlEvents:UIControlEventTouchUpInside];
	share.tag = 5;
	[preview addSubview:share];

	self.previewView = preview;
	[self.view addSubview:preview];
	[self layoutPreview];
}

- (void)layoutPreview {
	UIView *preview = self.previewView;
	CGRect b = self.view.bounds;
	preview.frame = b;
	CGFloat pad = TGMetricPadLarge;
	((UIView *)preview.subviews.firstObject).frame = b;
	[preview viewWithTag:2].frame = CGRectMake(0, pad, b.size.width, TGMetricLineCaption + pad);
	UIView *cancel = [preview viewWithTag:3];
	[cancel sizeToFit];
	cancel.frame = CGRectMake(pad, pad, cancel.bounds.size.width, TGMetricLineCaption + pad);
	CGFloat buttonY = b.size.height - TGMetricButtonHeight - pad;
	[preview viewWithTag:5].frame = CGRectMake(pad, buttonY, b.size.width - TGDoubled(pad), TGMetricButtonHeight);
	UIView *side = [preview viewWithTag:4];
	side.frame = CGRectMake(pad, buttonY - pad - side.bounds.size.height,
			b.size.width - TGDoubled(pad), side.bounds.size.height);
}

- (void)previewSideChanged:(UISegmentedControl *)side {
	TGCallVideoEngine *video = [TGGroupCallEngine shared].videoEngine;
	BOOL back = side.selectedSegmentIndex == 1;
	if ((video.cameraPosition == AVCaptureDevicePositionBack) != back)
		[[TGGroupCallEngine shared] switchCamera];
}

/// Cancel stops the camera; a call that already sends video keeps it.
- (void)hidePreview {
	if (!self.previewView)
		return;
	[self.previewView removeFromSuperview];
	self.previewView = nil;
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	if (!engine.videoBroadcastActive)
		[engine.videoEngine stopCapture];
	[self reload];
}

- (void)sharePreview {
	[self.previewView removeFromSuperview];
	self.previewView = nil;
	[self setMyVideo:YES];
}

#pragma mark - participants

- (NSArray *)participantSections {
	NSMutableArray *rows = [NSMutableArray array];
	__weak typeof(self) weakSelf = self;
	for (NSDictionary *participant in self.participants){
		NSMutableDictionary *row = TGGroupCallParticipantRow(participant, nil, nil);
		if (!row)
			continue;
		UIColor *tint = TGGroupCallParticipantMicColour(participant);
		BOOL off = [participant[@"isMutedForAllUsers"] boolValue] || [participant[@"isMutedForCurrentUser"] boolValue];
		row[TGRowTrailingImage] = off ? [TGIcons microphoneOffOfSide:TGMetricLineCaption colour:tint]
				: [TGIcons microphoneOfSide:TGMetricLineCaption colour:tint];
		row[TGRowTitleColour] = TGColourVideoChat(TGVideoChatText);
		row[TGRowTap] = ^{ [weakSelf openMenuOfParticipant:participant]; };
		[rows addObject:row];
	}
	NSMutableArray *sections = [NSMutableArray array];
	// Official keeps the key above the people and opens its explanation on a tap
	// (VideoChatEncryptionKeyComponent).
	NSString *key = [[TGCallStore shared] encryptionEmojiOfCall:self.groupCallId];
	if (key){
		NSMutableDictionary *row = TGTapRow(TGLocalized(@"End-to-end encrypted"), key, ^{ [weakSelf explainKey]; });
		row[TGRowTitleColour] = TGColourVideoChat(TGVideoChatText);
		[sections addObject:TGSection(nil, nil, @[row])];
	}
	if (rows.count)
		[sections addObject:TGSection(nil, nil, rows)];
	return sections;
}

- (void)explainKey {
	[TGAlertSheet showMessage:TGLocalized(@"These four emojis represent the call's encryption key. They must match for all participants and change when someone joins or leaves.")
						title:[[TGCallStore shared] encryptionEmojiOfCall:self.groupCallId] inView:self.view];
}

/// Official's tap on a person: a context menu on the row (volume, mute,
/// message, remove), not a separate page.
- (void)openMenuOfParticipant:(NSDictionary *)participant {
	NSMutableArray *items = [NSMutableArray array];
	__weak typeof(self) weakSelf = self;
	for (NSDictionary *item in TGGroupCallParticipantMenu(participant,
			[self.call[@"canBeManaged"] boolValue], self.isChannel)){
		if (![item[@"action"] isEqualToString:@"volume"]){
			[items addObject:item];
			continue;
		}
		NSMutableDictionary *slider = [item mutableCopy];
		slider[@"onSlide"] = ^(CGFloat value){ [weakSelf setVolume:value ofParticipant:participant]; };
		[items addObject:slider];
	}
	if (!items.count)
		return;
	NSUInteger index = [self.participants indexOfObject:participant];
	UITableViewCell *cell = index == NSNotFound ? nil
			: [self.table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:(NSInteger)index inSection:0]];
	[TGPresent showMenu:items fromView:cell ?: self.table onController:self
			   onChoice:^(NSInteger choice, NSString *action){
		[weakSelf runParticipantAction:action participant:participant];
	}];
}

- (void)runParticipantAction:(NSString *)action participant:(NSDictionary *)participant {
	if ([action isEqualToString:@"hand"])
		[self toggleSelfHand];
	else if ([action isEqualToString:@"mute"] || [action isEqualToString:@"unmute"])
		[self setParticipant:participant muted:[action isEqualToString:@"mute"] forAll:YES];
	else if ([action isEqualToString:@"muteForMe"] || [action isEqualToString:@"unmuteForMe"])
		[self setParticipant:participant muted:[action isEqualToString:@"muteForMe"] forAll:NO];
	else if ([action isEqualToString:@"message"])
		[self openChatOfUser:[participant[@"userId"] longLongValue] name:participant[@"name"]];
	else if ([action isEqualToString:@"openChat"])
		[self pushChat:[participant[@"chatId"] longLongValue] title:participant[@"name"]];
	else if ([action isEqualToString:@"remove"])
		[self removeParticipant:participant];
}

/// Official's slider: 0-200%, sent when the finger lifts; zero mutes for you.
- (void)setVolume:(CGFloat)value ofParticipant:(NSDictionary *)participant {
	NSInteger level = (NSInteger)lroundf(value * 10000.0f);
	if (level <= 0){
		[self setParticipant:participant muted:YES forAll:NO];
		return;
	}
	int32_t src = [participant[@"audioSourceId"] intValue];
	if (src && [TGGroupCallEngine shared].groupCallId == self.groupCallId)
		[[TGGroupCallEngine shared] setVolumeLevel:level muted:NO forAudioSourceId:src];
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared] setGroupCallParticipant:participant[@"sender"] inCall:self.groupCallId
									  volumeLevel:level completion:^(BOOL ok, NSString *error){
		if (!ok)
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:weakSelf.view];
		[weakSelf reload];
	}];
}

- (void)setParticipant:(NSDictionary *)participant muted:(BOOL)muted forAll:(BOOL)forAll {
	int32_t src = [participant[@"audioSourceId"] intValue];
	if (!forAll && src && [TGGroupCallEngine shared].groupCallId == self.groupCallId){
		NSInteger volume = [participant[@"volumeLevel"] integerValue];
		[[TGGroupCallEngine shared] setVolumeLevel:(volume > 0 ? volume : 10000) muted:muted forAudioSourceId:src];
	}
	__weak typeof(self) weakSelf = self;
	NSString *name = participant[@"name"];
	[[TGCallStore shared] toggleGroupCallParticipant:participant[@"sender"] inCall:self.groupCallId
											 isMuted:muted completion:^(BOOL ok, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok)
			[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:me.view];
		else if (forAll && !muted && name.length)
			[TGAlertSheet showMessage:[TGLocalizedFormat(@"**%@** can now speak", name)
					stringByReplacingOccurrencesOfString:@"**" withString:@""] title:nil inView:me.view];
		[me reload];
	}];
}

- (void)removeParticipant:(NSDictionary *)participant {
	int64_t userId = [participant[@"userId"] longLongValue];
	NSString *name = participant[@"name"] ?: @"";
	NSString *question = TGLocalizedFormat(self.isChannel
			? @"Are you sure you want to remove %@ from the channel?"
			: @"Are you sure you want to remove %@ from the group chat?", name);
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:question title:nil action:TGLocalized(@"Remove") destructive:YES
					   inView:self.view onConfirm:^{
		TGGroupCallViewController *me = weakSelf;
		if (!me || !userId)
			return;
		[[TGGroupStore shared] banMember:userId inChat:me.chatId revokeMessages:NO completion:^(BOOL ok){
			if (!ok)
				[TGAlertSheet showMessage:TGLocalized(@"An error occurred.") title:nil inView:weakSelf.view];
			[weakSelf loadCall];
		}];
	}];
}

/// Send Message leaves the call running behind, as official minimises it.
- (void)openChatOfUser:(int64_t)userId name:(NSString *)name {
	if (!userId)
		return;
	__weak typeof(self) weakSelf = self;
	[[TGProfileStore shared] privateChatWithUser:userId completion:^(int64_t chatId){
		if (chatId)
			[weakSelf pushChat:chatId title:name];
	}];
}

- (void)pushChat:(int64_t)chatId title:(NSString *)title {
	if (!chatId)
		return;
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = chatId;
	chat.chatTitle = title ?: @"";
	chat.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:chat animated:YES];
}


#pragma mark - more

/// What official keeps behind the More button of the call: invites, the
/// call's messages and ending it for everyone.
- (void)moreTapped {
	NSMutableArray *items = [NSMutableArray array];
	[items addObject:@{@"title" : @"Invite Member", @"icon" : @"contacts"}];
	if ([self.call[@"inviteLink"] length])
		[items addObject:@{@"title" : @"Copy Invite Link", @"icon" : @"link"}];
	if ([self.call[@"isJoined"] boolValue])
		[items addObject:@{@"title" : @"Messages", @"icon" : @"chat"}];
#if TG_DEV
	[items addObject:@{@"title" : @"Manage", @"icon" : @"settings"}];
	[items addObject:@{@"title" : @"Data", @"icon" : @"info"}];
#endif
	if ([self.call[@"isActive"] boolValue] && [self.call[@"canBeManaged"] boolValue])
		[items addObject:@{@"title" : @"End Video Chat", @"icon" : @"close", @"destructive" : @YES}];
	__weak typeof(self) weakSelf = self;
	[TGPresent showMenu:items fromBarItem:self.moreItem side:TGBarSideRight onController:self
			   onChoice:^(NSInteger index, NSString *title){
		TGGroupCallViewController *me = weakSelf;
		if ([title isEqualToString:@"Invite Member"]) [me inviteMember];
		else if ([title isEqualToString:@"Copy Invite Link"]) [me copyInviteLink];
		else if ([title isEqualToString:@"Messages"]) [me openMessages];
		else if ([title isEqualToString:@"End Video Chat"]) [me endCall];
#if TG_DEV
		else if ([title isEqualToString:@"Manage"]) [me openSetup];
		else if ([title isEqualToString:@"Data"]) [me openStreams];
#endif
	}];
}

#pragma mark - call actions

- (void)joinCall {
	if (!self.groupCallId){
#if TG_DEV
		[self openSetup];
#endif
		return;
	}
	if (self.busy)
		return;
	self.busy = YES;
	self.triedJoin = YES;
	__weak typeof(self) weakSelf = self;
	int32_t audioSourceId = 0;
	NSString *localPayload = nil;
	NSString *prepError = nil;
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	// The video ssrcs go in the join payload whenever this phone can send
	// video, so the camera can come on later without joining again.
	if (![engine prepareJoinWithVideo:[TGCapabilities canEncodeVideoCall] audioSourceId:&audioSourceId
	                          payload:&localPayload error:&prepError]) {
		self.busy = NO;
		[TGAlertSheet showMessage:prepError ?: @"An error occurred."
							title:@"Join" inView:self.view];
		return;
	}
	[engine setMuted:YES];
	[self updateHeader];

	void (^done)(BOOL, NSString *) = ^(BOOL ok, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		me.busy = NO;
		if (!ok){
			[[TGGroupCallEngine shared] stop];
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Join" inView:me.view];
			return;
		}
		me.openedAt = [NSDate date];
		if (me.joinPayload.length) {
			NSString *startErr = nil;
			TGGroupCallEngine *eng = [TGGroupCallEngine shared];
			int32_t cid = me.groupCallId;
			int32_t src = audioSourceId;
			eng.onLocalSpeakingChanged = ^(BOOL speaking) {
				[[TGCallStore shared] setGroupCallParticipantSpeaking:src inCall:cid
				                                           isSpeaking:speaking completion:nil];
			};
			if (![eng startWithServerPayload:me.joinPayload groupCallId:cid error:&startErr] && startErr.length) {
				[TGAlertSheet showMessage:startErr title:@"Audio" inView:me.view];
			}
			// Without the receiver the engine drops every incoming video
			// packet; it is built after the payload so it takes the
			// server's codecs.
			[eng prepareVideoReceiver];
			eng.onRemoteVideoChanged = ^(BOOL active){ [weakSelf reload]; };
		}
		[me loadCall];
	};
	NSDictionary *parameters = TGGroupCallJoinParameters(audioSourceId, localPayload, YES, NO);
	if ([self.call[@"isVideoChat"] boolValue] || [self.call[@"isLiveStory"] boolValue]){
		[[TGCallStore shared]joinVideoChat:self.groupCallId participant:nil
							   parameters:parameters inviteHash:self.inviteHash ?: @""
							   completion:^(NSString *payload, NSString *error){
			if (payload)
				weakSelf.joinPayload = payload;
			done(error.length == 0, error);
		}];
	} else {
		[[TGCallStore shared]joinGroupCallWithInput:TGGroupCallInput(self.groupCallId, 0)
									   parameters:parameters
									   completion:^(NSDictionary *info, NSString *error){
			if (info[@"joinPayload"])
				weakSelf.joinPayload = info[@"joinPayload"];
			done(error.length == 0, error);
		}];
	}
}

/// Leave closes the screen at once, as official's does; the request runs on.
- (void)leaveCall {
	if ([TGGroupCallEngine shared].groupCallId == self.groupCallId)
		[[TGGroupCallEngine shared] stop];
	if ([self.call[@"isJoined"] boolValue])
		[[TGCallStore shared]leaveGroupCall:self.groupCallId completion:nil];
	[self closeScreen];
}

- (void)endCall {
	__weak typeof(self) weakSelf = self;
	// A broadcast channel is a live stream; a group's voice chat is not,
	// even when the call carries video.
	BOOL live = [self.call[@"isLiveStory"] boolValue];
	NSString *title = live ? @"End Live Stream" : @"End Video Chat";
	NSString *message = live
			? @"Are you sure you want to end this live stream?"
			: @"Are you sure you want to end this video chat?";
	[TGAlertSheet showConfirm:message
						title:title action:title destructive:YES
					   inView:self.view onConfirm:^{
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if ([TGGroupCallEngine shared].groupCallId == me.groupCallId)
			[[TGGroupCallEngine shared] stop];
		[[TGCallStore shared]endGroupCall:me.groupCallId completion:^(BOOL ok, NSString *error){
			if (!ok){
				[TGAlertSheet showMessage:error ?: @"An error occurred."
									title:title inView:me.view];
				[me loadCall];
				return;
			}
			[me closeScreen];
		}];
	}];
}

- (NSDictionary *)selfSender {
	NSDictionary *participant = [[TGCallStore shared]currentGroupCallParticipant:self.groupCallId];
	if (participant[@"sender"])
		return participant[@"sender"];
	int64_t meId = [[TGProfileStore shared].me[@"id"] longLongValue];
	return @{@"@type" : @"messageSenderUser", @"user_id" : @(meId)};
}

- (void)toggleSelfMuted {
	if (!self.busy){
		self.busy = YES;
		NSDictionary *participant = [[TGCallStore shared]currentGroupCallParticipant:self.groupCallId];
		BOOL muted = [participant[@"isMutedForAllUsers"] boolValue] ||
					 [participant[@"isMutedForCurrentUser"] boolValue];
		__weak typeof(self) weakSelf = self;
		BOOL nextMuted = !muted;
		if ([TGGroupCallEngine shared].groupCallId == self.groupCallId)
			[[TGGroupCallEngine shared] setMuted:nextMuted];
		[[TGCallStore shared]toggleGroupCallParticipant:[self selfSender]
											   inCall:self.groupCallId isMuted:nextMuted
											completion:^(BOOL ok, NSString *error){
			TGGroupCallViewController *me = weakSelf;
			if (!me)
				return;
			me.busy = NO;
			if (!ok){
				if ([TGGroupCallEngine shared].groupCallId == me.groupCallId)
					[[TGGroupCallEngine shared] setMuted:muted];
				[TGAlertSheet showMessage:error ?: @"An error occurred."
									title:@"Mute" inView:me.view];
			}
			[me loadCall];
		}];
	}
}

- (void)toggleSpeaker {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	[engine setSpeaker:!engine.speakerEnabled];
	[self reload];
}

- (void)toggleSelfHand {
	NSDictionary *participant = [[TGCallStore shared]currentGroupCallParticipant:self.groupCallId];
	BOOL raised = [participant[@"isHandRaised"] boolValue];
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]toggleGroupCallParticipant:[self selfSender]
										   inCall:self.groupCallId
									 isHandRaised:!raised
									   completion:^(BOOL ok, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok)
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:nil inView:me.view];
		[me loadCall];
	}];
}

- (void)toggleSelfSpeaking {
	NSDictionary *participant = [[TGCallStore shared]currentGroupCallParticipant:self.groupCallId];
	BOOL speaking = [participant[@"isSpeaking"] boolValue];
	int32_t source = [participant[@"audioSourceId"] intValue];
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]setGroupCallParticipantSpeaking:source inCall:self.groupCallId
											isSpeaking:!speaking
											completion:^(NSDictionary *sender, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (error.length)
			[TGAlertSheet showMessage:error title:@"Speaking" inView:me.view];
		[me loadCall];
	}];
}

/// Video on goes through the camera preview first, as official's does.
- (void)toggleMyVideo {
	if ([TGGroupCallEngine shared].videoBroadcastActive)
		[self setMyVideo:NO];
	else
		[self showPreview];
}

- (void)setMyVideo:(BOOL)on {
	TGGroupCallEngine *engine = [TGGroupCallEngine shared];
	// The flag on the server only tells others to expect a picture; the
	// camera itself is the engine's.
	if (!on)
		[engine stopVideoBroadcast];
	else if (![engine startVideoBroadcast]){
		[TGAlertSheet showMessage:@"An error occurred." title:@"Video" inView:self.view];
		return;
	}
	[self reload];
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]toggleGroupCallMyVideoEnabled:self.groupCallId enabled:on
										  completion:^(BOOL ok, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok)
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Video" inView:me.view];
		[me loadCall];
	}];
}

- (void)toggleMyVideoPaused {
	BOOL paused = [self.call[@"isMyVideoPaused"] boolValue];
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]toggleGroupCallMyVideoPaused:self.groupCallId paused:!paused
										 completion:^(BOOL ok, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok)
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Video" inView:me.view];
		[me loadCall];
	}];
}

- (void)startScheduled {
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]startScheduledVideoChat:self.groupCallId
									completion:^(BOOL ok, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		if (!ok)
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Scheduled Video Chat" inView:me.view];
		[me loadCall];
	}];
}

#pragma mark - invitation actions

- (void)inviteMember {
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:@"Invite" message:nil
				placeholder:@"123456789" text:nil action:@"Invite"
					 inView:self.view onSubmit:^(NSString *text){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		int64_t userId = text.longLongValue;
		if (userId <= 0)
			return;
		if ([me.call[@"isVideoChat"] boolValue]){
			[[TGCallStore shared]inviteVideoChatParticipants:@[@(userId)]
					toCall:me.groupCallId completion:^(BOOL ok, NSString *error){
				[me reportInvite:ok error:error];
			}];
		} else {
			[[TGCallStore shared]inviteGroupCallParticipant:userId toCall:me.groupCallId
					isVideo:NO completion:^(NSDictionary *answer, NSString *error){
				NSString *outcome = answer[@"outcome"];
				NSString *sentence = error;
				if (!sentence.length){
					sentence = [outcome isEqualToString:@"success"] ? @"Invited."
							: [outcome isEqualToString:@"privacy"] ? @"Their privacy settings refused it."
							: [outcome isEqualToString:@"already"] ? @"They are already in the call."
							: @"They were banned from this call.";
				}
				[TGAlertSheet showMessage:sentence title:@"Invite" inView:me.view];
				[me loadCall];
			}];
		}
	}];
}

- (void)reportInvite:(BOOL)ok error:(NSString *)error {
	if (!ok)
		[TGAlertSheet showMessage:error ?: @"An error occurred."
							title:@"Invite" inView:self.view];
	else
		[TGAlertSheet showMessage:@"Done" title:@"Invite" inView:self.view];
	[self loadCall];
}

- (void)copyInviteLink {
	NSString *link = self.call[@"inviteLink"];
	__weak typeof(self) weakSelf = self;
	[[TGCallStore shared]videoChatInviteLink:self.groupCallId canSelfUnmute:YES
								completion:^(NSString *url, NSString *error){
		TGGroupCallViewController *me = weakSelf;
		if (!me)
			return;
		NSString *copy = url.length ? url : link;
		if (!copy.length){
			[TGAlertSheet showMessage:error ?: @"An error occurred."
								title:@"Invite Link" inView:me.view];
			return;
		}
		[UIPasteboard generalPasteboard].string = copy;
		[TGAlertSheet showMessage:copy title:@"Link copied." inView:me.view];
	}];
}

#pragma mark - tools

- (void)openSetup {
	TGVideoChatSetupViewController *screen =
			[[TGVideoChatSetupViewController alloc] initWithChatId:self.chatId
													   groupCallId:self.groupCallId];
	screen.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:screen animated:YES];
}

- (void)openMessages {
	TGCallMessagesViewController *screen =
			[[TGCallMessagesViewController alloc] initWithChatId:self.chatId
													 groupCallId:self.groupCallId];
	screen.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:screen animated:YES];
}

- (void)openStreams {
	TGVideoChatStreamViewController *screen =
			[[TGVideoChatStreamViewController alloc] initWithChatId:self.chatId
														groupCallId:self.groupCallId];
	screen.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:screen animated:YES];
}

@end

// vim:ft=objc

//
// TGDevShowcase.m - Test harness providing placeholder fixtures for all TDLib message types.
//
#import "TGDevShowcase.h"
#import "TGDevStore.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGMessageStore.h"
#import "TGMessageFlatten.h"

@implementation TGDevShowcase

+ (BOOL)isDevChatId:(int64_t)chatId {
	return (chatId == kDevChatId || chatId == kDevDurovChatId || chatId == kDevBotChatId);
}

+ (NSDictionary *)devChatInfo {
	return @{
		@"id"          : @(kDevChatId),
		@"title"       : @"Dev Showcase",
		@"type"        : @"chatTypeBasicGroup",
		@"isGroup"     : @YES,
		@"text"        : @"All 30 TDLib message types running on iOS 7!",
		@"previewText" : @"All 30 TDLib message types running on iOS 7!",
		@"unread"      : @0,
		@"time"        : @"Now",
		@"date"        : @([[NSDate date] timeIntervalSince1970]),
		@"pinned"      : @YES,
	};
}

+ (NSArray *)allShowcaseChats {
	double now = [[NSDate date] timeIntervalSince1970];
	return @[
		[self devChatInfo],
		@{
			@"id"          : @(kDevDurovChatId),
			@"title"       : @"Du Rove's Channel",
			@"type"        : @"chatTypeSupergroup",
			@"isGroup"     : @YES,
			@"isChannel"   : @YES,
			@"isBroadcast" : @YES,
			@"memberCount" : @2500000,
			@"text"        : @"Telegram reached 950 million active users. On track to 1 billion! 🚀",
			@"previewText" : @"Telegram reached 950 million active users. On track to 1 billion! 🚀",
			@"unread"      : @1,
			@"time"        : @"19:16",
			@"date"        : @(now - 120),
			@"pinned"      : @NO,
		},
		@{
			@"id"          : @(kDevBotChatId),
			@"title"       : @"Dev Bot",
			@"type"        : @"chatTypePrivate",
			@"isGroup"     : @NO,
			@"text"        : @"/showcase - Open full media harness",
			@"previewText" : @"/showcase - Open full media harness",
			@"unread"      : @0,
			@"time"        : @"19:34",
			@"date"        : @(now - 300),
			@"pinned"      : @NO,
		},
	];
}

+ (NSArray *)allShowcaseContacts {
	return @[
		@{
			@"id" : @(20002),
			@"first_name" : @"Pavel",
			@"last_name" : @"Durov",
			@"phone_number" : @"+971 50 123 4567",
			@"status" : @{@"@type" : @"userStatusOnline"},
		},
		@{
			@"id" : @(10001),
			@"first_name" : @"Dev Bot",
			@"last_name" : @"(BotFather)",
			@"phone_number" : @"+42 777",
			@"type" : @{@"@type" : @"userTypeBot"},
			@"status" : @{@"@type" : @"userStatusEmpty"},
		},
	];
}

+ (NSArray *)messagesForChatId:(int64_t)chatId {
	if (chatId == kDevDurovChatId) {
		return [self pavelDurovMessages];
	} else if (chatId == kDevBotChatId) {
		return [self devBotMessages];
	}
	return [self allShowcaseMessages];
}

+ (NSArray *)pavelDurovMessages {
	double now = [[NSDate date] timeIntervalSince1970];
	double baseTime = now - 600.0;
	int64_t senderPeer = 20002;

	[[TGDevStore shared] setDisplayName:@"Du Rove's Channel" forUserId:senderPeer];

	NSMutableArray *list = [NSMutableArray array];
	// Real post #551 from https://t.me/durov
	[list addObject:@{
		@"id"          : @551,
		@"chatId"      : @(kDevDurovChatId),
		@"senderId"    : @(senderPeer),
		@"author"      : @"Du Rove's Channel",
		@"outgoing"    : @NO,
		@"date"        : @(baseTime),
		@"text"        : @"💸 If your wallet doesn’t look like this, don’t even bother sending me money for my birthday! 🎂",
		@"kind"        : @"messageText",
		@"channelPost" : @YES,
		@"views"       : @3440000,
		@"replyCount"  : @980,
		@"canComment"  : @YES,
	}];

	// Real post #552 from https://t.me/durov with real blockquote
	[list addObject:@{
		@"id"          : @552,
		@"chatId"      : @(kDevDurovChatId),
		@"senderId"    : @(senderPeer),
		@"author"      : @"Du Rove's Channel",
		@"outgoing"    : @NO,
		@"date"        : @(baseTime + 180),
		@"replyId"     : @551,
		@"replyAuthor" : @"Pavel Durov",
		@"replyText"   : @"💸 If your wallet doesn’t look like this...",
		@"text"        : @"✨ Designers × AI\n\n🆕 The mockup era is over. Today’s AI tools give every designer a superpower: you can now craft your ideas, not just draw them.\n\n“The gap between ‘what if…?’ and ‘look, it works!’ has never been smaller, and that changed how we build features in Telegram.”\n\nMessage @designers to submit your concepts.",
		@"quoteText"   : @"The gap between “what if…?” and “look, it works!” has never been smaller, and that changed how we build features in Telegram.",
		@"kind"        : @"messageText",
		@"channelPost" : @YES,
		@"views"       : @3120000,
		@"replyCount"  : @1420,
		@"canComment"  : @YES,
	}];

	// Real post #553 from https://t.me/durov
	[list addObject:@{
		@"id"          : @553,
		@"chatId"      : @(kDevDurovChatId),
		@"senderId"    : @(senderPeer),
		@"author"      : @"Du Rove's Channel",
		@"outgoing"    : @NO,
		@"date"        : @(baseTime + 360),
		@"replyId"     : @552,
		@"replyAuthor" : @"Du Rove's Channel",
		@"replyText"   : @"✨ Designers × AI: The mockup era is over...",
		@"text"        : @"700K+ self-custodial wallets created on Telegram in the last 48 hours alone.\n\n🦠 Adoption spreads virally. A wallet activates the moment someone receives Grams.\n\n💪 The crypto revolution is going strong.",
		@"kind"        : @"messageText",
		@"channelPost" : @YES,
		@"views"       : @2070000,
		@"replyCount"  : @2150,
		@"canComment"  : @YES,
	}];

	return list;
}

+ (NSArray *)devBotMessages {
	double now = [[NSDate date] timeIntervalSince1970];
	double baseTime = now - 600.0;
	int64_t senderBot = 10001;

	[[TGDevStore shared] setDisplayName:@"Dev Bot" forUserId:senderBot];

	NSMutableArray *list = [NSMutableArray array];
	[list addObject:@{
		@"id"       : @1,
		@"chatId"   : @(kDevBotChatId),
		@"senderId" : @(senderBot),
		@"outgoing" : @NO,
		@"date"     : @(baseTime),
		@"text"     : @"Welcome to LegacyTG Dev Bot! 🤖\n\nCommands:\n/showcase - Open full media harness\n/ping - Measure network latency\n/theme - Switch iOS 6 themes\n/poll - Test interactive poll",
		@"kind"     : @"messageText",
	}];

	[list addObject:@{
		@"id"       : @2,
		@"chatId"   : @(kDevBotChatId),
		@"senderId" : @(senderBot),
		@"outgoing" : @YES,
		@"date"     : @(baseTime + 60),
		@"text"     : @"/showcase",
		@"kind"     : @"messageText",
	}];

	[list addObject:@{
		@"id"       : @3,
		@"chatId"   : @(kDevBotChatId),
		@"senderId" : @(senderBot),
		@"outgoing" : @NO,
		@"date"     : @(baseTime + 120),
		@"text"     : @"All 30 TDLib message types verified and running on iOS 7! 🚀",
		@"kind"     : @"messageText",
		@"reaction" : @"🔥",
	}];

	// Buttons under a bot's question, one of each kind the chat draws.
	[list addObject:@{
		@"id"       : @4,
		@"chatId"   : @(kDevBotChatId),
		@"senderId" : @(senderBot),
		@"outgoing" : @NO,
		@"date"     : @(baseTime + 180),
		@"text"     : @"Which theme should the bench use?",
		@"kind"     : @"messageText",
		@"inlineRows" : @[
			@[@{@"text" : @"Classic", @"kind" : @"callback", @"data" : @"Y2xhc3NpYw=="},
			  @{@"text" : @"Night", @"kind" : @"callback", @"data" : @"bmlnaHQ="}],
			@[@{@"text" : @"Open telegram.org", @"kind" : @"url", @"url" : @"https://telegram.org"}],
			@[@{@"text" : @"Copy code", @"kind" : @"copy", @"copy" : @"LEGACY-6"},
			  @{@"text" : @"Web app", @"kind" : @"unsupported"}],
		],
	}];

	return list;
}

/// The keyboard Dev Bot leaves on its chat, so the composer's key has
/// something to open without a real bot.
+ (NSDictionary *)replyKeyboardForChatId:(int64_t)chatId {
	if (chatId != kDevBotChatId)
		return nil;
	// Not resize_keyboard: three rows fill the system keyboard's height.
	return @{@"rows" : @[@[@"/showcase", @"/ping"], @[@"/theme", @"/poll"], @[@"Help"]],
			 @"oneTime" : @NO, @"resize" : @NO, @"persistent" : @NO,
			 @"placeholder" : @"Ask Dev Bot"};
}

+ (NSArray *)botCommandsForChatId:(int64_t)chatId {
	if (chatId != kDevChatId)
		return nil;
	return TGBotCommandRows(@[@{@"bot_user_id" : @10001, @"commands" : @[
		@{@"command" : @"start", @"description" : @"Open the showcase"},
		@{@"command" : @"ping", @"description" : @"Measure network latency"},
		@{@"command" : @"theme", @"description" : @"Switch iOS 6 themes"}]}]);
}

+ (NSArray *)statisticsRows {
	NSMutableString *x = [NSMutableString stringWithString:@"[\"x\""];
	NSMutableString *joined = [NSMutableString stringWithString:@"[\"y0\""];
	NSMutableString *left = [NSMutableString stringWithString:@"[\"y1\""];
	double day = 1760000000000.0;
	for (int i = 0; i < 30; i++){
		[x appendFormat:@",%.0f", day + i * 86400000.0];
		[joined appendFormat:@",%d", 40 + (i * 37) % 23 + i];
		[left appendFormat:@",%d", 10 + (i * 13) % 11];
	}
	NSString *json = [NSString stringWithFormat:@"{\"columns\":[%@],%@],%@]],"
			"\"types\":{\"x\":\"x\",\"y0\":\"line\",\"y1\":\"line\"},"
			"\"names\":{\"y0\":\"Joined\",\"y1\":\"Left\"},"
			"\"colors\":{\"y0\":\"#4BA0E9\",\"y1\":\"#E05356\"}}", x, joined, left];
	return @[@{@"title" : @"Members", @"detail" : @"1,204"},
			 @{@"title" : @"Messages", @"detail" : @"8,310"},
			 @{@"title" : @"GROWTH", @"graph" : @{@"@type" : @"statisticalGraphData", @"json_data" : json}},
			 @{@"title" : @"GROUP MEMBERS", @"graph" : @{@"@type" : @"statisticalGraphData", @"json_data" : json}},
			 @{@"title" : @"TOP HOURS", @"graph" : @{@"@type" : @"statisticalGraphError",
				@"error_message" : @"Not enough data to display"}}];
}

+ (NSString *)devStickerPath {
	NSString *path = [[NSBundle mainBundle] pathForResource:@"dev_sticker" ofType:@"tgs"];
	if (!path) path = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"dev_sticker.tgs"];
	return path;
}

+ (NSString *)devWebMPath {
	NSString *path = [[NSBundle mainBundle] pathForResource:@"dev_video_sticker" ofType:@"webm"];
	if (!path) path = [[NSBundle mainBundle].bundlePath stringByAppendingPathComponent:@"dev_video_sticker.webm"];
	return path;
}

/// A plausible voice note: five-bit samples swelling and falling the way
/// speech does, so the showcase draws real bars.
static NSData *TGShowcaseWaveform(void) {
	uint8_t samples[64];
	for (NSUInteger i = 0; i < sizeof(samples); i++) {
		double t = (double)i / sizeof(samples);
		double envelope = sin(t * M_PI);
		double detail = 0.55 + 0.45 * sin(t * 37.0);
		samples[i] = (uint8_t)(31.0 * envelope * detail) & 0x1F;
	}

	// Pack them five bits at a time, least significant bit first.
	NSMutableData *packed = [NSMutableData dataWithLength:(sizeof(samples) * 5 + 7) / 8];
	uint8_t *out = (uint8_t *)packed.mutableBytes;
	for (NSUInteger i = 0; i < sizeof(samples); i++) {
		NSUInteger bit = i * 5;
		out[bit / 8] |= (uint8_t)(samples[i] << (bit % 8));
		if ((bit % 8) > 3)
			out[bit / 8 + 1] |= (uint8_t)(samples[i] >> (8 - (bit % 8)));
	}
	return packed;
}

/// An entity over the first `part` of `text`, so a fixture's offsets follow
/// its wording.
static NSDictionary *TGShowcaseEntity(NSString *text, NSString *part, NSDictionary *type) {
	NSRange r = [text rangeOfString:part];
	return @{@"offset" : @(r.location), @"length" : @(r.length), @"type" : type};
}

+ (NSArray *)allShowcaseMessages {
	double now = [[NSDate date] timeIntervalSince1970];
	double baseTime = now - 3600.0;
	int64_t senderBot = 10001;
	int64_t senderPeer = 20002;

	// Register peer names so headers and service messages render properly
	[[TGDevStore shared] setDisplayName:@"Dev Bot" forUserId:senderBot];
	[[TGDevStore shared] setDisplayName:@"Pavel Durov" forUserId:senderPeer];

	NSMutableArray *list = [NSMutableArray array];

	// 1. Service: Group created
	[list addObject:@{
		@"id"         : @1,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 10),
		@"text"       : @"Group \"Dev Showcase\" created",
		@"kind"       : @"messageBasicGroupChatCreate",
		@"service"    : @YES,
	}];

	// 2. Plain Text
	[list addObject:@{
		@"id"         : @2,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 20),
		@"text"       : @"Hello! This is a standard plain text message from peer.",
		@"kind"       : @"messageText",
	}];

	// 3. Formatted Rich Text (Bold, Italic, Code, Link)
	[list addObject:@{
		@"id"         : @3,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 30),
		@"text"       : @"Formatted text with Bold, Italic, inline code, and https://telegram.org link.",
		@"kind"       : @"messageText",
		@"entities"   : @[
			@{@"type" : @"bold",   @"offset" : @20, @"length" : @4},
			@{@"type" : @"italic", @"offset" : @26, @"length" : @6},
			@{@"type" : @"code",   @"offset" : @41, @"length" : @4},
			@{@"type" : @"url",    @"offset" : @51, @"length" : @20},
		],
	}];

	// 4. Quote / Reply
	[list addObject:@{
		@"id"         : @4,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 40),
		@"text"       : @"This message quotes and replies to the previous formatted text.",
		@"kind"       : @"messageText",
		@"replyId"    : @3,
		@"replyText"  : @"Formatted text with Bold, Italic...",
		@"replyAuthor": @"Antigravity Dev",
	}];

	// 5. Forwarded message
	[list addObject:@{
		@"id"         : @5,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 50),
		@"text"       : @"Major update: full support for legacy iOS vector and video stickers has landed!",
		@"kind"       : @"messageText",
		@"forward"    : @"Pavel Durov",
		@"forwardPsa" : @"default",
		// Drawn as a channel post with comments, so the bar has a place here.
		@"canComment" : @YES,
		@"replyCount" : @12,
		@"recentRepliers" : @[@20002, @10001, @30003],
	}];

	// 6. Sticker: Static WebP
	[list addObject:@{
		@"id"         : @6,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 60),
		@"kind"       : @"messageSticker",
		@"extra"      : @"👍",
		@"photoId"    : @(-201),
	}];

	// 7. Sticker: Lottie Vector Animation (.tgs)
	[list addObject:@{
		@"id"         : @7,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 70),
		@"kind"       : @"messageSticker",
		@"extra"      : @"⭐",
		@"photoId"    : @(-101),
		@"docId"      : @(-101),
		@"docName"    : @"tgs",
		@"isAnimated" : @YES,
	}];

	// 8. Sticker: WebM VP9 Video Sticker (.webm)
	[list addObject:@{
		@"id"         : @8,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 80),
		@"kind"       : @"messageSticker",
		@"extra"      : @"🎥",
		@"photoId"    : @(-102),
		@"docId"      : @(-102),
		@"docName"    : @"webm",
		@"isAnimated" : @YES,
	}];

	// 9. Animated Emoji / Dice
	[list addObject:@{
		@"id"         : @9,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 90),
		@"kind"       : @"messageDice",
		@"extra"      : @"🎲",
		@"text"       : @"🎲 Rolled a 6",
	}];

	// 10. Single Photo with Caption, sent through an inline bot
	[list addObject:@{
		@"id"         : @10,
		@"viaBot"     : @"pic",
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 100),
		@"kind"       : @"messagePhoto",
		@"photoId"    : @(-301),
		@"text"       : @"A scenic view captured in high definition.",
		@"width"      : @400,
		@"height"     : @300,
	}];

	// 10b. Photo under its caption, with views: a channel post with "show
	// caption above media". The stamp went onto the photo as a text line.
	[list addObject:@{
		@"id"           : @1010,
		@"chatId"       : @(kDevChatId),
		@"senderId"     : @(senderPeer),
		@"outgoing"     : @NO,
		@"date"         : @(baseTime + 101),
		@"kind"         : @"messagePhoto",
		@"photoId"      : @(-301),
		@"text"         : @"Caption above the photo, as channels post it.",
		@"captionAbove" : @YES,
		@"viewCount"    : @12400,
		@"width"        : @400,
		@"height"       : @300,
	}];

	// 11. Dual Photo Album (2 photos)
	[list addObject:@{
		@"id"         : @11,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 110),
		@"kind"       : @"messagePhoto",
		@"isAlbum"    : @YES,
		@"albumMessages" : @[
			@{@"id":@111, @"kind":@"messagePhoto", @"photoId":@(-301), @"date":@(baseTime + 110)},
			@{@"id":@112, @"kind":@"messagePhoto", @"photoId":@(-302), @"date":@(baseTime + 110)},
		],
	}];

	// 12. Quad Photo Album (4 photos)
	[list addObject:@{
		@"id"         : @12,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 120),
		@"kind"       : @"messagePhoto",
		@"isAlbum"    : @YES,
		@"albumMessages" : @[
			@{@"id":@121, @"kind":@"messagePhoto", @"photoId":@(-301), @"date":@(baseTime + 120)},
			@{@"id":@122, @"kind":@"messagePhoto", @"photoId":@(-302), @"date":@(baseTime + 120)},
			@{@"id":@123, @"kind":@"messagePhoto", @"photoId":@(-303), @"date":@(baseTime + 120)},
			@{@"id":@124, @"kind":@"messagePhoto", @"photoId":@(-304), @"date":@(baseTime + 120)},
		],
	}];

	// 13. Video Message
	[list addObject:@{
		@"id"         : @13,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 130),
		@"kind"       : @"messageVideo",
		@"duration"   : @142,
		@"text"       : @"Video clip with duration stamp and play overlay",
		@"photoId"    : @(-301),
	}];

	// 14. Video Note (Round Telegram circle video)
	[list addObject:@{
		@"id"         : @14,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 140),
		@"kind"       : @"messageVideoNote",
		@"duration"   : @45,
		@"unplayed"   : @YES,
		@"photoId"    : @(-302),
	}];

	// 15. Voice Note
	[list addObject:@{
		@"id"         : @15,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 150),
		@"kind"       : @"messageVoiceNote",
		@"duration"   : @28,
		// Five bits a sample, the way Telegram sends it, so the harness
		// shows the bars and not just the fallback for a missing waveform.
		@"waveform"   : TGShowcaseWaveform(),
	}];

	// 16. Audio Track (Music)
	[list addObject:@{
		@"id"         : @16,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 160),
		@"kind"       : @"messageAudio",
		@"audioTitle" : @"Midnight City",
		@"audioPerformer" : @"M83",
		@"duration"   : @243,
		@"albumCoverId": @(-401),
		@"text"       : @"Midnight City",
	}];

	// 17. Document / File
	[list addObject:@{
		@"id"         : @17,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 170),
		@"kind"       : @"messageDocument",
		@"docName"    : @"Telegram_Engineering_Doc.pdf",
		@"docSize"    : @(12582912),
		@"text"       : @"Telegram_Engineering_Doc.pdf",
	}];

	// 18. Contact Card
	[list addObject:@{
		@"id"         : @18,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 180),
		@"kind"       : @"messageContact",
		@"text"       : @"Pavel Durov\n+1 234 567 8900",
		@"extra"      : @"Pavel Durov",
	}];

	// 19. Location & Venue
	[list addObject:@{
		@"id"         : @19,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 190),
		@"kind"       : @"messageLocation",
		@"lat"        : @(48.8584),
		@"lon"        : @(2.2945),
		@"text"       : @"Eiffel Tower, Paris",
	}];

	// 20. Open Regular Poll
	[list addObject:@{
		@"id"         : @20,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 200),
		@"kind"       : @"messagePoll",
		@"pollQuestion" : @"Which sticker format is faster on iOS 7?",
		@"pollOptions"  : @[
			@{@"text" : @"Optimized Vector Lottie (.tgs)", @"voter_count" : @45},
			@{@"text" : @"Hardware VP9 Video (.webm)",    @"voter_count" : @65},
		],
		@"pollClosed"   : @NO,
		@"pollQuiz"     : @NO,
		@"poll" : @{@"question" : @"Which sticker format is faster on iOS 7?",
			@"description" : @"Pick every one you have tried.",
			@"options" : @[
				@{@"text" : @"Optimized Vector Lottie (.tgs)", @"voterCount" : @45, @"percent" : @41, @"isChosen" : @NO},
				@{@"text" : @"Hardware VP9 Video (.webm)", @"voterCount" : @65, @"percent" : @59, @"isChosen" : @NO}],
			@"totalVoterCount" : @110, @"isAnonymous" : @YES, @"isClosed" : @NO, @"isQuiz" : @NO,
			@"allowsMultiple" : @YES, @"allowsRevoting" : @YES, @"correctOption" : @(-1),
			@"explanation" : @"", @"closeDate" : @0, @"openPeriod" : @0},
	}];

	// 21. Closed Quiz Poll
	[list addObject:@{
		@"id"         : @21,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 210),
		@"kind"       : @"messagePoll",
		@"pollQuestion" : @"What processor powers the iPhone 4S?",
		@"pollOptions"  : @[
			@{@"text" : @"Apple A4", @"voter_count" : @5},
			@{@"text" : @"Apple A5 (Dual Core)", @"voter_count" : @92},
			@{@"text" : @"Apple A6", @"voter_count" : @3},
		],
		@"pollClosed"   : @YES,
		@"pollQuiz"     : @YES,
		@"poll" : @{@"question" : @"What processor powers the iPhone 4S?", @"description" : @"",
			@"options" : @[
				@{@"text" : @"Apple A4", @"voterCount" : @5, @"percent" : @5, @"isChosen" : @YES},
				@{@"text" : @"Apple A5 (Dual Core)", @"voterCount" : @92, @"percent" : @92, @"isChosen" : @NO,
				  @"recentVoterIds" : @[@(senderPeer), @(senderBot)]},
				@{@"text" : @"Apple A6", @"voterCount" : @3, @"percent" : @3, @"isChosen" : @NO,
				  @"recentVoterIds" : @[@(senderBot)]}],
			@"recentVoterIds" : @[@(senderPeer), @(senderBot)],
			@"totalVoterCount" : @100, @"isAnonymous" : @NO, @"isClosed" : @YES, @"isQuiz" : @YES,
			@"allowsMultiple" : @NO, @"allowsRevoting" : @NO, @"correctOption" : @1,
			@"explanation" : @"The 4S runs a dual-core A5.", @"closeDate" : @0, @"openPeriod" : @0},
	}];

	// 22. Voice Call (Answered)
	[list addObject:@{
		@"id"         : @22,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 220),
		@"kind"       : @"messageCall",
		@"callState"  : @"answered",
		@"duration"   : @312,
		@"text"       : @"Outgoing Call (5:12)",
	}];

	// 23. Missed Call
	[list addObject:@{
		@"id"         : @23,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 230),
		@"kind"       : @"messageCall",
		@"callState"  : @"missed",
		@"text"       : @"Missed Call",
	}];

	// 27. Unread Separator
	[list addObject:@{
		@"id"         : @27,
		@"chatId"     : @(kDevChatId),
		@"date"       : @(baseTime + 270),
		@"kind"       : @"messageService",
		@"service"    : @YES,
		@"separator"  : @"unread",
		@"text"       : @"Unread messages",
	}];

	// 28. Pinned Message Service
	[list addObject:@{
		@"id"         : @28,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 280),
		@"kind"       : @"messagePinMessage",
		@"service"    : @YES,
		@"text"       : @"pinned a message",
	}];

	// 29. Screenshot Service
	[list addObject:@{
		@"id"         : @29,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderPeer),
		@"outgoing"   : @NO,
		@"date"       : @(baseTime + 290),
		@"kind"       : @"messageScreenshotTaken",
		@"service"    : @YES,
		@"text"       : @"took a screenshot",
	}];

	// 31-34. Cards that only the structured keys draw
	[list addObject:@{@"id" : @31, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 291), @"kind" : @"messageGift", @"text" : @"Gift",
		@"gift" : @{@"giftId" : @7, @"stickerFileId" : @0, @"stickerThumbFileId" : @0, @"starCount" : @50,
			@"text" : @"Happy birthday!", @"senderUserId" : @(senderPeer), @"isSaved" : @YES,
			@"wasConverted" : @NO, @"wasUpgraded" : @NO, @"sellStarCount" : @0}}];
	[list addObject:@{@"id" : @32, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 292), @"kind" : @"messageGiveaway", @"text" : @"Giveaway",
		@"giveaway" : @{@"winnerCount" : @3, @"premiumMonths" : @3, @"starCount" : @0,
			@"winnersSelectionDate" : @(baseTime + 86400), @"onlyNewMembers" : @YES,
			@"boostedChatId" : @(kDevChatId), @"additionalChatIds" : @[@777000, @(senderBot)],
			@"countryCodes" : @[@"DE", @"FR"], @"prizeDescription" : @"", @"stickerFileId" : @0}}];
	[list addObject:@{@"id" : @33, @"chatId" : @(kDevChatId), @"senderId" : @(senderBot),
		@"outgoing" : @YES, @"date" : @(baseTime + 293), @"kind" : @"messageUsersShared", @"text" : @"Shared contact",
		@"sharedUsers" : @[@{@"userId" : @(senderPeer), @"firstName" : @"Pavel", @"lastName" : @"",
			@"username" : @"durov", @"photoFileId" : @0}]}];
	[list addObject:@{@"id" : @34, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 294), @"kind" : @"messagePhoto",
		@"text" : @"", @"viewOnce" : @YES, @"mediaWidth" : @800, @"mediaHeight" : @600}];
	[list addObject:@{@"id" : @35, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 295), @"kind" : @"messageChecklist",
		@"text" : @"Groceries",
		@"checklist" : @{@"title" : @"Groceries",
			@"tasks" : @[
				@{@"taskId" : @1, @"text" : @"Milk",
				  @"completedByUserId" : @(senderPeer), @"completionDate" : @(baseTime + 296)},
				@{@"taskId" : @2, @"text" : @"Bread",
				  @"completedByUserId" : @0, @"completionDate" : @0},
				@{@"taskId" : @3, @"text" : @"Eggs",
				  @"completedByUserId" : @0, @"completionDate" : @0}],
			@"othersCanAddTasks" : @YES, @"othersCanMarkTasksAsDone" : @YES,
			@"canAddTasks" : @YES, @"canMarkTasksAsDone" : @YES,
			@"doneCount" : @1, @"totalCount" : @3}}];

	// 36. Live location, still moving
	[list addObject:@{@"id" : @36, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(now - 300), @"kind" : @"messageLiveLocation",
		@"lat" : @(52.52), @"lon" : @(13.405), @"text" : @"Live Location",
		@"live" : @{@"livePeriod" : @3600, @"heading" : @45, @"proximityRadius" : @500,
			@"expiresIn" : @3300, @"isForever" : @NO},
		@"editDate" : @(now - 120)}];

	// 37-43. What batch 3 of the unread TDLib fields draws: a booster's
	// badge, date and media timestamp entities, an imported date, link
	// preview pictures in their three places, a send that has to be paid.
	NSString *dated = @"Booster here. Call moved to Tomorrow 18:00, posted a while ago; the demo starts at 0:42.";
	[list addObject:@{@"id" : @37, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 296), @"kind" : @"messageText",
		@"text" : dated, @"boostCount" : @3,
		@"entities" : @[
			TGShowcaseEntity(dated, @"Tomorrow 18:00", @{@"@type" : @"textEntityTypeDateTime",
				@"unix_time" : @(now + 86400),
				@"formatting_type" : @{@"@type" : @"dateTimeFormattingTypeAbsolute",
					@"time_precision" : @{@"@type" : @"dateTimePartPrecisionShort"},
					@"date_precision" : @{@"@type" : @"dateTimePartPrecisionLong"},
					@"show_day_of_week" : @YES}}),
			TGShowcaseEntity(dated, @"a while ago", @{@"@type" : @"textEntityTypeDateTime",
				@"unix_time" : @(now - 7200),
				@"formatting_type" : @{@"@type" : @"dateTimeFormattingTypeRelative"}}),
			TGShowcaseEntity(dated, @"0:42", @{@"@type" : @"textEntityTypeMediaTimestamp",
				@"media_timestamp" : @42}),
		]}];
	[list addObject:@{@"id" : @38, @"chatId" : @(kDevChatId), @"senderId" : @(senderBot),
		@"outgoing" : @NO, @"date" : @(baseTime + 297), @"kind" : @"messageText",
		@"text" : @"Imported from another app.", @"importDate" : @(now - 400 * 86400), @"boostCount" : @1}];
	NSString *link = @"https://telegram.org/blog";
	NSDictionary *preview = @{@"linkPreviewSite" : @"Telegram", @"linkPreviewTitle" : @"Telegram Blog",
		@"linkPreviewDesc" : @"News and updates from the Telegram team.", @"linkPreviewUrl" : link,
		@"linkPreviewPhotoW" : @800, @"linkPreviewPhotoH" : @450};
	NSArray *places = @[@[@(-303), @YES, @NO], @[@(-302), @NO, @NO], @[@(-301), @YES, @YES]];
	for (NSUInteger i = 0; i < places.count; i++){
		NSMutableDictionary *row = [preview mutableCopy];
		[row addEntriesFromDictionary:@{@"id" : @(39 + i), @"chatId" : @(kDevChatId),
			@"senderId" : @(senderPeer), @"outgoing" : @NO, @"date" : @(baseTime + 298),
			@"kind" : @"messageText", @"text" : link,
			@"linkPreviewPhotoId" : places[i][0], @"linkPreviewLarge" : places[i][1],
			@"linkPreviewAbove" : places[i][2]}];
		[list addObject:row];
	}
	[list addObject:@{@"id" : @42, @"chatId" : @(kDevChatId), @"senderId" : @(senderBot),
		@"outgoing" : @YES, @"date" : @(baseTime + 299), @"kind" : @"messageText",
		@"text" : @"This chat now charges Stars.", @"failed" : @YES, @"failBlocker" : @"stars",
		@"failStars" : @10, @"errorMessage" : @"PAYMENT_REQUIRED"}];

	// A card number and a TON address, each tappable to copy.
	NSString *copied = @"Card 4111 1111 1111 1111, wallet UQAbcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJ.";
	[list addObject:@{@"id" : @96, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 299), @"kind" : @"messageText", @"text" : copied,
		@"entities" : @[
			TGShowcaseEntity(copied, @"4111 1111 1111 1111", @{@"@type" : @"textEntityTypeBankCardNumber"}),
			TGShowcaseEntity(copied, @"UQAbcdefghijklmnopqrstuvwxyz0123456789ABCDEFGHIJ", @{@"@type" : @"textEntityTypeTonAddress"}),
		]}];

	// Links into Settings, one to a line.
	NSArray *pages = @[@"tg://settings/stars", @"tg://settings/business", @"tg://settings/qr-code",
			@"tg://settings/chat/browser", @"tg://settings/faq"];
	NSString *pagesText = [pages componentsJoinedByString:@"\n"];
	NSMutableArray *pageLinks = [NSMutableArray array];
	for (NSString *page in pages)
		[pageLinks addObject:TGShowcaseEntity(pagesText, page, @{@"@type" : @"textEntityTypeUrl"})];
	[list addObject:@{@"id" : @97, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 299), @"kind" : @"messageText",
		@"text" : pagesText, @"entities" : pageLinks}];

	// 43-44. Batch 4: a message on an auto-delete timer (its Delete row says
	// when) and a reply whose quote the sender picked by hand.
	[list addObject:@{@"id" : @43, @"chatId" : @(kDevChatId), @"senderId" : @(senderBot),
		@"outgoing" : @YES, @"date" : @(baseTime + 299), @"kind" : @"messageText",
		@"text" : @"This one deletes itself.", @"deleteAt" : @(now + 42)}];
	[list addObject:@{@"id" : @44, @"chatId" : @(kDevChatId), @"senderId" : @(senderPeer),
		@"outgoing" : @NO, @"date" : @(baseTime + 299), @"kind" : @"messageText",
		@"text" : @"Exactly that part.", @"replyId" : @2,
		@"replyText" : @"standard plain text message", @"replyQuoteManual" : @YES}];

	// 45-49. Raw TDLib messages through the real flatten: a rich message,
	// a widget, a poll with option media, a stake dice, a suggested photo.
	NSDictionary *(^raw)(NSInteger, NSDictionary *) = ^NSDictionary *(NSInteger mid, NSDictionary *content){
		NSMutableDictionary *row = [TGFlattenMessage(@{@"@type" : @"message", @"id" : @(mid),
				@"chat_id" : @(kDevChatId), @"date" : @(baseTime + 299),
				@"sender_id" : @{@"@type" : @"messageSenderUser", @"user_id" : @(senderPeer)},
				@"content" : content}) mutableCopy];
		row[@"chatId"] = @(kDevChatId);
		return row;
	};
	NSDictionary *(^plain)(NSString *) = ^NSDictionary *(NSString *text){
		return @{@"@type" : @"richTextPlain", @"text" : text};
	};
	[list addObject:raw(45, @{@"@type" : @"messageRichMessage", @"message" : @{@"is_full" : @NO, @"blocks" : @[
		@{@"@type" : @"pageBlockSectionHeading", @"text" : plain(@"Release notes"), @"size" : @1},
		@{@"@type" : @"pageBlockParagraph", @"text" : @{@"@type" : @"richTexts", @"texts" : @[
			plain(@"Energy is "), @{@"@type" : @"richTextMathematicalExpression", @"expression" : @"E=mc^2"},
			plain(@", see "), @{@"@type" : @"richTextUrl", @"text" : plain(@"the site"), @"url" : @"https://telegram.org"}]}},
		@{@"@type" : @"pageBlockMathematicalExpression", @"expression" : @"a^2 + b^2 = c^2"},
		@{@"@type" : @"pageBlockTable", @"caption" : plain(@""), @"cells" : @[
			@[@{@"text" : plain(@"Device"), @"is_header" : @YES}, @{@"text" : plain(@"Tier"), @"is_header" : @YES}],
			@[@{@"text" : plain(@"iPod 4")}, @{@"text" : plain(@"Vintage")}]]},
		@{@"@type" : @"pageBlockBlockQuote", @"credit" : plain(@"Official"), @"blocks" : @[
			@{@"@type" : @"pageBlockParagraph", @"text" : plain(@"Quoted words")}]},
		@{@"@type" : @"pageBlockButtonRow", @"buttons" : @[@{@"text" : plain(@"Open site"),
			@"type" : @{@"@type" : @"inlineKeyboardButtonTypeUrl", @"url" : @"https://telegram.org"},
			@"style" : @{@"@type" : @"buttonStylePrimary"}}]}]}})];
	[list addObject:raw(46, @{@"@type" : @"messageWidget", @"html" : @"<h1>Widget</h1><p>Hello from a bot.</p>",
		@"caption" : @{@"text" : @"Weather"}})];
	[list addObject:raw(47, @{@"@type" : @"messagePoll", @"poll" : @{@"id" : @"1",
		@"question" : @{@"text" : @"Where do we meet?"}, @"type" : @{@"@type" : @"pollTypeRegular"},
		@"total_voter_count" : @0, @"options" : @[
			@{@"text" : @{@"text" : @"The park"}, @"media" : @{@"@type" : @"pollMediaLocation", @"location" : @{}}},
			@{@"text" : @{@"text" : @"Read the plan", @"entities" : @[@{@"offset" : @9, @"length" : @4,
					@"type" : @{@"@type" : @"textEntityTypeTextUrl", @"url" : @"https://t.me"}}]}},
			@{@"text" : @{@"text" : @"The menu"}, @"media" : @{@"@type" : @"pollMediaDocument", @"document" : @{}}}]}})];
	[list addObject:raw(57, @{@"@type" : @"messageGiveawayWinners", @"boosted_chat_id" : @(kDevChatId),
		@"winner_count" : @12, @"winner_user_ids" : @[@777000, @(senderBot), @(senderPeer)],
		@"prize" : @{@"@type" : @"giveawayPrizeStars", @"star_count" : @500}})];
	[list addObject:raw(48, @{@"@type" : @"messageStakeDice", @"value" : @5, @"stake_gram_amount" : @1000000000LL,
		@"prize_gram_amount" : @2000000000LL, @"final_state" : @{@"@type" : @"diceStickersRegular", @"sticker" : @{}}})];
	[list addObject:raw(50, @{@"@type" : @"messageTonConnectRequest", @"session_id" : @1,
		@"state" : @{@"@type" : @"tonConnectRequestStatePending", @"expiration_date" : @0},
		@"dapp_name" : @"Fragment"})];
	// 24-26 and 51-56: game, invoice and stories through the real flatten,
	// and official's centred service cards.
	[list addObject:raw(24, @{@"@type" : @"messageGame", @"game" : @{@"id" : @1, @"short_name" : @"corsairs",
		@"title" : @"Corsairs", @"description" : @"An HTML5 sea battle", @"text" : @{@"text" : @""}}})];
	[list addObject:raw(25, @{@"@type" : @"messageInvoice", @"currency" : @"USD", @"total_amount" : @2999,
		@"is_test" : @YES, @"product_info" : @{@"title" : @"Telegram Premium (1 Year)",
			@"description" : @{@"text" : @"Faster downloads and more"}}})];
	[list addObject:raw(26, @{@"@type" : @"messageStory", @"story_poster_chat_id" : @(senderPeer),
		@"story_id" : @1, @"via_mention" : @NO})];
	[list addObject:raw(51, @{@"@type" : @"messageStory", @"story_poster_chat_id" : @(senderPeer),
		@"story_id" : @2, @"via_mention" : @YES})];
	[list addObject:raw(52, @{@"@type" : @"messageChatSetBackground", @"old_background_message_id" : @0,
		@"only_for_self" : @NO, @"background" : @{@"background" : @{@"type" : @{@"fill" : @{@"color" : @(0x6fa3d8)}}}}})];
	[list addObject:raw(53, @{@"@type" : @"messageSuggestBirthdate", @"birthdate" : @{@"day" : @5, @"month" : @3,
		@"year" : @1990}})];
	[list addObject:raw(54, @{@"@type" : @"messageCall", @"is_video" : @NO, @"duration" : @185,
		@"discard_reason" : @{@"@type" : @"callDiscardReasonHungUp"}})];
	[list addObject:raw(49, @{@"@type" : @"messageSuggestProfilePhoto", @"photo" : @{@"sizes" : @[
		@{@"photo" : @{@"id" : @(999999)}}]}})];

	// 30. Final interactive text
	[list addObject:@{
		@"id"         : @30,
		@"chatId"     : @(kDevChatId),
		@"senderId"   : @(senderBot),
		@"outgoing"   : @YES,
		@"date"       : @(baseTime + 300),
		@"text"       : @"All 30 TDLib message types verified and running on iOS 7! 🚀",
		@"kind"       : @"messageText",
		@"reaction"   : @"🔥",
	}];

	return list;
}

#pragma mark - Mock Media & Fixtures

+ (UIImage *)imageForPhotoId:(int64_t)photoId {
	static NSMutableDictionary *cache = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		cache = [NSMutableDictionary dictionary];
	});

	NSNumber *key = @(photoId);
	UIImage *cached = cache[key];
	if (cached) return cached;

	NSString *bundlePath = [NSBundle mainBundle].bundlePath;
	NSString *filename = nil;

	switch (photoId) {
		case -301: filename = @"builtin-wallpaper-4.jpg"; break; // Mountain valley landscape
		case -302: filename = @"builtin-wallpaper-1.jpg"; break; // Colorful umbrellas
		case -303: filename = @"builtin-wallpaper-3.jpg"; break; // City skyline in rain
		case -304: filename = @"builtin-wallpaper-2.jpg"; break; // Rustic wood planks
		case -305: filename = @"builtin-wallpaper-0.jpg"; break; // Telegram doodles pattern
		default: break;
	}

	if (filename) {
		NSString *path = [[NSBundle mainBundle] pathForResource:[filename stringByDeletingPathExtension]
														 ofType:[filename pathExtension]];
		if (!path) path = [bundlePath stringByAppendingPathComponent:filename];
		if (path) {
			UIImage *img = [UIImage imageWithContentsOfFile:path];
			if (img) {
				cache[key] = img;
				return img;
			}
		}
	}

	if (photoId == -201) {
		UIImage *s = [TGIcons thumbsUpSticker];
		if (s) { cache[key] = s; return s; }
	} else if (photoId == -101) {
		UIImage *s = [TGIcons goldStarSticker];
		if (s) { cache[key] = s; return s; }
	} else if (photoId == -102) {
		UIImage *s = [TGIcons cinemaSticker];
		if (s) { cache[key] = s; return s; }
	}

	// Fallback to builtin wallpaper 0
	NSString *fallback = [bundlePath stringByAppendingPathComponent:@"builtin-wallpaper-0.jpg"];
	UIImage *fImg = [UIImage imageWithContentsOfFile:fallback];
	if (fImg) {
		cache[key] = fImg;
		return fImg;
	}
	return nil;
}

+ (UIImage *)avatarForUserId:(int64_t)userId {
	static NSMutableDictionary *avatarCache = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		avatarCache = [NSMutableDictionary dictionary];
	});

	NSNumber *key = @(userId);
	UIImage *cached = avatarCache[key];
	if (cached) return cached;

	NSString *bundlePath = [NSBundle mainBundle].bundlePath;
	NSString *filename = nil;
	if (userId == 20002) {
		filename = @"avatar-durov.jpg";
	} else if (userId == 10001) {
		filename = @"avatar-bot.jpg";
	}

	if (filename) {
		NSString *path = [[NSBundle mainBundle] pathForResource:[filename stringByDeletingPathExtension]
														 ofType:[filename pathExtension]];
		if (!path) path = [bundlePath stringByAppendingPathComponent:filename];
		if (path) {
			UIImage *img = [UIImage imageWithContentsOfFile:path];
			if (img) {
				avatarCache[key] = img;
				return img;
			}
		}
	}
	return nil;
}

+ (UIImage *)trackArtwork {
	return [TGIcons synthwaveTrackArtwork];
}

+ (NSDictionary *)devGroupChatRecord {
	return @{
		@"@type" : @"chat",
		@"id" : @(kDevChatId),
		@"title" : @"LegacyTG Dev Group",
		@"type" : @{@"@type" : @"chatTypeSupergroup", @"supergroup_id" : @7777777, @"is_channel" : @NO},
		@"permissions" : @{@"can_invite_users" : @YES, @"can_send_basic_messages" : @YES,
			@"can_send_photos" : @NO},
	};
}

+ (NSDictionary *)devGroupFullInfo {
	return @{
		@"@type" : @"supergroupFullInfo",
		@"linked_chat_id" : @(kDevDurovChatId),
		@"can_set_sticker_set" : @YES,
		@"unrestrict_boost_count" : @2,
		@"has_aggressive_anti_spam_enabled" : @YES,
		@"can_toggle_aggressive_anti_spam" : @YES,
		@"member_count" : @128,
		@"administrator_count" : @3,
		@"banned_count" : @2,
	};
}

+ (NSDictionary *)devSupergroupSettings {
	return @{
		@"isForum" : @YES,
		@"isBroadcast" : @NO,
		@"joinByRequest" : @YES,
		@"hiddenMembers" : @NO,
		@"canHideMembers" : @YES,
		@"automaticTranslation" : @YES,
		@"editable" : @"legacytg_dev",
		@"active" : @[@"legacytg_dev"],
		@"disabled" : @[],
	};
}

+ (NSArray *)devGroupAdmins {
	return @[
		@{@"id" : @10001, @"name" : @"Pavel Durov", @"tag" : @"Founder", @"owner" : @YES, @"editable" : @NO},
		@{@"id" : @20002, @"name" : @"Alice", @"tag" : @"Moderator", @"owner" : @NO, @"editable" : @YES},
		@{@"id" : @30003, @"name" : @"Bob", @"tag" : @"Support", @"owner" : @NO, @"editable" : @YES},
	];
}

+ (NSArray *)devGroupMembers {
	return @[
		@{@"id" : @10001, @"name" : @"Pavel Durov", @"status" : @"owner"},
		@{@"id" : @20002, @"name" : @"Alice", @"status" : @"admin"},
		@{@"id" : @30003, @"name" : @"Bob", @"status" : @"admin"},
		@{@"id" : @40004, @"name" : @"Charlie", @"status" : @"member"},
	];
}

+ (NSArray *)devBannedMembers {
	return @[
		@{@"id" : @50005, @"name" : @"Spam Bot", @"status" : @"banned"},
		@{@"id" : @60006, @"name" : @"Flood Account", @"status" : @"banned"},
	];
}

+ (NSArray *)devInviteLinks {
	return @[
		@{@"link" : @"https://t.me/+DevShowcasePrimary", @"name" : @"Main Invite", @"primary" : @YES, @"revoked" : @NO, @"members" : @42, @"memberLimit" : @100, @"date" : @1700000000, @"expireDate" : @1800000000},
		@{@"link" : @"https://t.me/+DevShowcaseQA", @"name" : @"QA Testers", @"primary" : @NO, @"revoked" : @NO, @"members" : @7, @"memberLimit" : @20, @"date" : @1710000000, @"pendingJoinRequests" : @2},
		@{@"link" : @"https://t.me/+DevShowcaseOld", @"name" : @"Old Beta", @"primary" : @NO, @"revoked" : @YES, @"members" : @15, @"memberLimit" : @0, @"date" : @1690000000},
	];
}

+ (NSArray *)devJoinRequests {
	return @[
		@{@"id" : @70007, @"name" : @"Elena", @"date" : @1732500000, @"bio" : @"iOS 6 tester on iPhone 4S"},
		@{@"id" : @80008, @"name" : @"Dmitry", @"date" : @1732550000, @"bio" : @"armv7 contributor"},
	];
}

@end

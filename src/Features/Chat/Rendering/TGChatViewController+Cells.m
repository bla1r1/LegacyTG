#import "TGChatCellLogic.h"
#import "TGStoryViewerViewController.h"
#import "TGSettingsStore.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGRenderedLabel.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGMessageServiceCell.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGTextRender.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGBubbleBackImage.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGPerf.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGChatViewControllerInternal.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGMessageCellFactory.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGNameWithStatus.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import <objc/runtime.h>
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGCapabilities.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGStyle.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGMusicPlayer.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGMessageAudienceViewController.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGCustomEmojiStore.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGStickerBudget.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGDevice.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"
#import "TGMessageModel.h"
#import "TGPresent.h"
#import "TGStoryViewerViewController.h"

/// A background link's colours as the swatch official draws for a plain or
/// gradient wallpaper: one colour, or the colours top to bottom. Small and
/// stretched by the view, so it costs one tiny bitmap per row.
static UIImage *TGLinkFillImage(NSArray *colours) {
	NSUInteger count = colours.count;
	CGSize size = CGSizeMake(TGMetricScaleFull, MAX(count, (NSUInteger)1) * TGMetricPadSmall);
	UIGraphicsBeginImageContextWithOptions(size, YES, TGMetricScaleFull);
	CGContextRef context = UIGraphicsGetCurrentContext();
	NSMutableArray *cg = [NSMutableArray arrayWithCapacity:count];
	for (NSNumber *value in colours) {
		[cg addObject:(__bridge id)TGColourFromRGB((uint32_t)[value unsignedIntValue]).CGColor];
	}
	if (count == 1) {
		CGContextSetFillColorWithColor(context, (__bridge CGColorRef)cg[0]);
		CGContextFillRect(context, CGRectMake(0, 0, size.width, size.height));
	} else if (count > 1) {
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)cg, NULL);
		CGContextDrawLinearGradient(context, gradient, CGPointZero,
				CGPointMake(0, size.height), 0);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@implementation TGChatViewController (Cells)

/// Documents, voice notes, polls, cards and locations place their stamp with
/// TGPlaceStamp, which leaves room for the eye only when it is showing; the
/// text path shows it itself. A channel post of any of those kinds turns the
/// eye on here and places the stamp again so the count and the eye line up.
- (void)placeViewsEyeIn:(TGBubbleCell *)cell message:(NSDictionary *)m
				 layout:(TGMessageLayout *)layout mine:(BOOL)mine {
	if (layout.isService || !cell.viewsEye.hidden || !cell.time.text.length || cell.time.hidden)
		return;
	if ([m[@"viewCount"] longLongValue] <= 0)
		return;
	TGTheme *theme = [TGTheme shared];
	cell.viewsEye.image = [TGIcons glyphNamed:@"eye"
									  colour:(mine ? [theme timeMineColour] : [theme timeColour])
										side:kStampEyeSide];
	cell.viewsEye.hidden = NO;
	TGPlaceStamp(cell, layout.bubbleFrame, layout.timeWidth, mine);
	if (mine)
		TGPlaceTicks(cell, layout.bubbleFrame);
	[cell.bubble bringSubviewToFront:cell.viewsEye];
}

static char kTGReactionChipInfoKey;
/// Rows on each side of the one coming into view whose body text is drawn ahead.
/// Rows ahead-of-time rendered on each side of the visible centre.
/// Vintage hardware has one slow core: more prefetch rows mean fewer
/// sync layout stalls on the main thread when the user scrolls fast.
static NSInteger TGBodyPrefetchRows(void) {
	return [TGDevice tier] <= TGDeviceTierVintage ? 8 : 4;
}
static char kTGReactionChipsShownKey;

#pragma mark - table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	self.secretPlaceholder.hidden = self.messages.count > 0;
	return (NSInteger)self.messages.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	NSDictionary *m = self.messages[indexPath.row];
	BOOL mine = TGMsgOutgoing(m);
	// One row has a sixtieth of a second if the scroll is to hold 60 fps, and
	// a thirtieth before it is visibly jerky on an A4. Anything over that
	// names itself and its kind in the log; under it this costs one
	// mach_absolute_time.
	double cellStart = TGPerfNow();
	TGMessageLayout *layout = [self layoutForMessage:m atRow:indexPath.row];

	// The shared factory owns the elements: bubble, service plate, day header
	// and unread band. It resets a reused cell and places the base from the
	// cached layout; a service element is complete and returns here.
	TGMessageCellKind kind = TGMessageCellKindForMessage(m, layout);
	// A service line names the sender and, for a pin, quotes the message;
	// both can resolve after the plate was measured. Refresh the words here,
	// as the old in-screen service branch did, without re-measuring frames.
	if (layout.isService && !layout.isUnreadSeparator)
		layout.serviceText = [self serviceLineForMessage:m];
	UITableViewCell *ready = [TGMessageCellFactory cellForTableView:tableView
															 message:m
															  layout:layout];
	if (kind != TGMessageCellKindBubble) {
		if (kind == TGMessageCellKindService) {
			UIImageView *changeAvatar = (UIImageView *)[ready.contentView viewWithTag:0x9015];
			if ([m[@"kind"] isEqualToString:@"messageChatChangePhoto"] &&
				[m[@"photoId"] isKindOfClass:NSNumber.class]) {
				if (!changeAvatar) {
					changeAvatar = [[UIImageView alloc] initWithFrame:CGRectZero];
					changeAvatar.tag = 0x9015;
					changeAvatar.contentMode = UIViewContentModeScaleAspectFill;
					changeAvatar.clipsToBounds = YES;
					changeAvatar.layer.cornerRadius = TGCornerCapsule(TGMetricListAvatar);
					[ready.contentView addSubview:changeAvatar];
				}
				CGFloat side = TGMetricListAvatar;
				changeAvatar.frame = CGRectMake(
						TGCenteredOrigin(ready.contentView.bounds.size.width, side),
						CGRectGetMaxY(layout.bubbleFrame) + TGMetricPadSmall,
						side, side);
				changeAvatar.image = [self imageFor:m];
				changeAvatar.hidden = NO;
			} else {
				changeAvatar.hidden = YES;
			}
		}
		TGPerfReport("cell", [m[@"kind"] UTF8String], cellStart, 33.0);
		return ready;
	}
	TGBubbleCell *cell = (TGBubbleCell *)ready;

	// A row that is not the standard bubble path (service, audio, round note)
	// still inherits the previous message's chips unless they are hidden
	// before the branch returns.
	UIView *reactionChips = [cell.contentView viewWithTag:0x9005];
	reactionChips.hidden = YES;
	UIImageView *senderStatus = (UIImageView *)[cell.bubble viewWithTag:0x9006];
	senderStatus.hidden = YES;
	// The same for the comments footer, its rule and a preview's picture:
	// a card branch returns before they are placed, and a reused cell showed
	// a channel post's "12 Comments" across a checklist.
	static const NSInteger kLeftovers[] = {0x9003, 0x9008, 0x900C, 0x900D};
	for (size_t i = 0; i < sizeof(kLeftovers) / sizeof(kLeftovers[0]); i++)
		[cell.bubble viewWithTag:kLeftovers[i]].hidden = YES;

	// 1. Who wrote it. This runs before the service and audio branches
	// return: the layout indents the bubble by the avatar column and keeps a
	// line for the name whether or not the branch draws one, so a track or a
	// voice note skipping it looked shifted under an empty strip.
	int64_t senderId = [m[@"senderId"] longLongValue];
	if (layout.senderName.length) {
		cell.senderAvatar.hidden = NO;
		cell.senderAvatar.image = [TGIcons roundedImage:[self avatarForUser:senderId name:layout.senderName]
												   size:layout.senderAvatarFrame.size
												 radius:TGCornerCapsule(layout.senderAvatarFrame.size.width)
												corners:UIRectCornerAllCorners];
		cell.senderAvatar.frame = layout.senderAvatarFrame;

		cell.sender.hidden = NO;
		int64_t statusId = [[TGMessageStore shared] emojiStatusIdForUser:senderId];
		cell.sender.attributedText = TGNameWithStatus(layout.senderName, statusId, cell.sender.font, TGSenderColour(senderId));
		cell.sender.frame = layout.senderFrame;
	}
	// The sender's group tag (ChatMessageBubbleItemNode's admin badge): a
	// tinted pill for an owner or administrator, a grey word for a member.
	UILabel *tag = (UILabel *)[cell.bubble viewWithTag:0x900E];
	if (layout.senderName.length && layout.senderTag.length){
		if (!tag){
			tag = [[UILabel alloc] initWithFrame:CGRectZero];
			tag.tag = 0x900E;
			tag.backgroundColor = [UIColor clearColor];
			tag.font = TGFontMicro();
			tag.textAlignment = NSTextAlignmentCenter;
			[cell.bubble addSubview:tag];
		}
		BOOL role = [layout.senderTagRole isEqualToString:@"owner"] ||
				[layout.senderTagRole isEqualToString:@"admin"];
		UIColor *colour = [[TGTheme shared] memberTagColourForRole:layout.senderTagRole];
		tag.text = layout.senderTag;
		tag.textColor = colour;
		tag.frame = layout.senderTagFrame;
		// The layer's own fill takes a radius without a mask.
		tag.layer.backgroundColor = role ? [colour colorWithAlphaComponent:TGAlphaTagFill].CGColor : NULL;
		tag.layer.cornerRadius = TGCornerCapsule(layout.senderTagFrame.size.height);
		tag.hidden = NO;
	} else {
		tag.hidden = YES;
	}
	// A booster's bolt, with the count past one, at the end of the name
	// line in the name's colour (ChatMessageBubbleItemNode's boost badge).
	UIButton *boost = (UIButton *)[cell.bubble viewWithTag:0x900B];
	NSString *boostText = layout.senderName.length ? TGMessageBoostBadgeText(m) : nil;
	if (boostText){
		if (!boost){
			boost = [UIButton buttonWithType:UIButtonTypeCustom];
			boost.tag = 0x900B; // 0x9008 is the comments rule, 0x900A the repliers
			boost.userInteractionEnabled = NO;
			boost.titleLabel.font = TGFontMicro();
			boost.alpha = TGAlphaSecondary;
			boost.contentHorizontalAlignment = UIControlContentHorizontalAlignmentRight;
			[cell.bubble addSubview:boost];
		}
		UIColor *nameColour = TGSenderColour(senderId);
		[boost setImage:[TGIcons glyphNamed:@"flash" colour:nameColour side:TGMetricLineMicro]
			   forState:UIControlStateNormal];
		[boost setTitle:boostText forState:UIControlStateNormal];
		[boost setTitleColor:nameColour forState:UIControlStateNormal];
		CGFloat boostW = TGMessageBoostBadgeWidth(m);
		CGRect line = layout.senderFrame;
		boost.frame = CGRectMake(CGRectGetMaxX(line) - boostW, line.origin.y, boostW, line.size.height);
		boost.hidden = NO;
		line.size.width = MAX(TGMetricZero, line.size.width - boostW);
		cell.sender.frame = line;
	} else {
		boost.hidden = YES;
	}

	// 2. Card-like bubbles (polls, checklists, documents, contacts, locations).
	// Pure service events, day headers and the unread band never reach here:
	// the factory returned their element already.
	if ([self configureServiceCell:cell message:m layout:layout isMine:mine indexPath:indexPath]) {
		[self placeViewsEyeIn:cell message:m layout:layout mine:mine];
		UITableViewCell *done = [self finalizeCell:cell message:m layout:layout isMine:mine];
		TGPerfReport("cell", [m[@"kind"] UTF8String], cellStart, 33.0);
		return done;
	}

	// 3. Audio cells (calls, audio tracks, voice notes)
	if ([self configureAudioCell:cell message:m layout:layout isMine:mine indexPath:indexPath]) {
		[self placeViewsEyeIn:cell message:m layout:layout mine:mine];
		UITableViewCell *done = [self finalizeCell:cell message:m layout:layout isMine:mine];
		TGPerfReport("cell", [m[@"kind"] UTF8String], cellStart, 33.0);
		return done;
	}

	TGTheme *theme = [TGTheme shared];
	UIColor *bodyColor = mine ? [theme bubbleMineTextColour] : [theme bubbleTheirsTextColour];

	// 4. Round video notes or animated stickers
	if ([self configureRoundOrStickerCell:cell message:m layout:layout isMine:mine]) {
		UITableViewCell *done = [self finalizeCell:cell message:m layout:layout isMine:mine];
		TGPerfReport("cell", [m[@"kind"] UTF8String], cellStart, 33.0);
		return done;
	}

	// 5. Quote headers & replies
	[self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width];

	if (layout.quoteText) {
		cell.quoteBar.hidden = NO;
		cell.quoteBar.backgroundColor = [theme bubbleAccentColour:mine];
		cell.quoteBar.frame = layout.quoteBarFrame;

		cell.quoteAuthor.hidden = NO;
		cell.quoteAuthor.font = TGFontCaptionStrong();
		cell.quoteAuthor.textColor = [theme bubbleAccentColour:mine];
		NSString *qAuthor = layout.quoteAuthor ?: TGLocalized(@"Reply");
		int64_t authorStatusId = [self quoteAuthorStatusIdFor:m];
		cell.quoteAuthor.attributedText = TGNameWithStatus(qAuthor, authorStatusId, cell.quoteAuthor.font, [theme accentColour]);
		cell.quoteAuthor.frame = layout.quoteAuthorFrame;

		cell.quote.hidden = NO;
		cell.quote.numberOfLines = 1;
		cell.quote.font = TGFontCaption();
		cell.quote.textColor = bodyColor;
		if (layout.quoteEntities.count) {
			cell.quote.attributedText = TGAttributedMessageText(layout.quoteText, layout.quoteEntities, cell.quote.font, cell.quote.textColor);
		} else {
			cell.quote.text = layout.quoteText;
		}
		cell.quote.frame = layout.quoteFrame;
		// A quote the sender picked by hand wears official's quote mark in
		// the reply's top right corner (ChatMessageReplyInfoNode).
		UIImageView *mark = (UIImageView *)[cell.bubble viewWithTag:0x900D];
		if ([m[@"replyQuoteManual"] boolValue]){
			if (!mark){
				mark = [[UIImageView alloc] init];
				mark.tag = 0x900D;
				[cell.bubble addSubview:mark];
			}
			CGFloat side = TGMetricLineMicro;
			mark.image = [TGIcons glyphNamed:@"quote" colour:[theme bubbleAccentColour:mine] side:side];
			CGRect author = layout.quoteAuthorFrame;
			mark.frame = CGRectMake(CGRectGetMaxX(layout.quoteFrame) - side, author.origin.y, side, side);
			mark.hidden = NO;
			author.size.width = MAX(TGMetricZero, author.size.width - side - TGMetricPadSmall);
			cell.quoteAuthor.frame = author;
		} else {
			mark.hidden = YES;
		}

		NSNumber *replyId = [m[@"replyId"] isKindOfClass:NSNumber.class]
				? m[@"replyId"] : nil;
		__weak typeof(self) weakCells = self;
		cell.onQuoteTapped = [m[@"replyStoryId"] intValue] ? ^{
			[weakCells openRepliedStoryOf:m];
		} : replyId ? ^{
			[weakCells jumpToReplyOf:m];
		} : nil;
	}

	cell.mediaStamp.hidden = YES;

	// 6. Media thumbnails & photo albums
	[self configureMediaForCell:cell message:m layout:layout isMine:mine];

	// 7. Message body text
	cell.body.hidden = (layout.bodySize.height == 0 || layout.isSticker);
	cell.body.numberOfLines = 0;
	cell.body.lineBreakMode = NSLineBreakByWordWrapping;
	cell.body.font = TGFontAtSize([TGTheme shared].messageFontSize);
	NSArray *entities = m[@"entities"];
	if (entities.count) {
		// A revealed spoiler is rare and changes the text; it is not kept.
		BOOL revealed = [self.revealedSpoilers containsObject:m[@"id"] ?: @0];
		NSAttributedString *body = !revealed && [layout.attributedBodyColour isEqual:bodyColor]
				? layout.attributedBody : nil;
		if (!body) {
			body = TGAttributedMessageTextRevealing(m[@"text"], entities,
					TGFontAtSize([TGTheme shared].messageFontSize), bodyColor, revealed);
			layout.attributedBody = revealed ? nil : body;
			layout.attributedBodyColour = revealed ? nil : bodyColor;
		}
		cell.body.attributedText = body;
	} else {
		TGSetBodyText(cell.body, m[@"text"], bodyColor);
	}
	cell.body.frame = layout.bodyFrame;
	if ([cell.body isKindOfClass:TGRenderedLabel.class])
		((TGRenderedLabel *)cell.body).renderKey = cell.body.hidden ? nil
				: [self bodyRenderKeyFor:m layout:layout mine:mine
						revealed:[self.revealedSpoilers containsObject:m[@"id"] ?: @0]];
	[self configureCustomEmojiInCell:cell message:m layout:layout];

	// 7b. Link preview block
	if (!CGRectIsEmpty(layout.linkPreviewFrame)) {
		cell.linkPreviewBar.hidden = NO;
		cell.linkPreviewBar.backgroundColor = [theme bubbleAccentColour:mine];
		cell.linkPreviewBar.frame = layout.linkBarFrame;

		if (layout.linkSite.length) {
			cell.linkPreviewSite.hidden = NO;
			cell.linkPreviewSite.textColor = [theme bubbleAccentColour:mine];
			cell.linkPreviewSite.text = layout.linkSite;
			cell.linkPreviewSite.frame = layout.linkSiteFrame;
		}

		if (layout.linkTitle.length) {
			cell.linkPreviewTitle.hidden = NO;
			cell.linkPreviewTitle.textColor = [theme primaryTextColour];
			cell.linkPreviewTitle.text = layout.linkTitle;
			cell.linkPreviewTitle.frame = layout.linkTitleFrame;
		}

		if (layout.linkDesc.length) {
			cell.linkPreviewDesc.hidden = NO;
			cell.linkPreviewDesc.textColor = [theme bubbleSecondaryColour:mine];
			cell.linkPreviewDesc.text = layout.linkDesc;
			cell.linkPreviewDesc.frame = layout.linkDescFrame;
		}

		// The button opens the link, as a tap on the preview does
		// (official linkButtonNode under the preview).
		if (layout.linkAction.length) {
			cell.linkPreviewAction.hidden = NO;
			cell.linkPreviewAction.textColor = [theme bubbleAccentColour:mine];
			cell.linkPreviewAction.text = layout.linkAction;
			cell.linkPreviewAction.frame = layout.linkActionFrame;
		}

		cell.linkPreviewButton.hidden = NO;
		cell.linkPreviewButton.frame = CGRectIsEmpty(layout.linkActionFrame)
				? layout.linkPreviewFrame
				: CGRectUnion(layout.linkPreviewFrame, layout.linkActionFrame);
		cell.linkPreviewUrl = layout.linkUrl;
	}
	// The preview's picture rides the same image cache as a photo's.
	UIImageView *linkMedia = (UIImageView *)[cell.bubble viewWithTag:0x900C];
	if (!CGRectIsEmpty(layout.linkMediaFrame)){
		if (!linkMedia){
			linkMedia = [[UIImageView alloc] init];
			linkMedia.tag = 0x900C;
			linkMedia.contentMode = UIViewContentModeScaleAspectFill;
			// No clipsToBounds / cornerRadius: images arrive pre-rounded via
			// TGIcons roundedImage:size:radius:corners:, so the GPU never needs
			// an offscreen mask pass for each link preview thumbnail.
			[cell.bubble addSubview:linkMedia];
		}
		NSArray *fill = [m[@"linkPreviewFill"] isKindOfClass:NSArray.class] ? m[@"linkPreviewFill"] : nil;
		if (fill.count) {
			linkMedia.image = TGLinkFillImage(fill);
		} else {
			NSDictionary *picture = @{@"photoId" : m[@"linkPreviewPhotoId"]};
			UIImage *raw = [self imageFor:picture];
			if (raw) {
				// Async round + cache via TGIcons so linkMedia never blocks main.
				[TGIcons setRoundedImage:raw inView:linkMedia
									size:layout.linkMediaFrame.size
								  radius:TGMetricCornerSmall];
			} else {
				[TGIcons setRoundedImage:nil inView:linkMedia size:CGSizeZero radius:0];
				[self fetchImageForMessage:picture];
			}
		}
		linkMedia.backgroundColor = [theme separatorColour];
		linkMedia.frame = layout.linkMediaFrame;
		linkMedia.hidden = NO;
	} else {
		linkMedia.hidden = YES;
	}

	__weak typeof(self) weakSelf = self;
	cell.onLinkTapped = ^(NSString *url) {
		int32_t seconds = TGMediaTimestampFromLink(url);
		if (seconds >= 0)
			[weakSelf openMediaOfMessage:m atSeconds:seconds];
		else {
			NSString *card = TGCopyLinkValue(url, @"card");
			NSString *ton = TGCopyLinkValue(url, @"ton");
			if (card)
				[weakSelf openBankCard:card];
			else if (ton)
				[weakSelf copyTonAddress:ton];
			else
				[weakSelf handleOpenLink:url];
		}
	};

	// 8. Reactions: pills under the bubble, one per group. A group with a
	// single named reactor shows that person's face beside the emoji, which
	// is what makes "who reacted" answerable without opening anything.
	[self configureReactionChipsForCell:cell message:m layout:layout];

	// 8b. Comments, under a channel post that has a discussion group
	UIButton *comments = (UIButton *)[cell.bubble viewWithTag:0x9003];
	if ([m[@"canComment"] boolValue]) {
		if (!comments) {
			comments = [UIButton buttonWithType:UIButtonTypeCustom];
			comments.tag = 0x9003;
			comments.titleLabel.font = TGFontCaptionStrong();
			comments.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
			[comments addTarget:self action:@selector(commentsTapped:)
			   forControlEvents:UIControlEventTouchUpInside];
			// The arrow sits at the bubble's right edge, apart from the
			// count (ChatMessageCommentFooterContentNode).
			UIImageView *arrow = [[UIImageView alloc] init];
			arrow.tag = 0x9007; // 0x9005 is the reaction chips, looked up across the whole cell
			arrow.contentMode = UIViewContentModeRight;
			arrow.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
					UIViewAutoresizingFlexibleHeight;
			[comments addSubview:arrow];
			[cell.bubble addSubview:comments];
		}
		NSString *label = TGMessageCommentsTitle([m[@"replyCount"] integerValue]);
		comments.hidden = NO;
		[comments setTitle:label forState:UIControlStateNormal];
		// The latest commenters' faces stand in for the icon, overlapping,
		// as ChatMessageCommentFooterContentNode draws up to three.
		NSArray *repliers = m[@"recentRepliers"];
		UIImage *faces = repliers.count ? [self replierFaces:repliers] : nil;
		[comments setImage:faces ?: [TGIcons glyphNamed:@"chat"
									   colour:[theme bubbleAccentColour:mine]
										 side:TGMetricLineCaption]
				  forState:UIControlStateNormal];
		comments.titleEdgeInsets = UIEdgeInsetsMake(0, TGMetricPadSmall, 0, 0);
		[comments setTitleColor:[theme bubbleAccentColour:mine] forState:UIControlStateNormal];
		comments.frame = CGRectInset(layout.commentsFrame, kPadH, TGMetricZero);
		// A hairline across the whole bubble sets the footer apart, as the
		// contact card's button row is.
		UIView *rule = [cell.bubble viewWithTag:0x9008];
		if (!rule){
			rule = [[UIView alloc] init];
			rule.tag = 0x9008; // 0x9006 is the sender status icon
			[cell.bubble addSubview:rule];
		}
		rule.hidden = NO;
		rule.backgroundColor = [theme bubbleSeparatorColour:mine];
		rule.frame = CGRectMake(layout.commentsFrame.origin.x, layout.commentsFrame.origin.y,
				layout.commentsFrame.size.width, TGMetricHairline);
		UIImageView *arrow = (UIImageView *)[comments viewWithTag:0x9007];
		arrow.image = [TGIcons glyphNamed:@"chevronRight" colour:[theme bubbleAccentColour:mine]
									 side:TGMetricStampHeight];
		arrow.frame = CGRectMake(comments.bounds.size.width - TGMetricLineCaption, 0,
				TGMetricLineCaption, comments.bounds.size.height);
	} else {
		comments.hidden = YES;
		[cell.bubble viewWithTag:0x9008].hidden = YES;
	}

	// 8c. A bot's inline buttons sit under the bubble (on contentView),
	// matching official Telegram's layout.
	[[cell.bubble viewWithTag:0x9004] removeFromSuperview];
	UIView *keys = [cell.contentView viewWithTag:0x9004];
	NSArray *rows = m[@"inlineRows"];
	if (rows.count) {
		if (!keys) {
			keys = [[UIView alloc] init];
			keys.tag = 0x9004;
			[cell.contentView addSubview:keys];
		}
		for (UIView *old in [keys.subviews copy])
			[old removeFromSuperview];
		CGFloat top = CGRectGetMaxY(layout.bubbleFrame) + TGMetricBotButtonGap;
		CGFloat width = layout.bubbleFrame.size.width;
		keys.frame = CGRectMake(layout.bubbleFrame.origin.x, top, width,
				rows.count * (TGMetricBotButtonHeight + TGMetricBotButtonGap));
		for (NSUInteger r = 0; r < rows.count; r++) {
			NSArray *row = rows[r];
			CGFloat w = (width - TGMetricBotButtonGap * (row.count - 1)) / row.count;
			for (NSUInteger c = 0; c < row.count; c++) {
				NSDictionary *b = row[c];
				UIButton *key = [UIButton buttonWithType:UIButtonTypeCustom];
				key.frame = CGRectMake(c * (w + TGMetricBotButtonGap),
						r * (TGMetricBotButtonHeight + TGMetricBotButtonGap), w, TGMetricBotButtonHeight);
				key.tag = (NSInteger)(r * 16 + c);
				// Both are greyed; an unsupported key still explains itself on a tap.
				NSString *kind = [b[@"kind"] isKindOfClass:NSString.class] ? b[@"kind"] : @"";
				BOOL works = !([kind isEqualToString:@"unsupported"] || [kind isEqualToString:@"disabled"]);
				key.enabled = !([kind isEqualToString:@"disabled"]);
				NSString *btnStyle = [b[@"style"] isKindOfClass:NSString.class] ? b[@"style"] : @"";
				UIColor *bgColour = [theme isDark]
						? [theme inputFieldColour]
						: [theme cardBackgroundColour];
				UIColor *fgColour = works
						? ([theme isDark] ? [theme primaryTextColour] : [theme accentColour])
						: [theme secondaryTextColour];
				if ([btnStyle isEqualToString:@"buttonStylePrimary"]) {
					bgColour = [theme accentColour];
					fgColour = [theme onAccentColour];
				} else if ([btnStyle isEqualToString:@"buttonStyleDanger"]) {
					bgColour = [theme destructiveColour];
					fgColour = [theme onAccentColour];
				} else if ([btnStyle isEqualToString:@"buttonStyleSuccess"]) {
					bgColour = [theme onlineColour];
					fgColour = [theme onAccentColour];
				}
				key.backgroundColor = bgColour;
				key.layer.cornerRadius = TGMetricCornerControl;
				key.layer.borderWidth = [theme isDark] ? TGMetricBorderNone : TGMetricBorderWidth;
				key.layer.borderColor = [theme separatorColour].CGColor;
				key.titleLabel.font = TGFontCaptionStrong();
				key.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
				[key setTitle:b[@"text"] forState:UIControlStateNormal];
				[key setTitleColor:fgColour forState:UIControlStateNormal];
				// The custom emoji before the title, as official draws it; a
				// picture still loading leaves the title alone until the row redraws.
				id icon = [b[@"iconEmojiId"] longLongValue]
						? [[TGCustomEmojiStore shared] imageForId:[b[@"iconEmojiId"] longLongValue]
															 side:key.titleLabel.font.pointSize]
						: nil;
				if ([icon isKindOfClass:UIImage.class]) {
					[key setImage:icon forState:UIControlStateNormal];
					key.titleEdgeInsets = UIEdgeInsetsMake(TGMetricZero, TGMetricPadSmall, TGMetricZero, TGMetricZero);
				}
				[key addTarget:self action:@selector(botButtonTapped:)
			  forControlEvents:UIControlEventTouchUpInside];
				[keys addSubview:key];
			}
		}
		keys.hidden = NO;
	} else {
		keys.hidden = YES;
	}

	// A stake dice's outcome stands under it on a service plate. iOS 6
	// draws a label's own fill square, so the plate is a view of its own.
	UIView *outcome = [cell.contentView viewWithTag:TGBubbleOutcomeTag];
	if (layout.outcomeText.length) {
		UILabel *outcomeText = outcome.subviews.firstObject;
		if (!outcome) {
			outcome = [[UIView alloc] initWithFrame:CGRectZero];
			outcome.tag = TGBubbleOutcomeTag;
			outcomeText = [[UILabel alloc] initWithFrame:CGRectZero];
			outcomeText.font = TGFontMeta();
			outcomeText.textAlignment = NSTextAlignmentCenter;
			outcomeText.backgroundColor = [UIColor clearColor];
			[outcome addSubview:outcomeText];
			[cell.contentView addSubview:outcome];
		}
		outcome.backgroundColor = [theme serviceBubbleColour];
		outcome.layer.cornerRadius = TGCornerCapsule(layout.outcomeFrame.size.height);
		outcome.frame = layout.outcomeFrame;
		outcomeText.textColor = [theme serviceTextColour];
		outcomeText.frame = outcome.bounds;
		outcomeText.text = layout.outcomeText;
		outcome.hidden = NO;
	} else {
		outcome.hidden = YES;
	}

	// 9. Time & delivery ticks. Eye, text and ticks sit where
	// TGMessageStampPlace put them, in the text line or on the picture's
	// plate. The cell used to shift the text by the eye's room a second time:
	// the count drifted off its eye and the time was cut to "2.1M...".
	BOOL onPicture = !cell.mediaStamp.hidden;
	BOOL hideStamp = [self albumContinuesAfterRow:indexPath.row];
	// A sticker has no bubble: its stamp stands on the wallpaper and gets
	// the plate a photo's stamp has.
	BOOL onWallpaper = layout.isSticker && !onPicture && !hideStamp;
	int64_t viewCount = 0;
	id rawViews = m[@"viewCount"];
	if ([rawViews respondsToSelector:@selector(longLongValue)])
		viewCount = [rawViews longLongValue];
	UIColor *stampColour = (onPicture || onWallpaper) ? [theme onMediaColour]
			: (mine ? [theme timeMineColour] : [theme timeColour]);
	NSString *stampText = hideStamp ? @"" : ([m[@"isEphemeral"] boolValue]
			? [NSString stringWithFormat:@"%@ · %@", TGLocalized(@"Only you"), layout.stamp]
			: layout.stamp);
	if (onWallpaper) {
		CGRect group = layout.timeFrame;
		if (!CGRectIsEmpty(layout.stampEyeFrame))
			group = CGRectUnion(group, layout.stampEyeFrame);
		if (mine && !CGRectIsEmpty(layout.stampTicksFrame))
			group = CGRectUnion(group, layout.stampTicksFrame);
		CGRect plate = CGRectMake(group.origin.x - TGMetricPadSmall,
				CGRectGetMidY(layout.timeFrame) - TGHalf(TGMetricLineCaption),
				group.size.width + TGDoubled(TGMetricPadSmall), TGMetricLineCaption);
		[self applyBakedStampInCell:cell
						 plateFrame:plate
						   eyeFrame:(viewCount > 0 ? layout.stampEyeFrame : CGRectZero)
						  textFrame:layout.timeFrame
						 ticksFrame:layout.stampTicksFrame
							  stamp:stampText
							message:m
							 isMine:mine];
	} else {
		cell.stampPlate.hidden = YES;
		cell.stampPlate.image = nil;
		cell.viewsEye.hidden = !(viewCount > 0 && !hideStamp && !CGRectIsEmpty(layout.stampEyeFrame));
		if (!cell.viewsEye.hidden){
			cell.viewsEye.image = [TGIcons glyphNamed:@"eye" colour:stampColour side:kStampEyeSide];
			cell.viewsEye.frame = layout.stampEyeFrame;
			[cell.bubble bringSubviewToFront:cell.viewsEye];
		}

		CGRect fwdFrame = hideStamp ? CGRectZero : TGStampForwardFrame(m, layout.timeFrame, stampText);
		cell.forwardsIcon.hidden = CGRectIsEmpty(fwdFrame);
		if (!cell.forwardsIcon.hidden){
			cell.forwardsIcon.image = [TGIcons glyphNamed:@"forward" colour:stampColour side:fwdFrame.size.width];
			cell.forwardsIcon.frame = fwdFrame;
			[cell.bubble bringSubviewToFront:cell.forwardsIcon];
		}

		cell.time.hidden = hideStamp;
		cell.time.text = stampText;
		cell.time.textColor = stampColour;
		cell.time.textAlignment = NSTextAlignmentRight;
		cell.time.frame = layout.timeFrame;

		cell.ticks.hidden = !mine || hideStamp;
		if (!cell.ticks.hidden){
			cell.ticks.image = [self ticksForMessage:m white:onPicture];
			cell.ticks.frame = layout.stampTicksFrame;
			[cell.bubble bringSubviewToFront:cell.ticks];
		}
		[cell.bubble bringSubviewToFront:cell.time];
	}

	// 10. Text shadows on the printed plate; service/sticker/round rows sit
	// shell-flat and cast nothing.
	if (!layout.isService && !layout.isSticker && !layout.isRound) {
		UIColor *bodyColor = mine ? [theme bubbleMineTextColour] : [theme bubbleTheirsTextColour];
		// iOS 6 paints textColor over the whole attributed string, so links,
		// mentions and dates lost their colour here; the attributed text
		// already carries bodyColor as its base.
		if (![m[@"entities"] count])
			cell.body.textColor = bodyColor;
		cell.body.shadowColor = [theme etchedTextShadowColour];
		cell.body.shadowOffset = TGMetricShadowOffsetEtched;
		cell.time.textColor = mine ? [theme timeMineColour] : [theme timeColour];
		cell.time.shadowColor = [theme etchedTextShadowColour];
		cell.time.shadowOffset = TGMetricShadowOffsetEtched;
	} else {
		cell.body.shadowColor = nil;
		cell.body.shadowOffset = CGSizeZero;
		cell.time.shadowColor = nil;
		cell.time.shadowOffset = CGSizeZero;
	}

	UITableViewCell *done = [self finalizeCell:cell message:m layout:layout isMine:mine];
	TGPerfReport("cell", [m[@"kind"] UTF8String], cellStart, 33.0);
	return done;
}

/// The row's message, found from the button's place in the table.
- (void)commentsTapped:(UIButton *)button {
	CGPoint at = [button convertPoint:CGPointZero toView:self.table];
	NSIndexPath *path = [self.table indexPathForRowAtPoint:at];
	if (path && path.row < (NSInteger)self.messages.count)
		[self openCommentsForMessage:self.messages[path.row]];
}

#pragma mark - ticks

- (void)applyBakedStampInCell:(TGBubbleCell *)cell
				   plateFrame:(CGRect)plate
					 eyeFrame:(CGRect)eyeFrame
					textFrame:(CGRect)textFrame
				   ticksFrame:(CGRect)ticksFrame
						stamp:(NSString *)stamp
					  message:(NSDictionary *)m
					   isMine:(BOOL)mine
{
	static NSCache *stampCache = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		stampCache = [[NSCache alloc] init];
		stampCache.countLimit = 64;
	});

	TGTheme *theme = [TGTheme shared];
	BOOL hasEye = !CGRectIsEmpty(eyeFrame);
	BOOL hasTicks = mine && !CGRectIsEmpty(ticksFrame);
	// The key names the mark that is drawn; keyed on flags the message does
	// not carry, a sticker kept the clock or the single tick it was first
	// baked with.
	NSInteger tickState = hasTicks ? [self tickKindForMessage:m] + 1 : 0;

	NSString *key = [NSString stringWithFormat:@"%.1fx%.1f|%@|%d|%ld|%d|%d",
					 plate.size.width, plate.size.height,
					 stamp ?: @"", hasEye, (long)tickState,
					 (int)[theme isDark], (int)[TGTheme drawsSkeuomorphicChrome]];
	UIImage *baked = [stampCache objectForKey:key];
	if (!baked && plate.size.width > 0 && plate.size.height > 0) {
		UIGraphicsBeginImageContextWithOptions(plate.size, NO, 0);
		CGRect localPlate = CGRectMake(0, 0, plate.size.width, plate.size.height);
		[[theme mediaStampColour] setFill];
		[[UIBezierPath bezierPathWithRoundedRect:localPlate cornerRadius:TGMetricCornerControl] fill];

		UIColor *ink = [theme onMediaColour];
		if (hasEye) {
			UIImage *eye = [TGIcons glyphNamed:@"eye" colour:ink side:kStampEyeSide];
			[eye drawInRect:CGRectOffset(eyeFrame, -plate.origin.x, -plate.origin.y)];
		}
		CGRect fwdFrame = TGStampForwardFrame(m, textFrame, stamp);
		if (!CGRectIsEmpty(fwdFrame)) {
			UIImage *fwd = [TGIcons glyphNamed:@"forward" colour:ink side:fwdFrame.size.width];
			[fwd drawInRect:CGRectOffset(fwdFrame, -plate.origin.x, -plate.origin.y)];
		}
		if (stamp.length) {
			CGRect localText = CGRectOffset(textFrame, -plate.origin.x, -plate.origin.y);
			UIFont *font = TGFontMicro();
			CGFloat y = localText.origin.y + floor((localText.size.height - font.lineHeight) * 0.5f);
			CGRect drawRect = CGRectMake(localText.origin.x, y, localText.size.width, font.lineHeight);
			[ink set];
			[stamp drawInRect:drawRect withFont:font lineBreakMode:NSLineBreakByClipping alignment:NSTextAlignmentRight];
		}
		if (hasTicks) {
			UIImage *ticksImg = [self ticksForMessage:m white:YES];
			[ticksImg drawInRect:CGRectOffset(ticksFrame, -plate.origin.x, -plate.origin.y)];
		}
		baked = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		if (baked) {
			[stampCache setObject:baked forKey:key];
		}
	}

	cell.stampPlate.hidden = NO;
	cell.stampPlate.backgroundColor = [UIColor clearColor];
	cell.stampPlate.image = baked;
	cell.stampPlate.frame = plate;
	[cell.bubble bringSubviewToFront:cell.stampPlate];
	cell.time.hidden = YES;
	cell.viewsEye.hidden = YES;
	cell.forwardsIcon.hidden = YES;
	cell.ticks.hidden = YES;
}

- (TGTickKind)tickKindForMessage:(NSDictionary *)m {
	// A message TDLib refused gets the mark the retry path explains, and the
	// tap on it resends. The store is the live answer; the history's own
	// "failed" flag covers a chat reopened before the store saw the update.
	int64_t messageId = [m[@"id"] longLongValue];
	TGSendState sendState = [[TGSendStore shared] stateForMessageId:messageId
															 inChat:self.chatId];
	return TGTickKindFor(sendState == TGSendStateFailed || [m[@"failed"] boolValue],
			sendState == TGSendStateSending || [m[@"sending"] boolValue],
			messageId, [[TGMessageStore shared] lastReadInChat:self.chatId thread:self.threadId outbox:YES],
			self.chatId == [[TGMessageStore shared] savedMessagesChatId]);
}

- (UIImage *)ticksForMessage:(NSDictionary *)m white:(BOOL)white {
	TGTheme *theme = [TGTheme shared];
	switch ([self tickKindForMessage:m]) {
		case TGTickKindFailed:
			return [TGIcons glyphNamed:@"error"
							   colour:(white ? [theme onMediaColour] : [theme destructiveColour])
								 side:TGMetricTicksHeight];
		// Until Telegram has the message there is nothing to tick: their
		// clients put a clock in the same place, on notes and voice alike.
		case TGTickKindSending:
			return [TGIcons clockTicksWhite:white];
		case TGTickKindRead:
			return white ? [TGIcons ticksWhite:YES] : [TGIcons ticksColour:[theme ticksColour] read:YES];
		case TGTickKindSent:
		default:
			return white ? [TGIcons ticksWhite:NO] : [TGIcons ticksColour:[theme ticksColour] read:NO];
	}
}

- (void)configureCustomEmojiInCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout {
	if (cell.body.hidden || !cell.body.attributedText.length) {
		[cell stopCustomEmojiAnimations];
		[cell hideStaticCustomEmojiViewsFromIndex:0];
		return;
	}

	NSArray *emojiRects = layout.customEmojiRects;
	if (!emojiRects && [cell.body isKindOfClass:TGRenderedLabel.class]) {
		emojiRects = TGTextRenderCachedEmojiRects(((TGRenderedLabel *)cell.body).renderKey);
		if (emojiRects)
			layout.customEmojiRects = emojiRects;
	}
	if (!emojiRects) {
		emojiRects = TGCustomEmojiRectsInText(cell.body.attributedText, layout.bodyFrame.size.width);
		layout.customEmojiRects = emojiRects ?: @[];
	}
	if (!emojiRects.count) {
		[cell stopCustomEmojiAnimations];
		[cell hideStaticCustomEmojiViewsFromIndex:0];
		return;
	}

	// Still emoji draw on every OS; only the animations obey the budget.
	BOOL animatedAllowed = [TGCapabilities canPlayAnimatedStickers];
	if (animatedAllowed) {
		TGStickerBudget budget = TGStickerBudgetForMemory([TGCapabilities memoryMB]);
		animatedAllowed = budget.frameCap > 0;
	}

	// On single-core hardware the decode must not contend with the drag.
	BOOL scrollSettled = [TGDevice tier] != TGDeviceTierVintage ||
			!(self.table.isDragging || self.table.isDecelerating);

	NSUInteger lottieCount = 0;
	NSUInteger staticCount = 0;
	NSUInteger animationCap = TGCustomEmojiAnimationCap([TGDevice tier]);

	// Every emoji is drawn; the cap is on how many of them animate. Applied
	// to the loop itself it left the fourth emoji onward as blank space on
	// iOS 6, where no fallback glyph sits underneath. Telegram allows 100
	// entities a message, so the still pictures need no cap of their own.
	for (NSUInteger i = 0; i < emojiRects.count; i++) {
		NSDictionary *entry = emojiRects[i];
		int64_t emojiId = [entry[@"id"] longLongValue];
		NSValue *rectVal = entry[@"rect"];
		if (![rectVal isKindOfClass:NSValue.class])
			continue;
		CGRect rect = CGRectZero;
		[rectVal getValue:&rect];
		if (CGRectIsEmpty(rect))
			continue;

		NSDictionary *anim = animatedAllowed && lottieCount < animationCap
				? [[TGCustomEmojiStore shared] animationForId:emojiId] : nil;
		NSNumber *fileId = anim[@"fileId"];
		BOOL hasAnimation = [fileId isKindOfClass:NSNumber.class] && fileId.longLongValue > 0;
		NSString *animPath = hasAnimation ? self.lottiePaths[fileId] : nil;
		TGCustomEmojiShow show = TGCustomEmojiChoose(animatedAllowed, lottieCount,
				animationCap, hasAnimation, animPath.length > 0,
				animPath.length && [self.playedAnimations containsObject:animPath]);
		BOOL animated = NO;
		if (show == TGCustomEmojiShowStillAndFetch &&
				![self.imagesRequested containsObject:fileId]) {
			[self.imagesRequested addObject:fileId];
			__weak typeof(self) weakSelf = self;
			[[TGMessageStore shared] downloadFile:fileId.integerValue
									   priority:TGDownloadPriorityOnScreen
									completion:^(NSString *path) {
				TGChatViewController *me = weakSelf;
				if (!me) return;
				if (path) me.lottiePaths[fileId] = path;
				[me.imagesRequested removeObject:fileId];
				[me reloadTableDebounced];
			}];
		} else if (show == TGCustomEmojiShowAnimation) {
			TGLottieView *view = [cell customEmojiViewAtIndex:lottieCount];
			view.frame = rect;
			__weak typeof(self) weakSelf = self;
			view.onStickerReady = ^{ [weakSelf reloadTableDebounced]; };
			animated = [view loadStickerFile:animPath];
			view.hidden = !animated;
			if (animated) {
				lottieCount++;
				[self playOnce:view path:animPath settled:scrollSettled];
			}
		}
		if (animated)
			continue;

		if (TGCustomEmojiInlineSupported()) {
			// Still WebP or animation still resolving: the inline attachment
			// glyph underneath already shows the picture.
			continue;
		}
		// iOS 6 draws no inline attachment: the still picture sits over the
		// hidden fallback characters instead, from the same rects.
		UIImageView *view = [cell staticCustomEmojiViewAtIndex:staticCount];
		view.frame = rect;
		view.image = [[TGCustomEmojiStore shared] imageForId:emojiId side:rect.size.width];
		view.hidden = view.image == nil;
		if (view.image)
			staticCount++;
	}

	[cell hideCustomEmojiViewsFromIndex:lottieCount];
	[cell hideStaticCustomEmojiViewsFromIndex:staticCount];
}

/// Settings > Power Saving > Loop Animated Stickers, as in the official
/// client: on, an animation loops; off, each file runs one loop per visit to
/// the chat, stickers and custom emoji alike, and then rests.
- (void)playOnce:(TGLottieView *)view path:(NSString *)path settled:(BOOL)settled {
	if ([TGCapabilities animatedStickersWanted]) {
		if (settled)
			[view play];
		return;
	}
	if ([self.playedAnimations containsObject:path]) {
		[view stop];
		return;
	}
	if (!settled)
		return;
	__weak typeof(self) weakSelf = self;
	view.onPlayedOnce = ^{
		[weakSelf.playedAnimations addObject:path];
		[weakSelf reloadTableDebounced];
	};
	[view playOnce];
}

- (void)tableView:(UITableView *)tableView didEndDisplayingCell:(UITableViewCell *)tableCell forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (![tableCell isKindOfClass:TGBubbleCell.class]) return;
	TGBubbleCell *cell = (TGBubbleCell *)tableCell;
	[cell stopLoopingVideo];
	[cell stopCustomEmojiAnimations];
}

#pragma mark - runs

static BOOL TGSameRun(NSDictionary *a, NSDictionary *b) {
	if (!a || !b)
		return NO;
	if ([a[@"service"] boolValue] || [b[@"service"] boolValue])
		return NO;
	if ([a[@"outgoing"] boolValue] != [b[@"outgoing"] boolValue])
		return NO;
	if ([a[@"senderId"] longLongValue] != [b[@"senderId"] longLongValue])
		return NO;
	return fabs([a[@"date"] doubleValue] - [b[@"date"] doubleValue]) < 300;
}

- (BOOL)runStartsAtRow:(NSInteger)row {
	if (row <= 0 || row >= (NSInteger)self.messages.count)
		return YES;
	return !TGSameRun(self.messages[row - 1], self.messages[row]);
}

- (BOOL)runEndsAtRow:(NSInteger)row {
	if (row < 0 || row + 1 >= (NSInteger)self.messages.count)
		return YES;
	return !TGSameRun(self.messages[row], self.messages[row + 1]);
}

- (CGFloat)runShiftAtRow:(NSInteger)row layout:(TGMessageLayout *)layout {
	if (layout.isService || fabs(layout.bubbleFrame.origin.y - TGMetricBubbleRowInset) > TGMetricEpsilon)
		return TGMetricZero;
	return ([self runStartsAtRow:row] ? TGMetricBubbleRunGapStart : TGMetricBubbleRunGapInner) - TGMetricBubbleRowInset;
}

- (CGFloat)runHeightChangeAtRow:(NSInteger)row layout:(TGMessageLayout *)layout {
	if (layout.isService || fabs(layout.bubbleFrame.origin.y - TGMetricBubbleRowInset) > TGMetricEpsilon)
		return TGMetricZero;
	CGFloat above = [self runStartsAtRow:row] ? TGMetricBubbleRunGapStart : TGMetricBubbleRunGapInner;
	CGFloat below = [self runEndsAtRow:row] ? TGMetricBubbleRunGapStart : TGMetricBubbleRunGapInner;
	return (above - TGMetricBubbleRowInset) + (below - TGMetricBubbleRowInset);
}

static const CGFloat kTailCurveSpan   = 12.0f;
static const CGFloat kTailCurveAnchor = 5.0f;
static const CGFloat kTailCurveLift   = 2.0f;
static const CGFloat kTailCurveWaist  = 6.0f;
static const CGFloat kTailCurveInBow  = 2.4f;
static const CGFloat kTailCurveOutBow = 3.6f;

static UIBezierPath *TGBubbleUnifiedPath(CGSize size, CGFloat tl, CGFloat tr, CGFloat br, CGFloat bl, BOOL hasTail, BOOL mine) {
	CGFloat cap = TGHalf(MIN(size.width, size.height));
	tl = MIN(tl, cap); tr = MIN(tr, cap); br = MIN(br, cap); bl = MIN(bl, cap);
	CGFloat w = size.width, h = size.height;
	CGFloat tw = kTailWidth;

	UIBezierPath *path = [UIBezierPath bezierPath];
	if (!hasTail) {
		[path moveToPoint:CGPointMake(tl, 0)];
		[path addLineToPoint:CGPointMake(w - tr, 0)];
		[path addArcWithCenter:CGPointMake(w - tr, tr) radius:tr startAngle:-M_PI_2 endAngle:0 clockwise:YES];
		[path addLineToPoint:CGPointMake(w, h - br)];
		[path addArcWithCenter:CGPointMake(w - br, h - br) radius:br startAngle:0 endAngle:M_PI_2 clockwise:YES];
		[path addLineToPoint:CGPointMake(bl, h)];
		[path addArcWithCenter:CGPointMake(bl, h - bl) radius:bl startAngle:M_PI_2 endAngle:M_PI clockwise:YES];
		[path addLineToPoint:CGPointMake(0, tl)];
		[path addArcWithCenter:CGPointMake(tl, tl) radius:tl startAngle:M_PI endAngle:M_PI * 1.5 clockwise:YES];
		[path closePath];
		return path;
	}

	if (!mine) {
		CGFloat W = w + tw;
		[path moveToPoint:CGPointMake(tw + tl, 0)];
		[path addLineToPoint:CGPointMake(W - tr, 0)];
		[path addArcWithCenter:CGPointMake(W - tr, tr) radius:tr startAngle:-M_PI_2 endAngle:0 clockwise:YES];
		[path addLineToPoint:CGPointMake(W, h - br)];
		[path addArcWithCenter:CGPointMake(W - br, h - br) radius:br startAngle:0 endAngle:M_PI_2 clockwise:YES];
		[path addLineToPoint:CGPointMake(tw + kTailCurveSpan, h)];

		[path addCurveToPoint:CGPointMake(TGMetricZero, h)
				controlPoint1:CGPointMake(tw + kTailCurveAnchor, h)
				controlPoint2:CGPointMake(tw - kTailCurveOutBow, h - kTailCurveLift)];
		[path addCurveToPoint:CGPointMake(tw, h - kTailHeight)
				controlPoint1:CGPointMake(tw - kTailCurveInBow, h - kTailCurveWaist)
				controlPoint2:CGPointMake(tw, h - kTailHeight)];

		[path addLineToPoint:CGPointMake(tw, tl)];
		[path addArcWithCenter:CGPointMake(tw + tl, tl) radius:tl startAngle:M_PI endAngle:M_PI * 1.5 clockwise:YES];
		[path closePath];
	} else {
		[path moveToPoint:CGPointMake(tl, 0)];
		[path addLineToPoint:CGPointMake(w - tr, 0)];
		[path addArcWithCenter:CGPointMake(w - tr, tr) radius:tr startAngle:-M_PI_2 endAngle:0 clockwise:YES];
		[path addLineToPoint:CGPointMake(w, h - kTailHeight)];

		[path addCurveToPoint:CGPointMake(w + tw, h)
				controlPoint1:CGPointMake(w, h - kTailCurveWaist)
				controlPoint2:CGPointMake(w + kTailCurveOutBow, h - kTailCurveLift)];
		[path addCurveToPoint:CGPointMake(w - kTailCurveSpan, h)
				controlPoint1:CGPointMake(w, h)
				controlPoint2:CGPointMake(w - kTailCurveAnchor, h)];

		[path addLineToPoint:CGPointMake(bl, h)];
		[path addArcWithCenter:CGPointMake(bl, h - bl) radius:bl startAngle:M_PI_2 endAngle:M_PI clockwise:YES];
		[path addLineToPoint:CGPointMake(0, tl)];
		[path addArcWithCenter:CGPointMake(tl, tl) radius:tl startAngle:M_PI endAngle:M_PI * 1.5 clockwise:YES];
		[path closePath];
	}
	return path;
}

/// Room the gradient keeps between the caps. The middle is scaled, not
/// tiled, so the gradient runs top to bottom of any bubble without a seam.
static const CGFloat kBubbleBackMiddle = 24.0f;

static UIImage *sBubbleCache[8];
static __weak TGTheme *sCachedTheme = nil;
static CGFloat sCachedRadius = -1;

void TGBubbleFlushCache(void) {
	for (int i = 0; i < 8; i++)
		sBubbleCache[i] = nil;
	sCachedTheme = nil;
	sCachedRadius = -1;
}

/// Every bubble background there is - mine or theirs, first of a run or not,
/// tailed or not - is one of eight pictures, drawn once.
UIImage *TGBubbleBackImage(TGTheme *theme, BOOL mine, BOOL first, BOOL last) {
	CGFloat radius = [theme bubbleCornerRadius];
	if (sCachedTheme != theme || sCachedRadius != radius) {
		for (int i = 0; i < 8; i++)
			sBubbleCache[i] = nil;
		sCachedTheme = theme;
		sCachedRadius = radius;
	}
	unsigned slot = (mine ? 1u : 0u) | (first ? 2u : 0u) | (last ? 4u : 0u);
	if (sBubbleCache[slot])
		return sBubbleCache[slot];

	TGCornerRadii corners = TGCornersOfBubble(radius, [theme bubbleJoinedCornerRadius],
			mine, first, last);
	CGFloat tl = corners.topLeft, tr = corners.topRight;
	CGFloat br = corners.bottomRight, bl = corners.bottomLeft;
	CGFloat tw = last ? kTailWidth : 0;
	// Caps hold every curve; what is left between them is straight edge and
	// gradient, which is all a stretch may touch.
	CGFloat left = mine ? MAX(tl, bl) : tw + MAX(tl, last ? kTailCurveSpan : bl);
	CGFloat right = mine ? tw + MAX(tr, last ? kTailCurveSpan : br) : MAX(tr, br);
	CGFloat top = MAX(tl, tr);
	CGFloat bottom = MAX(MAX(bl, br), last ? kTailHeight : 0);
	CGSize ref = CGSizeMake(left + 1 + right, top + kBubbleBackMiddle + bottom);

	UIBezierPath *path = TGBubbleUnifiedPath(CGSizeMake(ref.width - tw, ref.height),
			tl, tr, br, bl, last, mine);
	NSArray *colours = mine ? [theme skeuoBubbleMineGradientColours]
							: [theme skeuoBubbleTheirsGradientColours];
	UIColor *edge = mine ? [theme skeuoBubbleMineBorderColour] : [theme skeuoBubbleTheirsBorderColour];

	UIGraphicsBeginImageContextWithOptions(ref, NO, 0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	[path addClip];
	CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
	CGGradientRef gradient = CGGradientCreateWithColors(space, (__bridge CFArrayRef)colours, NULL);
	CGContextDrawLinearGradient(ctx, gradient, CGPointZero, CGPointMake(0, ref.height), 0);
	CGGradientRelease(gradient);
	CGColorSpaceRelease(space);
	// Stroked inside the clip, so only the inner half of the line shows -
	// exactly what the masked 1 pt shape layer drew.
	[edge setStroke];
	path.lineWidth = 1.0f;
	[path stroke];
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();

	sBubbleCache[slot] = [image resizableImageWithCapInsets:UIEdgeInsetsMake(top, left, bottom, right)
										resizingMode:UIImageResizingModeStretch];
	return sBubbleCache[slot];
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)tableCell forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (![tableCell isKindOfClass:TGBubbleCell.class] || indexPath.row >= (NSInteger)self.messages.count)
		return;
	TGBubbleCell *cell = (TGBubbleCell *)tableCell;

	NSDictionary *m = self.messages[indexPath.row];
	[self noteUnreadMarksOfMessage:m];
	TGMessageLayout *layout = [self layoutForMessage:m atRow:indexPath.row];
	[self prefetchBodyTextsAroundRow:indexPath.row];
	[self startGifIfWantedIn:cell message:m layout:layout];
	NSInteger row = indexPath.row;
	BOOL first = [self runStartsAtRow:row];
	BOOL last = [self runEndsAtRow:row];

	CGFloat shift = [self runShiftAtRow:row layout:layout];
	if (shift != 0) {
		CGRect b = cell.bubble.frame;
		b.origin.y = layout.bubbleFrame.origin.y + shift;
		cell.bubble.frame = b;
		if (!cell.senderAvatar.hidden) {
			CGRect a = cell.senderAvatar.frame;
			a.origin.y = layout.senderAvatarFrame.origin.y + shift;
			cell.senderAvatar.frame = a;
		}
		if (self.isEditingMessages && !cell.checkbox.hidden) {
			CGRect c = cell.checkbox.frame;
			c.origin.y = CGRectGetMidY(b) - TGHalf(c.size.height);
			cell.checkbox.frame = c;
		}
	}

	if (!last && !cell.senderAvatar.hidden)
		cell.senderAvatar.hidden = YES;

	TGTheme *theme = [TGTheme shared];
	UIColor *fill = cell.bubble.backgroundColor;
	BOOL plain = !fill || CGColorGetAlpha(fill.CGColor) < TGAlphaEpsilon;
	if (plain || layout.isService || layout.isSticker || layout.isRound || layout.isPlateCard) {
		[cell settleHiddenViews];
		return;
	}

	BOOL mine = [m[@"outgoing"] boolValue];
	CGSize size = cell.bubble.bounds.size;
	CGRect backFrame = cell.bubble.bounds;
	if (last) {
		backFrame = mine ? CGRectMake(0, 0, size.width + kTailWidth, size.height)
						 : CGRectMake(-kTailWidth, 0, size.width + kTailWidth, size.height);
	}

	cell.bubble.clipsToBounds = NO;
	cell.bubble.layer.cornerRadius = TGMetricCornerNone;
	cell.bubble.layer.borderWidth = 0;
	cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
	cell.bubble.backgroundColor = [UIColor clearColor];
	cell.bubbleBack.image = TGBubbleBackImage(theme, mine, first, last);
	cell.bubbleBack.frame = backFrame;
	cell.bubbleBack.hidden = NO;

	[cell settleHiddenViews];
}

/// A part of the chips that comes back from message to message, drawn once for
/// the palette in force.
static UIImage *TGChipPart(NSString *name, CGSize (^size)(void), void (^draw)(CGRect box)) {
	static NSMutableDictionary *parts;   // ponytail: two plates and a glyph per kind of reaction
	static NSUInteger version;
	NSUInteger palette = [TGTheme shared].paletteVersion;
	if (!parts || version != palette)
		parts = [NSMutableDictionary dictionary];
	version = palette;
	UIImage *part = parts[name];
	if (!part) {
		CGRect box = { CGPointZero, size() };
		UIGraphicsBeginImageContextWithOptions(box.size, NO, 0);
		draw(box);
		part = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		if (part)
			parts[name] = part;
	}
	return part;
}

/// The plate and its rim as a layer drew them: the border inside the bounds,
/// the corners a half circle. Stretched along the pill.
static UIImage *TGChipPlate(BOOL chosen) {
	CGFloat cap = TGCornerCapsule(TGMetricReactionChipHeight);
	return [TGChipPart(chosen ? @"chosen" : @"plain", ^{
		return CGSizeMake(TGDoubled(cap) + 1, TGMetricReactionChipHeight);
	}, ^(CGRect box) {
		TGTheme *theme = [TGTheme shared];
		CGFloat rim = TGMetricBorderWidth;
		UIBezierPath *plate = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(box, TGHalf(rim), TGHalf(rim))
				cornerRadius:TGCornerCapsule(TGMetricReactionChipHeight - rim)];
		[(chosen ? [theme reactionChipMineColour] : [theme reactionChipColour]) setFill];
		[plate fill];
		plate.lineWidth = rim;
		[(chosen ? [theme reactionChipMineBorderColour] : [theme reactionChipBorderColour]) setStroke];
		[plate stroke];
	}) resizableImageWithCapInsets:UIEdgeInsetsMake(0, cap, 0, cap)];
}

/// The heart or star before a chip's count. In one string with the count it went
/// through the fallback fonts anew for every number.
static UIImage *TGChipMark(NSString *glyph, UIFont *font) {
	return TGChipPart([NSString stringWithFormat:@"%@ %.1f", glyph, font.pointSize], ^{
		return CGSizeMake(ceilf([glyph sizeWithFont:font].width), font.lineHeight);
	}, ^(CGRect box) {
		[[[TGTheme shared] primaryTextColour] setFill];
		[glyph drawAtPoint:box.origin withFont:font];
	});
}

/// The chips under a bubble. One group per pill; a group with exactly one
/// named reactor carries that person's small round picture before the glyph,
/// and every other group says the emoji and the count. Pills sit side by side
/// and stop at the bubble's edge, which is one line in every chat Telegram
/// draws this way.
- (void)configureReactionChipsForCell:(TGBubbleCell *)cell
							  message:(NSDictionary *)m
							   layout:(TGMessageLayout *)layout {
	NSArray *groups = m[@"reactionGroups"];
	UIView *holder = [cell.contentView viewWithTag:0x9005];
	if (![groups isKindOfClass:NSArray.class] || !groups.count){
		holder.hidden = YES;
		return;
	}

	if (!holder){
		holder = [[UIView alloc] initWithFrame:CGRectZero];
		holder.tag = 0x9005;
		holder.backgroundColor = [UIColor clearColor];
		holder.userInteractionEnabled = YES;
		[holder addGestureRecognizer:[[UITapGestureRecognizer alloc]
				initWithTarget:self action:@selector(reactionChipTapped:)]];
		[cell.contentView addSubview:holder];
	}
	holder.hidden = NO;
	// A row scrolled back into view, or redrawn for a picture elsewhere in
	// it, usually has the chips it shows. Kept only while every picture in
	// them was there when they were drawn.
	TGTheme *theme = [TGTheme shared];
	NSArray *shown = objc_getAssociatedObject(holder, &kTGReactionChipsShownKey);
	// Use isEqual: (value comparison) not == (pointer): after any reloadData
	// the array object is new even when reactions did not change, so the
	// pointer check always missed and rebaked every chip row. At @durov's
	// view/reaction update rate that was the main cause of main-thread spikes.
	if ([shown.firstObject isEqual:groups] &&
			[shown.lastObject isEqual:@(theme.paletteVersion)] &&
			CGRectEqualToRect(holder.frame, layout.reactionChipsFrame))
		return;
	objc_setAssociatedObject(holder, &kTGReactionChipsShownKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	holder.frame = layout.reactionChipsFrame;
	BOOL complete = YES;

	// The whole row of chips is one picture on one layer: as views, a
	// holder, a view, a label and a picture per chip were 7-10 of a text
	// row's ~20 layers, and backboardd composites every layer every frame.
	CGSize size = holder.bounds.size;
	if (size.width <= 0 || size.height <= 0) {
		holder.layer.contents = nil;
		return;
	}
	UIFont *font = TGFontCaption();
	UIColor *textColour = [theme primaryTextColour];
	NSMutableArray *chips = [NSMutableArray array];
	UIGraphicsBeginImageContextWithOptions(size, NO, 0);
	CGFloat maxW = size.width;
	CGFloat x = TGMetricZero;
	for (NSDictionary *group in groups){
		NSString *emoji = group[@"emoji"];
		int64_t customEmojiId = [group[@"customEmojiId"] longLongValue];
		NSInteger count = [group[@"count"] integerValue];
		int64_t userId = [group[@"userId"] longLongValue];
		BOOL single = (count == 1 && userId > 0);

		BOOL isCustom = (customEmojiId != 0);
		CGFloat emojiSide = TGMetricReactionChipAvatar;
		UIImage *customEmojiImg = isCustom
				? [[TGCustomEmojiStore shared] imageForId:customEmojiId side:emojiSide] : nil;
		if (isCustom && !customEmojiImg)
			complete = NO;

		NSString *text = nil;
		UIImage *mark = nil;
		CGFloat chipW = TGMetricZero;

		// A Saved Messages tag counts nothing; its label, if any, takes the
		// count's place (official ReactionButtonComponent isTag).
		NSString *tagLabel = [group[@"tag"] boolValue]
				? ([group[@"tagLabel"] isKindOfClass:NSString.class] ? group[@"tagLabel"] : @"")
				: nil;
		NSString *countText = tagLabel ?: [NSString stringWithFormat:@"%ld", (long)count];
		if (customEmojiImg) {
			text = single ? @"" : countText;
			chipW = TGDoubled(TGMetricReactionChipInset) + emojiSide;
			if (single)
				chipW += TGMetricReactionChipAvatar + TGMetricReactionChipGap;
			if (text.length)
				chipW += TGMetricReactionChipGap + TGTextSize(text, font, 0).width;
		} else {
			mark = TGChipMark(emoji.length ? emoji : @"\u2605", font);
			text = (single || (tagLabel && !tagLabel.length)) ? @"" : [@" " stringByAppendingString:countText];
			chipW = mark.size.width + (text.length ? TGTextSize(text, font, 0).width : TGMetricTextPadH) +
					TGDoubled(TGMetricReactionChipInset);
			if (single)
				chipW += TGMetricReactionChipAvatar + TGMetricReactionChipGap;
		}

		chipW = MIN(chipW, maxW);
		if (x > TGMetricZero && x + chipW > maxW)
			break;

		BOOL chosen = [group[@"chosen"] boolValue];
		CGRect chip = CGRectMake(x, TGMetricZero, chipW, TGMetricReactionChipHeight);
		[TGChipPlate(chosen) drawInRect:chip];

		CGFloat textX = chip.origin.x + TGMetricReactionChipInset;
		if (single){
			UIImage *avatar = [self avatarForUser:userId name:group[@"name"]];
			if (!self.senderAvatars[@(userId)])
				complete = NO;
			CGFloat side = TGMetricReactionChipAvatar;
			[[TGIcons roundedImage:avatar size:CGSizeMake(side, side) radius:TGCornerCapsule(side)
					corners:UIRectCornerAllCorners]
					drawInRect:CGRectMake(textX, TGCenteredOrigin(TGMetricReactionChipHeight, side), side, side)];
			textX += side + TGMetricReactionChipGap;
		}

		if (customEmojiImg) {
			CGSize fit = customEmojiImg.size;
			CGFloat k = (fit.width > 0 && fit.height > 0) ? MIN(emojiSide / fit.width, emojiSide / fit.height) : 1;
			CGSize drawn = CGSizeMake(fit.width * k, fit.height * k);
			[customEmojiImg drawInRect:CGRectMake(textX + TGHalf(emojiSide - drawn.width),
					TGCenteredOrigin(TGMetricReactionChipHeight, drawn.height), drawn.width, drawn.height)];
			textX += emojiSide;
			if (text.length)
				textX += TGMetricReactionChipGap;
		}

		if (mark) {
			[mark drawAtPoint:CGPointMake(textX, TGCenteredOrigin(TGMetricReactionChipHeight, font.lineHeight))];
			textX += mark.size.width;
		}

		if (text.length) {
			[textColour setFill];
			CGFloat room = CGRectGetMaxX(chip) - TGMetricReactionChipInset - textX;
			[text drawInRect:CGRectMake(textX, TGCenteredOrigin(TGMetricReactionChipHeight, font.lineHeight),
					room, font.lineHeight)
					withFont:font lineBreakMode:NSLineBreakByTruncatingTail];
		}

		[chips addObject:@{
			@"frame"         : [NSValue valueWithCGRect:chip],
			@"message"       : m,
			@"emoji"         : emoji ?: @"",
			@"customEmojiId" : group[@"customEmojiId"] ?: @(0),
		}];
		x += chipW + TGMetricReactionChipGap;
	}
	UIImage *picture = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	// The frame spans the widest bubble and the chips are drawn from its left
	// edge; under an own message they belong at the right edge, under the
	// bubble, so only the drawn part is kept and pinned right.
	CGFloat shift = TGReactionChipsShift(layout.mine, x - TGMetricReactionChipGap, maxW);
	holder.layer.contentsScale = picture.scale;
	holder.layer.contentsGravity = shift > TGMetricZero ? kCAGravityRight : kCAGravityResize;
	if (shift > TGMetricZero) {
		CGImageRef used = CGImageCreateWithImageInRect(picture.CGImage, CGRectMake(0, 0,
				ceil((maxW - shift) * picture.scale), CGImageGetHeight(picture.CGImage)));
		holder.layer.contents = (__bridge id)used;
		CGImageRelease(used);
		for (NSUInteger i = 0; i < chips.count; i++) {
			NSMutableDictionary *chip = [chips[i] mutableCopy];
			chip[@"frame"] = [NSValue valueWithCGRect:
					CGRectOffset([chip[@"frame"] CGRectValue], shift, TGMetricZero)];
			chips[i] = chip;
		}
	} else {
		holder.layer.contents = (__bridge id)picture.CGImage;
	}
	objc_setAssociatedObject(holder, &kTGReactionChipInfoKey, chips, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
	if (complete)
		objc_setAssociatedObject(holder, &kTGReactionChipsShownKey,
				@[ groups, @(theme.paletteVersion) ], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)reactionChipTapped:(UITapGestureRecognizer *)tap {
	NSArray *chips = objc_getAssociatedObject(tap.view, &kTGReactionChipInfoKey);
	CGPoint point = [tap locationInView:tap.view];
	NSDictionary *info = nil;
	for (NSDictionary *chip in chips)
		if (CGRectContainsPoint([chip[@"frame"] CGRectValue], point)) {
			info = chip;
			break;
		}
	if (!info)
		return;
	// Where Telegram keeps who reacted to itself (a channel), a chip is the
	// reaction, as official's: a tap puts it on or takes it off.
	NSDictionary *message = info[@"message"];
	if ([message[@"reactorsHidden"] boolValue] && [info[@"emoji"] length]){
		[[TGMessageStore shared] reactTo:[message[@"id"] longLongValue] inChat:self.chatId
								   emoji:info[@"emoji"]];
		return;
	}
	// The star chip adds one more Star, as official's; the bar gives a few
	// seconds to take it back.
	if (![info[@"emoji"] length] && ![info[@"customEmojiId"] longLongValue]) {
		[self sendStarToMessage:[message[@"id"] longLongValue]];
		return;
	}
	[self showReactorsOfMessage:message
						  emoji:info[@"emoji"]
				  customEmojiId:[info[@"customEmojiId"] longLongValue]];
}

#pragma mark - body text pictures (iOS 6)

/// Everything the body's picture depends on: a message edited, resized,
/// recoloured by the theme or revealed is another picture.
- (NSString *)bodyRenderKeyFor:(NSDictionary *)m layout:(TGMessageLayout *)layout
						  mine:(BOOL)mine revealed:(BOOL)revealed {
	NSString *text = m[@"text"];
	CGSize size = layout.bodyFrame.size;
	return [NSString stringWithFormat:@"%@|%d|%d|%.0fx%.0f|%lu|%lu|%lu|%.1f|%lu",
			m[@"id"], mine, revealed, size.width, size.height,
			(unsigned long)text.hash, (unsigned long)text.length, (unsigned long)[m[@"entities"] count],
			[TGTheme shared].messageFontSize, (unsigned long)[TGTheme shared].paletteVersion];
}

/// The rows a scroll is about to show get their body pictures drawn on the
/// render queue now, while the main thread waits on the render server, so
/// their cells only hand a finished picture to a layer. Only rows whose
/// layout is known: reloadData has measured every row already.
- (void)prefetchBodyTextsAroundRow:(NSInteger)row {
	if (![TGRenderedLabel wanted])
		return;
	NSArray *messages = self.messages;
	TGTheme *theme = [TGTheme shared];
	CGFloat scale = [UIScreen mainScreen].scale;
	UIFont *font = TGFontAtSize(theme.messageFontSize);
	for (NSInteger offset = -TGBodyPrefetchRows(); offset <= TGBodyPrefetchRows(); offset++) {
		NSInteger r = row + offset;
		if (offset == 0 || r < 0 || r >= (NSInteger)messages.count)
			continue;
		NSDictionary *m = messages[(NSUInteger)r];
		int64_t rawId = TGMsgId(m);
		NSNumber *msgId = rawId ? @(rawId) : nil;
		TGMessageLayout *layout = msgId ? self.layoutCache[msgId] : nil;
		NSString *text = TGMsgText(m);
		if (layout.isService && !layout.isUnreadSeparator) {
			[TGMessageServiceCell prefetchLayout:layout theme:theme];
			continue;
		}
		if (!layout || layout.isService || layout.isVoice || layout.isSticker ||
				layout.bodySize.height <= 0 || ![text isKindOfClass:NSString.class] || !text.length)
			continue;
		BOOL mine = TGMsgOutgoing(m);
		BOOL revealed = [self.revealedSpoilers containsObject:msgId];
		NSString *renderKey = [self bodyRenderKeyFor:m layout:layout mine:mine revealed:revealed];
		// Check the cache directly instead of a one-way flag on layout: if
		// TGTextEvict() evicted this post while scrolling elsewhere, it must
		// be re-prefetched before it comes back on screen.
		if (TGTextRenderCached(renderKey) != NULL)
			continue;
		UIColor *colour = mine ? [theme bubbleMineTextColour] : [theme bubbleTheirsTextColour];
		NSArray *entities = [m[@"entities"] isKindOfClass:NSArray.class] ? m[@"entities"] : nil;
		NSAttributedString *built = !revealed && [layout.attributedBodyColour isEqual:colour]
				? layout.attributedBody : nil;
		TGTextRenderPrefetch(renderKey,
				layout.bodyFrame.size, scale, ^NSAttributedString *{
			if (built)
				return built;
			if (entities.count)
				return TGAttributedMessageTextRevealing(text, entities, font, colour, revealed);
			// As TGSetBodyText puts it on the label: emoji in their own face.
			NSMutableAttributedString *plain = [TGEmojiAttributedText(text, font) mutableCopy]
					?: [[NSMutableAttributedString alloc] initWithString:text
							attributes:@{ NSFontAttributeName : font }];
			[plain addAttribute:NSForegroundColorAttributeName value:colour range:NSMakeRange(0, plain.length)];
			return plain;
		});
	}
}

- (void)openStory:(int32_t)storyId ofChat:(int64_t)chatId {
	TGStoryViewerViewController *viewer = [[TGStoryViewerViewController alloc]
			initWithChatId:chatId title:@"Story" stories:@[@(storyId)] startIndex:0 canManage:NO];
	UINavigationController *nav = [TGPresent presentModal:viewer kind:TGModalBare from:self];
	nav.navigationBar.barStyle = UIBarStyleBlack;
	nav.navigationBar.translucent = YES;
}

- (void)openRepliedStoryOf:(NSDictionary *)m {
	[self openStory:[m[@"replyStoryId"] intValue] ofChat:[m[@"replyStoryChatId"] longLongValue]];
}

@end

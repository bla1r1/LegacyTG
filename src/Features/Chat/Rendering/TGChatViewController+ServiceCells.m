//
// TGChatViewController+ServiceCells.m
// Bubble cell rendering for service messages, polls, documents, contacts, and locations.
//
#import "TGChatViewControllerInternal.h"
#import <QuartzCore/QuartzCore.h>
#import "TGStyle.h"
#import "TGFileRow.h"
#import "TGPollPresentation.h"
#import "TGFaceRow.h"
#import "TGLocalization.h"
#import "TGLiveLocation.h"
#import "TGChecklistPresentation.h"
#import "TGUIFormat.h"
#import "TGStoryStore.h"
#import "TGMediaStore.h"
#import "TGPeerStore.h"
#import "TGStickerStore.h"
#import "TGIcons.h"
#import "UIImage+WebP.h"

/// The card a chat row shows, with the user's emoji status on its title.
/// Layout and cell both call this, so the height always matches what is drawn.
TGMessageCard *TGChatCardForRow(NSDictionary *m, NSString *chatTitle) {
	// The other person a gift or a suggestion names: who sent it, or for
	// your own the one it went to (the chat itself in a private chat).
	BOOL outgoing = [m[@"outgoing"] boolValue];
	NSDictionary *gift = [m[@"gift"] isKindOfClass:NSDictionary.class] ? m[@"gift"]
			: [m[@"upgradedGift"] isKindOfClass:NSDictionary.class] ? m[@"upgradedGift"] : nil;
	int64_t who = gift ? [gift[outgoing ? @"receiverUserId" : @"senderUserId"] longLongValue]
			: (outgoing ? 0 : [m[@"senderId"] longLongValue]);
	NSString *peer = who ? [[TGMessageStore shared] nameForUserId:who] : chatTitle;
	// A story names whoever posted it, a channel as well as a person.
	NSDictionary *story = [m[@"story"] isKindOfClass:NSDictionary.class] ? m[@"story"] : nil;
	int64_t poster = [story[@"posterChatId"] longLongValue];
	if (poster)
		peer = [[TGPeerStore shared] peerForId:poster].title ?: peer;
	NSMutableDictionary *row = [m mutableCopy];
	row[@"peerName"] = peer ?: @"";
	int64_t boosted = [m[@"giveaway"][@"boostedChatId"] longLongValue];
	if (boosted)
		row[@"boostedIsGroup"] = @([[TGPeerStore shared] peerForId:boosted].isGroup);
	TGMessageCard *card = TGMessageCardForRow(row);
	if (card.action == TGMessageCardActionOpenUser && card.actionTargetId != 0) {
		card.titleStatusEmojiId = [[TGMessageStore shared] emojiStatusIdForUser:card.actionTargetId];
	}
	return card;
}

@implementation TGChatViewController (ServiceCells)

- (BOOL)configureServiceCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine indexPath:(NSIndexPath *)indexPath {
	// Invoices, gifts, giveaways, games, shared peers, calls, stories
	if (layout.isCard) {
		TGTheme *theme = [TGTheme shared];
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [theme bubbleMineColour] : [theme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [theme bubbleCornerRadius];
		cell.body.hidden = YES;
		cell.subtitle.hidden = YES;
		cell.picture.hidden = YES;
		cell.disc.hidden = YES;

		if (!cell.cardView)
			cell.cardView = [[TGMessageCardView alloc] initWithFrame:CGRectZero];
		if (cell.cardView.superview != cell.bubble)
			[cell.bubble addSubview:cell.cardView];
		cell.cardView.hidden = NO;
		TGMessageCard *card = TGChatCardForRow(m, self.chatTitle);
		CGFloat width = layout.bubbleFrame.size.width - TGDoubled(kPadH);
		CGFloat senderH = layout.senderName.length ? TGMetricSenderLineHeight : TGMetricZero;
		cell.cardView.frame = CGRectMake(kPadH, kPadV + senderH, width,
				TGMessageCardLayout(card, width).size.height);
		if (card.plate) {
			// Official's service card: the plate's colour, no name, tail or time.
			cell.bubble.backgroundColor = [theme serviceBubbleColour];
			cell.bubble.layer.cornerRadius = TGMetricCornerServiceCard;
			width = layout.bubbleFrame.size.width - TGDoubled(TGMetricServiceCardInset);
			cell.cardView.frame = CGRectMake(TGMetricServiceCardInset, TGMetricServiceCardInset, width,
					TGMessageCardLayout(card, width).size.height);
			cell.sender.hidden = YES;
			cell.senderAvatar.hidden = YES;
			cell.tail.hidden = YES;
			cell.bubbleBack.hidden = YES;
			cell.time.text = @"";
			cell.ticks.hidden = YES;
		}
		int64_t messageId = [m[@"id"] longLongValue];
		__weak typeof(self) weakSelf = self;
		cell.cardView.onAction = ^(TGMessageCard *tapped){
			[weakSelf openCard:tapped ofMessage:messageId];
		};
		cell.cardView.mine = mine;
		if (card.action == TGMessageCardActionOpenStory && card.imageFileId == 0 &&
				card.actionTargetId > 0 && card.actionChatId != 0) {
			static NSCache *storyPhotoCache = nil;
			static dispatch_once_t once;
			dispatch_once(&once, ^{ storyPhotoCache = [[NSCache alloc] init]; });
			NSString *cacheKey = [NSString stringWithFormat:@"%lld:%lld",
					card.actionChatId, card.actionTargetId];
			NSNumber *cached = [storyPhotoCache objectForKey:cacheKey];
			if (cached) {
				if (cached.longLongValue > 0) {
					card.imageFileId = cached.longLongValue;
					card.imageAspect = 0.75f;
				}
			} else {
				__weak TGMessageCardView *weakCardView = cell.cardView;
				[[TGStoryStore shared] story:(int32_t)card.actionTargetId
									fromChat:card.actionChatId
								  completion:^(NSDictionary *story) {
					// TGStoryFlatten: the photo, or a video's thumbnail.
					int64_t photoId = [story[@"thumbPhotoId"] longLongValue];
					if (photoId <= 0)
						photoId = [story[@"photoId"] longLongValue];
					[storyPhotoCache setObject:@(photoId) forKey:cacheKey];
					if (photoId > 0 && weakCardView) {
						card.imageFileId = photoId;
						card.imageAspect = 0.75f;
						[weakCardView showCard:card];
					}
				}];
			}
		}
		[cell.cardView showCard:card];
		if (card.plate)
			return YES;

		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [theme timeMineColour] : [theme timeColour];
		TGPlaceStamp(cell, layout.bubbleFrame, layout.timeWidth, mine);
		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			TGPlaceTicks(cell, layout.bubbleFrame);
		}
		return YES;
	}

	// Checklists
	if (layout.isChecklist) {
		TGTheme *checklistTheme = [TGTheme shared];
		NSDictionary *checklist = [m[@"checklist"] isKindOfClass:NSDictionary.class]
				? m[@"checklist"] : @{};
		NSString *title = [checklist[@"title"] isKindOfClass:NSString.class]
				? checklist[@"title"] : @"Checklist";
		NSArray *tasks = [checklist[@"tasks"] isKindOfClass:NSArray.class]
				? checklist[@"tasks"] : @[];
		BOOL canToggle = TGChecklistCanToggle(checklist);
		int64_t msgId = [m[@"id"] longLongValue];

		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [checklistTheme bubbleMineColour] : [checklistTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [checklistTheme bubbleCornerRadius];

		CGFloat contentW = layout.bubbleFrame.size.width - TGDoubled(kPadH);
		CGFloat textW = contentW - kChecklistTextColumn;
		CGSize titleSize = TGTextSize(title, TGFontBodyStrong(), contentW);

		cell.body.hidden = NO;
		cell.body.numberOfLines = 0;
		cell.body.font = TGFontBodyStrong();
		cell.body.textColor = [checklistTheme primaryTextColour];
		NSArray *titleEntities = [checklist[@"titleEntities"] isKindOfClass:NSArray.class] ? checklist[@"titleEntities"] : nil;
		if (titleEntities.count) {
			cell.body.attributedText = TGAttributedMessageText(title, titleEntities, cell.body.font, cell.body.textColor);
		} else {
			cell.body.text = title;
		}
		CGFloat y = kPadV + (layout.senderName.length ? TGMetricSenderLineHeight : TGMetricZero);
		cell.body.frame = CGRectMake(kPadH, y, contentW, titleSize.height);
		y += titleSize.height;
		if (tasks.count)
			y += kChecklistTitleGap;

		cell.subtitle.hidden = YES;
		cell.subtitle.text = @"";

		NSUInteger revision = 5381;
		revision = revision * 33 + title.length;
		revision = revision * 33 + tasks.count;
		revision = revision * 33 + (canToggle ? 1 : 0);
		for (id raw in tasks) {
			NSDictionary *task = [raw isKindOfClass:NSDictionary.class] ? raw : @{};
			NSString *text = [task[@"text"] isKindOfClass:NSString.class]
					? task[@"text"] : @"";
			revision = revision * 33 + text.length;
			revision = revision * 33 + (TGChecklistTaskDone(task) ? 1 : 0);
		}

		if (cell.pollMessageId == msgId && cell.pollRevision == revision) {
			for (UIView *row in cell.bubble.subviews) {
				if (row.tag >= 0x9300 && row.tag < 0x9400) row.hidden = NO;
			}
		} else {
			for (UIView *old in [cell.bubble.subviews copy]) {
				if (old.tag >= 0x9300 && old.tag < 0x9400) [old removeFromSuperview];
			}
			cell.pollMessageId = msgId;
			cell.pollRevision = revision;

			CGFloat rowY = y;
			for (NSUInteger i = 0; i < tasks.count; i++) {
				id raw = tasks[i];
				NSDictionary *task = [raw isKindOfClass:NSDictionary.class]
						? raw : @{};
				NSString *text = [task[@"text"] isKindOfClass:NSString.class]
						? task[@"text"] : @"";
				BOOL done = TGChecklistTaskDone(task);
				CGFloat textH = TGTextSize(text, TGFontBody(), textW).height;
				CGFloat rowH = MAX(kChecklistRow, textH);

				UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
				row.frame = CGRectMake(kPadH, rowY, contentW, rowH);
				row.tag = 0x9300 + (NSInteger)i;
				row.enabled = canToggle;
				[row addTarget:self action:@selector(checklistTaskTapped:) forControlEvents:UIControlEventTouchUpInside];
				[cell.bubble addSubview:row];

				// The mark sits on the task's first line, wherever the text lands.
				CGFloat textY = TGCenteredOrigin(rowH, textH);
				UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero,
						textY + TGCenteredOrigin(MIN(textH, TGMetricLineBody), TGMetricPollDotSide),
						TGMetricPollDotSide, TGMetricPollDotSide)];
				dot.layer.cornerRadius = TGCornerCapsule(TGMetricPollDotSide);
				dot.layer.borderWidth = TGMetricBorderMedium;
				dot.layer.borderColor = [checklistTheme bubbleAccentColour:mine].CGColor;
				dot.backgroundColor = done ? [checklistTheme bubbleAccentColour:mine] : [UIColor clearColor];
				[row addSubview:dot];

				UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(kChecklistTextColumn,
						textY, textW, textH)];
				label.numberOfLines = 0;
				label.font = TGFontBody();
				label.textColor = [checklistTheme primaryTextColour];
				label.backgroundColor = [UIColor clearColor];
				NSArray *taskEntities = [task[@"entities"] isKindOfClass:NSArray.class] ? task[@"entities"] : nil;
				if (taskEntities.count) {
					label.attributedText = TGAttributedMessageText(text, taskEntities, label.font, label.textColor);
				} else {
					label.text = text;
				}
				[row addSubview:label];

				rowY += rowH;
			}

			if (TGChecklistCanAddTasks(checklist)) {
				UIButton *add = [UIButton buttonWithType:UIButtonTypeCustom];
				add.tag = 0x93F4;
				add.frame = CGRectMake(kPadH, rowY, contentW, kPollAddOptionHeight);
				add.titleLabel.font = TGFontSubhead();
				add.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
				add.titleEdgeInsets = UIEdgeInsetsMake(TGMetricZero, kChecklistTextColumn,
						TGMetricZero, TGMetricZero);
				[add setTitle:TGLocalized(@"Add a Task") forState:UIControlStateNormal];
				[add setTitleColor:[checklistTheme bubbleAccentColour:mine] forState:UIControlStateNormal];
				add.backgroundColor = [UIColor clearColor];
				UILabel *plus = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricZero,
						TGMetricZero, kChecklistTextColumn, kPollAddOptionHeight)];
				plus.text = @"+";
				plus.font = TGFontBodyStrong();
				plus.textColor = [checklistTheme bubbleAccentColour:mine];
				plus.backgroundColor = [UIColor clearColor];
				[add addSubview:plus];
				[add addTarget:self action:@selector(checklistAddTaskTapped:)
				 forControlEvents:UIControlEventTouchUpInside];
				[cell.bubble addSubview:add];
				rowY += kPollAddOptionHeight;
			}

			rowY += kChecklistProgressGap;
			UILabel *progress = [[UILabel alloc] initWithFrame:
					CGRectMake(kPadH, rowY, contentW, kChecklistProgressLine)];
			progress.tag = 0x93FF;
			progress.font = TGFontMeta();
			progress.textColor = [checklistTheme bubbleSecondaryColour:mine];
			progress.backgroundColor = [UIColor clearColor];
			progress.text = TGChecklistProgressLine(checklist);
			[cell.bubble addSubview:progress];
		}

		cell.picture.hidden = YES;
		cell.disc.hidden = YES;
		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [checklistTheme timeMineColour] : [checklistTheme timeColour];
		TGPlaceStamp(cell, layout.bubbleFrame, layout.timeWidth, mine);
		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			TGPlaceTicks(cell, layout.bubbleFrame);
		}
		return YES;
	}

	// Polls
	if (layout.isPoll) {
		TGTheme *pollTheme = [TGTheme shared];
		NSDictionary *poll = [m[@"poll"] isKindOfClass:NSDictionary.class]
				? m[@"poll"] : @{
					@"question"        : [m[@"pollQuestion"] isKindOfClass:NSString.class]
							? m[@"pollQuestion"] : @"Poll",
					@"options"         : [m[@"pollOptions"] isKindOfClass:NSArray.class]
							? m[@"pollOptions"] : @[],
					@"totalVoterCount" : [m[@"pollTotal"] isKindOfClass:NSNumber.class]
							? m[@"pollTotal"] : @0,
					@"isClosed"        : [m[@"pollClosed"] isKindOfClass:NSNumber.class]
							? m[@"pollClosed"] : @NO,
					@"isQuiz"          : [m[@"pollQuiz"] isKindOfClass:NSNumber.class]
							? m[@"pollQuiz"] : @NO,
				};
		NSArray *options = [poll[@"options"] isKindOfClass:NSArray.class]
				? poll[@"options"] : @[];
		NSString *question = [poll[@"question"] isKindOfClass:NSString.class]
				? poll[@"question"] : @"Poll";
		NSString *description = [poll[@"description"] isKindOfClass:NSString.class]
				? poll[@"description"] : @"";
		NSString *explanation = [poll[@"explanation"] isKindOfClass:NSString.class]
				? poll[@"explanation"] : @"";
		BOOL closed = [poll[@"isClosed"] boolValue];
		BOOL multiple = [poll[@"allowsMultiple"] boolValue];
		BOOL showsResults = TGPollShowsResults(poll);

		NSString *kindLine = TGPollKindLine(poll);
		NSString *closesLine = TGPollClosesLine(poll,
				[[NSDate date] timeIntervalSince1970]);
		if (closesLine.length)
			kindLine = [NSString stringWithFormat:@"%@, %@", kindLine, closesLine];

		int64_t msgId = [m[@"id"] longLongValue];
		NSMutableIndexSet *pending = self.pendingPollVotes[@(msgId)];
		BOOL hasPending = [pending isKindOfClass:NSIndexSet.class] && pending.count > 0;
		BOOL showVote = multiple && !closed && !showsResults && hasPending;
		BOOL showExplanation = showsResults && explanation.length > 0;

		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [pollTheme bubbleMineColour] : [pollTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [pollTheme bubbleCornerRadius];

		CGFloat contentW = layout.bubbleFrame.size.width - TGDoubled(kPadH);
		CGSize questionSize = TGTextSize(question, TGFontBodyStrong(), contentW);

		cell.body.hidden = NO;
		cell.body.numberOfLines = 0;
		cell.body.font = TGFontBodyStrong();
		cell.body.textColor = [pollTheme primaryTextColour];
		NSArray *questionEntities = [poll[@"questionEntities"] isKindOfClass:NSArray.class] ? poll[@"questionEntities"] : nil;
		if (questionEntities.count) {
			cell.body.attributedText = TGAttributedMessageText(question, questionEntities, cell.body.font, cell.body.textColor);
		} else {
			cell.body.text = question;
		}
		CGFloat y = kPadV + (layout.senderName.length ? TGMetricSenderLineHeight : TGMetricZero);
		cell.body.frame = CGRectMake(kPadH, y, contentW, questionSize.height);
		y += questionSize.height;

		if (description.length) {
			CGFloat descriptionH = TGTextSize(description, TGFontSubhead(),
					contentW).height;
			cell.subtitle.hidden = NO;
			cell.subtitle.numberOfLines = 0;
			cell.subtitle.font = TGFontSubhead();
			cell.subtitle.textColor = [pollTheme bubbleSecondaryColour:mine];
			cell.subtitle.text = description;
			y += kPollDescriptionGap;
			cell.subtitle.frame = CGRectMake(kPadH, y, contentW, descriptionH);
			y += descriptionH;
		} else {
			cell.subtitle.hidden = YES;
			cell.subtitle.text = @"";
		}

		CGFloat kindY = y + kPollKindGap;
		CGFloat optionsY = kindY + kPollKindLine + kPollOptionsGap;

		NSUInteger revision = 5381;
		revision = revision * 33 + (NSUInteger)[poll[@"totalVoterCount"] longLongValue];
		revision = revision * 33 + options.count;
		for (NSNumber *voter in poll[@"recentVoterIds"])
			revision = revision * 33 + (NSUInteger)voter.longLongValue;
		revision = revision * 33 + (closed ? 1 : 0);
		revision = revision * 33 + (TGPollCanAddOption(poll) ? 1 : 0);
		revision = revision * 33 + (showsResults ? 1 : 0);
		revision = revision * 33 + (multiple ? 1 : 0);
		revision = revision * 33 + (NSUInteger)([poll[@"correctOption"] longLongValue] + 1);
		revision = revision * 33 + description.length;
		revision = revision * 33 + explanation.length;
		revision = revision * 33 + kindLine.length;
		for (NSUInteger i = 0; i < options.count; i++) {
			NSDictionary *option = [options[i] isKindOfClass:NSDictionary.class]
					? options[i] : @{};
			revision = revision * 33 + TGPollOptionText(option).length;
			revision = revision * 33 + (NSUInteger)(TGPollMarkForOption(poll, i) + 1);
			revision = revision * 33 + (NSUInteger)[option[@"percent"] longLongValue];
			revision = revision * 33 + TGPollDisplayIndex(poll, i);
			for (NSNumber *voter in option[@"recentVoterIds"])
				revision = revision * 33 + (NSUInteger)voter.longLongValue;
			if ([pending containsIndex:i])
				revision = revision * 33 + (i + 1);
		}

		if (cell.pollMessageId == msgId && cell.pollRevision == revision) {
			for (UIView *row in cell.bubble.subviews) {
				if (row.tag >= 0x9100 && row.tag < 0x9200) row.hidden = NO;
			}
		} else {
			for (UIView *old in [cell.bubble.subviews copy]) {
				if (old.tag >= 0x9100 && old.tag < 0x9200) [old removeFromSuperview];
			}
			cell.pollMessageId = msgId;
			cell.pollRevision = revision;

			UILabel *kind = [[UILabel alloc] initWithFrame:
					CGRectMake(kPadH, kindY, contentW, kPollKindLine)];
			kind.tag = 0x91E0;
			kind.font = TGFontMeta();
			kind.textColor = [pollTheme bubbleSecondaryColour:mine];
			kind.backgroundColor = [UIColor clearColor];
			kind.text = kindLine;
			[cell.bubble addSubview:kind];
			// Official puts the latest voters right after "Public Poll".
			TGFaceRow *voters = [[TGFaceRow alloc] initWithFrame:CGRectMake(kPadH +
					MIN(TGTextSize(kindLine, kind.font, 0).width + TGMetricPadSmall, contentW), kindY, 0, 0)];
			voters.tag = 0x91E1;
			[voters showPeers:poll[@"recentVoterIds"] side:kPollKindLine];
			[cell.bubble addSubview:voters];

			CGFloat rowW = layout.bubbleFrame.size.width - TGDoubled(kPadH);
			CGFloat rowY = optionsY;
			BOOL canVote = TGPollCanVote(poll);
			for (NSUInteger shown = 0; shown < options.count; shown++) {
				NSUInteger i = TGPollDisplayIndex(poll, shown);
				NSDictionary *option = [options[i] isKindOfClass:NSDictionary.class]
						? options[i] : @{};
				TGPollMark mark = TGPollMarkForOption(poll, i);
				BOOL pendingHere = multiple && [pending containsIndex:i];
				BOOL filled = mark != TGPollMarkNone || pendingHere;
				UIColor *dotColour = mark == TGPollMarkWrong
						? [pollTheme destructiveColour] : [pollTheme bubbleAccentColour:mine];

				NSString *optionText = TGPollOptionText(option);
				CGFloat textW = TGPollOptionTextWidth(option, rowW);
				CGFloat textH = TGTextSize(optionText, TGFontSubhead(), textW).height;
				CGFloat rowH = TGPollOptionRowHeight(option, rowW, showsResults);
				CGFloat textY = TGMetricPadTiny;

				UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
				row.frame = CGRectMake(kPadH, rowY, rowW, rowH);
				row.tag = 0x9100 + (NSInteger)i;
				// A refused vote still takes the tap, to say why.
				row.enabled = canVote || TGPollRefusalText(poll, nil, NO) != nil;
				[row addTarget:self action:@selector(pollOptionTapped:) forControlEvents:UIControlEventTouchUpInside];
				[cell.bubble addSubview:row];

				// The dot marks the first line, wherever a wrapped option puts
				// the rest of its text.
				UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(TGMetricZero,
						textY + TGCenteredOrigin(TGMetricLineSubhead, TGMetricPollDotSide),
						TGMetricPollDotSide, TGMetricPollDotSide)];
				dot.layer.cornerRadius = multiple
						? TGMetricCornerSmall : TGCornerCapsule(TGMetricPollDotSide);
				dot.layer.borderWidth = TGMetricBorderMedium;
				dot.layer.borderColor = dotColour.CGColor;
				dot.backgroundColor = filled ? dotColour : [UIColor clearColor];
				[row addSubview:dot];

				// With results the share takes the radio's place on the left
				// and the text moves over by the share's column, as official
				// does (PollBubbleContentNode percentageNode). The text keeps
				// its measured width, so the row height does not change.
				CGFloat textX = showsResults ? kPollShareWidth : kPollTextColumn;
				dot.hidden = showsResults;
				UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(textX,
						textY, textW, textH)];
				label.numberOfLines = 0;
				label.font = TGFontSubhead();
				label.textColor = [pollTheme primaryTextColour];
				label.backgroundColor = [UIColor clearColor];
				NSArray *optEntities = [option[@"entities"] isKindOfClass:NSArray.class] ? option[@"entities"] : nil;
				if (optEntities.count) {
					label.attributedText = TGAttributedMessageText(optionText, optEntities, label.font, label.textColor);
				} else {
					label.text = optionText;
				}
				[row addSubview:label];
				[self addPollOptionMedia:option toRow:row textEnd:textX + textW];

				if (showsResults) {
					NSInteger share = [option[@"percent"] isKindOfClass:NSNumber.class]
							? [option[@"percent"] integerValue] : 0;
					UILabel *percent = [[UILabel alloc] initWithFrame:
							CGRectMake(TGMetricZero, textY,
									kPollShareWidth - TGMetricPadSmall, TGMetricLineSubhead)];
					percent.text = [NSString stringWithFormat:@"%ld%%", (long)share];
					percent.font = TGFontCaptionStrong();
					percent.textAlignment = NSTextAlignmentRight;
					percent.textColor = [pollTheme primaryTextColour];
					percent.backgroundColor = [UIColor clearColor];
					[row addSubview:percent];

					// Who picked this answer, in the column the radio left free.
					NSArray *pickers = option[@"recentVoterIds"];
					pickers = [pickers subarrayWithRange:NSMakeRange(0, MIN(pickers.count, (NSUInteger)2))];
					TGFaceRow *faces = [[TGFaceRow alloc] initWithFrame:CGRectMake(rowW - (TGPollOptionHasMedia(option)
							? kPollMediaSide + TGMetricPadSmall : TGMetricZero) - [TGFaceRow widthForCount:pickers.count side:kPollBadgeSide],
							textY, 0, 0)];
					[faces showPeers:pickers side:kPollBadgeSide];
					[row addSubview:faces];

					// The bar and its mark have a line of their own under the
					// text. A picture on the right keeps its column to itself.
					CGFloat badgeY = rowH - TGMetricPadSmall - kPollBadgeSide;
					CGFloat trackY = badgeY + TGCenteredOrigin(kPollBadgeSide, kPollTrackHeight);
					CGFloat trackW = (TGPollOptionHasMedia(option) ? textX + textW : rowW) - textX;
					UIView *track = [[UIView alloc] initWithFrame:
							CGRectMake(textX, trackY, trackW, kPollTrackHeight)];
					track.backgroundColor = [pollTheme bubbleSeparatorColour:mine];
					track.layer.cornerRadius = TGCornerCapsule(kPollTrackHeight);
					[row addSubview:track];

					UIView *fill = [[UIView alloc] initWithFrame:CGRectMake(textX, trackY,
							TGPollBarWidth(options, i, trackW), kPollTrackHeight)];
					fill.backgroundColor = [pollTheme bubbleAccentColour:mine];
					fill.layer.cornerRadius = TGCornerCapsule(kPollTrackHeight);
					[row addSubview:fill];

					// Your pick, or a quiz's answer, gets a mark left of its bar:
					// a tick when right, a cross when wrong (resultBarIconNode).
					if (mark != TGPollMarkNone){
						UIImageView *badge = [[UIImageView alloc] initWithFrame:
								CGRectMake(textX - TGMetricPadSmall - kPollBadgeSide,
										badgeY, kPollBadgeSide, kPollBadgeSide)];
						badge.backgroundColor = dotColour;
						badge.layer.cornerRadius = TGCornerCapsule(kPollBadgeSide);
						badge.contentMode = UIViewContentModeCenter;
						badge.image = [TGIcons glyphNamed:mark == TGPollMarkWrong ? @"close" : @"ticksSingle"
												   colour:[pollTheme onAccentColour]
													 side:kPollBadgeSide - TGMetricPadSmall];
						[row addSubview:badge];
					}
				}

				rowY += rowH;
			}

			CGFloat stackY = rowY;
			// Official opens a text field in place of this row; iOS 6 has no
			// inline field in a scrolling bubble that survives cell reuse, so
			// the row asks in an alert and keeps official's position.
			if (TGPollCanAddOption(poll)) {
				UIButton *add = [UIButton buttonWithType:UIButtonTypeCustom];
				add.tag = 0x91F3;
				add.frame = CGRectMake(kPadH, stackY, contentW, kPollAddOptionHeight);
				add.titleLabel.font = TGFontSubhead();
				add.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
				add.titleEdgeInsets = UIEdgeInsetsMake(TGMetricZero, kPollTextColumn,
						TGMetricZero, TGMetricZero);
				[add setTitle:TGLocalized(@"Add an Option") forState:UIControlStateNormal];
				[add setTitleColor:[pollTheme bubbleAccentColour:mine] forState:UIControlStateNormal];
				add.backgroundColor = [UIColor clearColor];
				UILabel *plus = [[UILabel alloc] initWithFrame:CGRectMake(TGMetricZero,
						TGMetricZero, kPollTextColumn, kPollAddOptionHeight)];
				plus.text = @"+";
				plus.font = TGFontBodyStrong();
				plus.textColor = [pollTheme bubbleAccentColour:mine];
				plus.backgroundColor = [UIColor clearColor];
				[add addSubview:plus];
				[add addTarget:self action:@selector(pollAddOptionTapped:)
				 forControlEvents:UIControlEventTouchUpInside];
				[cell.bubble addSubview:add];
				stackY += kPollAddOptionHeight;
			}
			if (showVote) {
				UIButton *vote = [UIButton buttonWithType:UIButtonTypeCustom];
				vote.tag = 0x91F0;
				stackY += kPollVoteGap;
				vote.frame = CGRectMake(kPadH, stackY, contentW, kPollVoteHeight);
				vote.titleLabel.font = TGFontBodyStrong();
				[vote setTitle:@"Vote" forState:UIControlStateNormal];
				[vote setTitleColor:[pollTheme bubbleAccentColour:mine] forState:UIControlStateNormal];
				[vote setTitleColor:[pollTheme bubbleAccentColour:mine] forState:UIControlStateHighlighted];
				vote.backgroundColor = [UIColor clearColor];
				[vote addTarget:self action:@selector(pollVoteTapped:) forControlEvents:UIControlEventTouchUpInside];
				[cell.bubble addSubview:vote];
				stackY += kPollVoteHeight;
			}

			if (showExplanation) {
				CGFloat explanationH = TGTextSize(explanation, TGFontCaption(),
						contentW).height;
				stackY += kPollExplanationGap;
				UILabel *note = [[UILabel alloc] initWithFrame:
						CGRectMake(kPadH, stackY, contentW, explanationH)];
				note.tag = 0x91F2;
				note.numberOfLines = 0;
				note.font = TGFontCaption();
				note.textColor = [pollTheme bubbleSecondaryColour:mine];
				note.backgroundColor = [UIColor clearColor];
				NSDictionary *expMedia = [poll[@"explanationMedia"] isKindOfClass:NSDictionary.class]
						? poll[@"explanationMedia"] : nil;
				note.text = expMedia ? [NSString stringWithFormat:@"%@ [Media]", explanation] : explanation;
				if (expMedia) {
					note.userInteractionEnabled = YES;
					UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
							initWithTarget:self action:@selector(quizExplanationMediaTapped:)];
					[note addGestureRecognizer:tap];
				}
				[cell.bubble addSubview:note];
				stackY += explanationH;
			}

			stackY += kPollFooterGap;
			UIButton *footer = [UIButton buttonWithType:UIButtonTypeCustom];
			footer.frame = CGRectMake(kPadH, stackY, contentW, kPollFooterLine);
			footer.tag = 0x91F1;
			footer.titleLabel.font = TGFontMeta();
			// Centred under the options (official votersNode); the time sits
			// on the line below.
			footer.contentHorizontalAlignment = UIControlContentHorizontalAlignmentCenter;
			[footer setTitleColor:[pollTheme bubbleSecondaryColour:mine] forState:UIControlStateNormal];
			footer.backgroundColor = [UIColor clearColor];
			[footer setTitle:TGPollVotesLine(poll) forState:UIControlStateNormal];
			[footer addTarget:self action:@selector(pollFooterTapped:)
			 forControlEvents:UIControlEventTouchUpInside];
			[cell.bubble addSubview:footer];
		}

		cell.picture.hidden = YES;
		cell.disc.hidden = YES;
		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [pollTheme timeMineColour] : [pollTheme timeColour];
		TGPlaceStamp(cell, layout.bubbleFrame, layout.timeWidth, mine);
		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			TGPlaceTicks(cell, layout.bubbleFrame);
		}
		return YES;
	}

	// Documents
	if (layout.isDoc) {
		TGTheme *cardTheme = [TGTheme shared];
		CGFloat fwd = [self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width];
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [cardTheme bubbleMineColour] : [cardTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [cardTheme bubbleCornerRadius];

		NSArray *docs = nil;
		if (layout.isAlbum && [m[@"albumMessages"] isKindOfClass:NSArray.class]) {
			docs = m[@"albumMessages"];
		}
		if (!docs.count) {
			docs = @[m];
		}

		cell.docMessageId = [m[@"id"] longLongValue];
		__weak typeof(self) weakSelf = self;
		__weak TGBubbleCell *weakCell = cell;

		for (UIView *old in [cell.bubble.subviews copy]) {
			if (old.tag >= 0x9200 && old.tag < 0x9300) [old removeFromSuperview];
		}

		cell.icon.hidden = YES;
		cell.disc.hidden = YES;
		cell.body.hidden = YES;
		cell.subtitle.hidden = YES;

		CGFloat curY = fwd + kPadV;
		CGFloat bubbleW = layout.bubbleFrame.size.width;
		CGFloat rowW = bubbleW - TGDoubled(kPadH);

		for (NSUInteger i = 0; i < docs.count; i++) {
			NSDictionary *docMsg = docs[i];
			NSNumber *thumbId = [docMsg[@"docThumbFileId"] isKindOfClass:NSNumber.class]
					? docMsg[@"docThumbFileId"] : nil;
			BOOL preview = thumbId.longLongValue > 0;
			CGFloat rowH = TGFileRowHeight(preview);
			TGFileRow *row = [[TGFileRow alloc] initWithFrame:CGRectMake(kPadH, curY, rowW, rowH)
					name:TGMessageFileName(docMsg) hasPreview:preview
					accent:[cardTheme bubbleAccentColour:mine]
					detail:[cardTheme bubbleSecondaryColour:mine]
					plate:[cardTheme bubblePlaceholderColour:mine]];
			row.tag = 0x9200 + (NSInteger)i;
			row.fileId = [docMsg[@"docId"] isKindOfClass:NSNumber.class] ? [docMsg[@"docId"] integerValue] : 0;
			row.bytes = [docMsg[@"docSize"] longLongValue];
			[row addTarget:self action:@selector(docRowTapped:) forControlEvents:UIControlEventTouchUpInside];
			[cell.bubble addSubview:row];
			[self showFileStateInRow:row ready:[docMsg[@"docReady"] boolValue]
							 sending:[m[@"sending"] boolValue]];

			if (thumbId.longLongValue > 0) {
				UIImageView *thumb = row.previewView;
				UIImage *cached = self.images[thumbId];
				if (cached) {
					thumb.image = cached;
				} else if (![self.imagesRequested containsObject:thumbId]) {
					[self.imagesRequested addObject:thumbId];
					int64_t guardId = [m[@"id"] longLongValue];
					CGFloat screenScale = [UIScreen mainScreen].scale;
					[[TGMessageStore shared] downloadFile:[thumbId integerValue]
										 completion:^(NSString *path){
						if (!path.length) {
							dispatch_async(dispatch_get_main_queue(), ^{
								[weakSelf.imagesRequested removeObject:thumbId];
							});
							return;
						}
						dispatch_async(dispatch_get_global_queue(
								DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
							dispatch_semaphore_wait(TGIconsDecodeGate(),
									DISPATCH_TIME_FOREVER);
							__block UIImage *image = nil;
							@autoreleasepool {
								image = [TGIcons decodedImageAtPath:path
										fittingSize:CGSizeMake(rowH, rowH)
											   fill:YES scale:screenScale];
							}
							dispatch_semaphore_signal(TGIconsDecodeGate());
							if (!image) {
								dispatch_async(dispatch_get_main_queue(), ^{
									[weakSelf.imagesRequested removeObject:thumbId];
								});
								return;
							}
							dispatch_async(dispatch_get_main_queue(), ^{
								TGChatViewController *me = weakSelf;
								TGBubbleCell *guardCell = weakCell;
								if (!me || guardCell.docMessageId != guardId ||
										thumb.superview == nil) {
									[me.imagesRequested removeObject:thumbId];
									return;
								}
								me.images[thumbId] = image;
								[me.imagesRequested removeObject:thumbId];
								thumb.image = image;
							});
						});
					}];
				}
			}

			curY += rowH + TGMetricPad;
		}

		NSString *caption = TGMessageFileCaption(m);

		if (layout.bodyFrame.size.height > 0 && caption.length) {
			cell.captionLabel.hidden = NO;
			cell.captionLabel.frame = layout.bodyFrame;
			cell.captionLabel.font = TGFontBody();
			cell.captionLabel.textColor = [cardTheme primaryTextColour];
			NSArray *entities = [m[@"entities"] isKindOfClass:NSArray.class] ? m[@"entities"] : nil;
			if (entities.count) {
				cell.captionLabel.attributedText = TGAttributedMessageText(caption, entities, cell.captionLabel.font, cell.captionLabel.textColor);
			} else {
				cell.captionLabel.text = caption;
			}
			[cell.bubble bringSubviewToFront:cell.captionLabel];
		} else {
			cell.captionLabel.hidden = YES;
		}

		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [cardTheme timeMineColour] : [cardTheme timeColour];
		if (!CGRectIsEmpty(layout.timeFrame)) {
			cell.time.frame = layout.timeFrame;
		} else {
			TGPlaceStamp(cell, layout.bubbleFrame, layout.timeWidth, mine);
		}
		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			TGPlaceTicks(cell, layout.bubbleFrame);
		}
		cell.picture.hidden = YES;
		return YES;
	}

	// Contacts
	if (layout.isContact) {
		NSDictionary *contact = [m[@"contact"] isKindOfClass:NSDictionary.class] ? m[@"contact"] : nil;
		NSString *name = contact[@"name"];
		NSString *phone = contact[@"phoneNumber"];
		if (!name.length || !phone.length) {
			NSArray *lines = [m[@"text"] componentsSeparatedByString:@"\n"];
			if (!name.length && lines.count) name = lines[0];
			if (!phone.length && lines.count > 1) phone = lines[1];
		}
		if (!name.length) name = @"Contact";
		if (!phone.length) phone = @"";

		TGTheme *cardTheme = [TGTheme shared];
		CGFloat fwd = [self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width];
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [cardTheme bubbleMineColour] : [cardTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [cardTheme bubbleCornerRadius];

		cell.icon.hidden = NO;
		CGFloat side = kContactDisc;
		cell.icon.frame = CGRectMake(kPadH, fwd + kContactDiscTop, side, side);
		cell.icon.text = [TGIcons initialsForTitle:name];
		cell.icon.font = TGFontHeader();
		cell.icon.layer.cornerRadius = TGCornerCapsule(side);
		cell.icon.backgroundColor = [cardTheme mediaCircleColour];

		CGFloat textX = kPadH + side + kTileTextGap;
		CGFloat textW = layout.bubbleFrame.size.width - textX - kPadH;
		cell.body.hidden = NO;
		cell.body.numberOfLines = 1;
		cell.body.font = TGFontBodyStrong();
		cell.body.textColor = [cardTheme primaryTextColour];
		cell.body.text = name;
		TGPlaceTitleDetail(cell, textX, fwd + TGMetricPadSmall, textW);

		cell.subtitle.hidden = NO;
		cell.subtitle.font = TGFontCaption();
		cell.subtitle.textColor = [cardTheme bubbleSecondaryColour:mine];
		cell.subtitle.text = phone;

		CGFloat sepY = fwd + kContactButtons + TGMetricLineMicro;
		cell.contactSeparatorH.hidden = NO;
		cell.contactSeparatorH.backgroundColor = [cardTheme bubbleSeparatorColour:mine];
		cell.contactSeparatorH.frame = CGRectMake(TGMetricZero, sepY,
				layout.bubbleFrame.size.width, TGMetricHairline);

		// Official's MESSAGE / ADD pair, or the one that applies.
		int64_t contactUser = [contact[@"userId"] longLongValue];
		BOOL canMessage = contactUser != 0 && contactUser != [[TGStickerStore shared] myUserId];
		BOOL canAdd = !(contactUser != 0 && [[TGPeerStore shared] peerForId:contactUser].isContact);
		NSArray *titles = TGContactButtonTitles(canMessage, canAdd);
		CGFloat btnW = layout.bubbleFrame.size.width / titles.count;
		cell.contactSeparatorV.hidden = titles.count < 2;
		cell.contactSeparatorV.backgroundColor = [cardTheme bubbleSeparatorColour:mine];
		cell.contactSeparatorV.frame = CGRectMake(btnW, sepY, TGMetricHairline, TGMetricButtonHeightSmall);

		cell.contactCallButton.hidden = !canMessage;
		[cell.contactCallButton setTitle:titles.firstObject forState:UIControlStateNormal];
		cell.contactCallButton.frame = CGRectMake(TGMetricZero, sepY, btnW, TGMetricButtonHeightSmall);
		[cell.contactCallButton setTitleColor:[cardTheme bubbleAccentColour:mine] forState:UIControlStateNormal];
		[cell.contactCallButton setTitleColor:[cardTheme buttonHighlightColour] forState:UIControlStateHighlighted];
		cell.contactCallButton.tag = indexPath.row;
		[cell.contactCallButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
		[cell.contactCallButton addTarget:self action:@selector(contactCallButtonTapped:) forControlEvents:UIControlEventTouchUpInside];

		cell.contactAddButton.hidden = titles.count == (canMessage ? 1 : 0);
		[cell.contactAddButton setTitle:titles.lastObject forState:UIControlStateNormal];
		cell.contactAddButton.frame = CGRectMake(canMessage ? btnW : TGMetricZero, sepY, btnW, TGMetricButtonHeightSmall);
		[cell.contactAddButton setTitleColor:[cardTheme bubbleAccentColour:mine] forState:UIControlStateNormal];
		[cell.contactAddButton setTitleColor:[cardTheme buttonHighlightColour] forState:UIControlStateHighlighted];
		cell.contactAddButton.tag = indexPath.row;
		[cell.contactAddButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
		[cell.contactAddButton addTarget:self action:@selector(contactAddButtonTapped:) forControlEvents:UIControlEventTouchUpInside];

		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [cardTheme timeMineColour] : [cardTheme timeColour];
		cell.time.textAlignment = NSTextAlignmentRight;
		cell.time.frame = layout.timeFrame;
		cell.viewsEye.hidden = YES;
		cell.forwardsIcon.hidden = YES;
		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			cell.ticks.frame = layout.stampTicksFrame;
		}
		cell.picture.hidden = YES;
		return YES;
	}

	// Locations
	if (layout.isLocation) {
		TGTheme *locTheme = [TGTheme shared];
		CGFloat fwd = [self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width];
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [locTheme bubbleMineColour] : [locTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [locTheme bubbleCornerRadius];

		CGFloat mapW = layout.bubbleFrame.size.width;
		CGFloat mapH = TGMetricMapCardHeight;

		double lat = [m[@"lat"] doubleValue];
		double lon = [m[@"lon"] doubleValue];

		cell.picture.hidden = NO;
		cell.picture.frame = CGRectMake(TGMetricZero, fwd, mapW, mapH);
		// The card meets the bubble's top edge; the bubble no longer clips
		// (see TGBubbleBackImage), so the card rounds its own top corners.
		cell.picture.clipsToBounds = NO;
		cell.picture.layer.cornerRadius = TGMetricCornerNone;
		[TGIcons setRoundedImage:[self imageFor:m] inView:cell.picture size:CGSizeMake(mapW, mapH)
						 corners:[self cornersAt:cell.picture.frame inBubbleOf:layout
											mine:[m[@"outgoing"] boolValue] inner:TGMetricCornerNone]];

		cell.disc.hidden = NO;
		cell.disc.userInteractionEnabled = NO;
		cell.disc.image = [TGIcons mapPinBadge];
		cell.disc.frame = CGRectMake(TGCenteredOrigin(mapW, kMapPinWidth),
				fwd + TGCenteredOrigin(mapH, kMapPinHeight) - kMapPinLift,
				kMapPinWidth, kMapPinHeight);
		[cell.bubble bringSubviewToFront:cell.disc];

		cell.icon.hidden = NO;
		cell.icon.layer.cornerRadius = TGMetricCornerSmall;
		cell.icon.backgroundColor = [[TGTheme shared] mediaOverlayColour];
		cell.icon.textColor = [[TGTheme shared] onMediaColour];
		cell.icon.font = TGFontPlate();
		cell.icon.text = @" Apple Maps ";
		cell.icon.frame = CGRectMake(kMediaStampInset, fwd + mapH - TGMetricFloatingDateHeight,
				kMapCreditWidth, TGMetricLineCaption);
		[cell.bubble bringSubviewToFront:cell.icon];

		cell.mediaStamp.hidden = YES;

		NSDictionary *venue = [m[@"venue"] isKindOfClass:NSDictionary.class] ? m[@"venue"] : nil;
		NSString *vTitle = venue[@"title"];
		NSString *vAddr = venue[@"address"];
		if (!vTitle.length) {
			NSArray *lines = [m[@"text"] componentsSeparatedByString:@"\n"];
			if (lines.count > 1) {
				vTitle = lines[0];
				vAddr = lines[1];
			} else if (lines.count == 1 && ![lines[0] isEqualToString:@"Location"]) {
				vTitle = lines[0];
			}
		}

		BOOL titleIsCoords = NO;
		if (vTitle.length) {
			NSCharacterSet *coordChars = [NSCharacterSet characterSetWithCharactersInString:@"0123456789., -+°NSEWnsew"];
			if ([[vTitle stringByTrimmingCharactersInSet:coordChars] length] == 0 &&
				[vTitle rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound) {
				titleIsCoords = YES;
			}
		}
		if (titleIsCoords) {
			if (!vAddr.length) {
				vAddr = vTitle;
			}
			vTitle = @"Location";
		}

		if (!vTitle.length) vTitle = @"Location";
		if (!vAddr.length && !titleIsCoords) {
			vAddr = [NSString stringWithFormat:@"%.4f, %.4f", lat, lon];
		}
		if ([vTitle isEqualToString:vAddr]) {
			vAddr = @"";
		}
		// A live location says whether it still moves and when it last did,
		// in place of an address.
		NSDictionary *live = [m[@"live"] isKindOfClass:NSDictionary.class] ? m[@"live"] : nil;
		UIImageView *headingArrow = (UIImageView *)[cell.bubble viewWithTag:TGBubbleHeadingArrowTag];
		if (live) {
			NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
			NSTimeInterval sent = [m[@"date"] doubleValue];
			vTitle = TGLiveLocationStatus(live, sent, now);
			vAddr = TGLiveLocationUpdated([m[@"editDate"] doubleValue], now)
					?: TGLiveLocationRadius([live[@"proximityRadius"] longLongValue]) ?: @"";
			int64_t heading = [live[@"heading"] longLongValue];
			if (TGLiveLocationIsActive(live, sent, now) && heading > 0 && heading <= 360) {
				if (!headingArrow) {
					headingArrow = [[UIImageView alloc] initWithFrame:CGRectZero];
					headingArrow.tag = TGBubbleHeadingArrowTag;
					headingArrow.userInteractionEnabled = NO;
					headingArrow.contentMode = UIViewContentModeScaleAspectFit;
					headingArrow.image = [TGIcons menuGlyphNamed:@"chevronUp"];
					[cell.bubble addSubview:headingArrow];
				}
				[TGIcons tintImageView:headingArrow colour:[locTheme accentColour]];
				headingArrow.transform = CGAffineTransformIdentity;
				headingArrow.frame = CGRectMake(
						TGCenteredOrigin(mapW, kMapPinWidth),
						CGRectGetMinY(cell.disc.frame) - kMapPinWidth,
						kMapPinWidth, kMapPinWidth);
				headingArrow.transform = CGAffineTransformMakeRotation((CGFloat)(heading * M_PI / 180.0));
				headingArrow.hidden = NO;
				[cell.bubble bringSubviewToFront:headingArrow];
			} else {
				headingArrow.hidden = YES;
			}
			if (TGLiveLocationIsActive(live, sent, now) && !self.liveLocationRefreshTimer) {
				self.liveLocationRefreshTimer = [NSTimer scheduledTimerWithTimeInterval:60.0
																				 target:self
																			   selector:@selector(refreshVisibleLiveLocations)
																			   userInfo:nil
																				repeats:YES];
			}
		} else {
			headingArrow.hidden = YES;
		}

		CGFloat locTimeW = layout.timeWidth;
		CGFloat locTicks = mine ? TGMetricStampTicksRoom : TGMetricZero;

		cell.body.hidden = NO;
		cell.body.numberOfLines = 1;
		cell.body.font = TGFontSubheadStrong();
		cell.body.textColor = [locTheme primaryTextColour];
		cell.body.text = vTitle;

		if (vAddr.length > 0) {
			cell.subtitle.hidden = NO;
			cell.subtitle.numberOfLines = 1;
			cell.subtitle.font = TGFontMeta();
			cell.subtitle.textColor = [locTheme bubbleSecondaryColour:mine];
			cell.subtitle.text = vAddr;
			TGPlaceTitleDetail(cell, kPadH, fwd + mapH + TGMetricPadTiny,
							   mapW - TGDoubled(kPadH));
			CGRect detail = cell.subtitle.frame;
			detail.size.width -= locTimeW + locTicks + TGMetricPadSmall;
			cell.subtitle.frame = detail;
		} else {
			cell.subtitle.hidden = YES;
			cell.subtitle.text = @"";
			cell.body.frame = CGRectMake(kPadH, fwd + mapH + TGMetricPadMedium,
					mapW - TGDoubled(kPadH) - locTimeW - locTicks - TGMetricPadSmall,
					TGMetricLineBody);
		}

		cell.time.hidden = NO;
		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [locTheme timeMineColour] : [locTheme timeColour];
		cell.time.frame = CGRectMake(layout.bubbleFrame.size.width - locTimeW - locTicks - kPadH,
									 layout.bubbleFrame.size.height - TGMetricStampBottomInset,
									 locTimeW, TGMetricStampHeight);

		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			cell.ticks.frame = CGRectMake(layout.bubbleFrame.size.width - locTicks - kPadH + TGMetricPadTiny,
										  layout.bubbleFrame.size.height - TGMetricStampBottomInset
												  + TGMetricPadTiny,
										  TGMetricTicksWidth, TGMetricTicksHeight);
			[cell.bubble bringSubviewToFront:cell.ticks];
		}
		return YES;
	}

	return NO;
}

- (void)pollFooterTapped:(UIButton *)button {
	UIView *view = button;
	while (view && ![view isKindOfClass:TGBubbleCell.class])
		view = view.superview;
	if (![view isKindOfClass:TGBubbleCell.class])
		return;
	NSIndexPath *path = [self.table indexPathForCell:(TGBubbleCell *)view];
	if (!path || path.row >= (NSInteger)self.messages.count)
		return;
	self.actionMessage = self.messages[path.row];
	[self runMessageAction:@"PollVoters"];
}

/// An option's media: its picture in a square right of the text, or the
/// kind's name where there is no picture (a place, a link, a track).
- (void)addPollOptionMedia:(NSDictionary *)option toRow:(UIView *)row textEnd:(CGFloat)textEnd {
	NSDictionary *media = [option[@"media"] isKindOfClass:NSDictionary.class] ? option[@"media"] : nil;
	if (![media[@"kind"] length])
		return;
	TGTheme *theme = [TGTheme shared];
	UIImageView *picture = [[UIImageView alloc] initWithFrame:CGRectMake(textEnd + TGMetricPadSmall,
			TGMetricPadTiny, kPollMediaSide, kPollMediaSide)];
	picture.backgroundColor = [theme separatorColour];
	picture.contentMode = UIViewContentModeScaleAspectFill;
	picture.clipsToBounds = YES;
	picture.layer.cornerRadius = TGMetricCornerSmall;
	[row addSubview:picture];
	int64_t fileId = [media[@"thumbFileId"] longLongValue];
	if (fileId <= 0){
		picture.image = [TGIcons glyphNamed:[media[@"kind"] isEqualToString:@"location"] ||
				[media[@"kind"] isEqualToString:@"venue"] ? @"location" : @"attach"
				colour:[theme secondaryTextColour] side:kPollMediaSide - TGDoubled(TGMetricPadSmall)];
		picture.contentMode = UIViewContentModeCenter;
		return;
	}
	__weak UIImageView *weakPicture = picture;
	[[TGMediaStore shared] downloadFile:(NSInteger)fileId completion:^(NSString *path){
		if (!path.length)
			return;
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
			NSData *data = [NSData dataWithContentsOfFile:path];
			const unsigned char *bytes = data.length >= 4 ? data.bytes : NULL;
			UIImage *image = bytes && bytes[0] == 'R' && bytes[1] == 'I' && bytes[2] == 'F' && bytes[3] == 'F'
					? [UIImage convertFromWebP:path compressedData:NULL error:NULL]
					: [UIImage imageWithData:data];
			dispatch_async(dispatch_get_main_queue(), ^{ weakPicture.image = image; });
		});
	}];
}

- (void)quizExplanationMediaTapped:(UITapGestureRecognizer *)gr {
	UIView *view = gr.view;
	while (view && ![view isKindOfClass:TGBubbleCell.class])
		view = view.superview;
	if (![view isKindOfClass:TGBubbleCell.class])
		return;
	NSIndexPath *path = [self.table indexPathForCell:(TGBubbleCell *)view];
	if (!path || path.row >= (NSInteger)self.messages.count)
		return;
	NSDictionary *m = self.messages[path.row];
	NSDictionary *expMedia = m[@"poll"][@"explanationMedia"];
	if (![expMedia isKindOfClass:NSDictionary.class])
		return;
	NSString *caption = expMedia[@"caption"][@"text"];
	NSString *kind = expMedia[@"@type"] ?: @"Media";
	[TGAlertSheet showMessage:(caption.length ? caption : kind)
						title:TGLocalized(@"Explanation") inView:self.view];
}

- (void)refreshVisibleLiveLocations {
	NSMutableArray *paths = [NSMutableArray array];
	for (NSIndexPath *ip in [self.table indexPathsForVisibleRows]) {
		if (ip.row >= (NSInteger)self.messages.count)
			continue;
		NSDictionary *m = self.messages[ip.row];
		if ([m[@"live"] isKindOfClass:NSDictionary.class])
			[paths addObject:ip];
	}
	if (paths.count) {
		[self.table reloadRowsAtIndexPaths:paths withRowAnimation:UITableViewRowAnimationNone];
	} else {
		[self.liveLocationRefreshTimer invalidate];
		self.liveLocationRefreshTimer = nil;
	}
}

@end

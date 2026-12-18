//
// TGChatViewController+AudioCells.m
// Bubble cell rendering for phone calls, audio tracks, and voice notes.
//
#import "TGChatViewControllerInternal.h"
#import "TGMusicPlayer.h"
#import "TGMessageMetrics.h"
#import "TGStyle.h"
#import "TGUIFormat.h"

@implementation TGChatViewController (AudioCells)

- (BOOL)configureAudioCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine indexPath:(NSIndexPath *)indexPath {
	// Phone Calls
	if (layout.isCall) {
		TGTheme *callTheme = [TGTheme shared];
		BOOL missed = [m[@"callState"] isEqualToString:@"missed"];
		NSString *line = m[@"text"] ?: @"Call";

		CGFloat fwd = [self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width]
				+ (layout.senderName.length ? TGMetricSenderLineHeight : TGMetricZero);
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [callTheme bubbleMineColour] : [callTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [callTheme bubbleCornerRadius];

		cell.disc.hidden = NO;
		cell.disc.image = [TGIcons callArrowOutgoing:mine missed:missed];
		cell.disc.frame = CGRectMake(kPadH,
				fwd + TGCenteredOrigin(layout.bubbleFrame.size.height - fwd, kCallArrow),
				kCallArrow, kCallArrow);

		CGFloat rightBtnW = TGMetricCallControlSide;
		CGFloat textW = layout.bubbleFrame.size.width - kPadH - TGMetricBubbleDiscColumn
				- rightBtnW - TGMetricPadSmall;

		cell.body.hidden = NO;
		cell.body.numberOfLines = 1;
		cell.body.font = TGFontSubheadStrong();
		cell.body.textColor = missed ? [callTheme destructiveColour] : [callTheme primaryTextColour];
		cell.body.text = line;
		TGPlaceTitleDetail(cell, kPadH + TGMetricBubbleDiscColumn, fwd, textW);

		cell.subtitle.hidden = NO;
		cell.subtitle.font = TGFontMeta();
		cell.subtitle.textColor = [callTheme bubbleSecondaryColour:mine];
		cell.subtitle.text = TGCallStatusLine(layout.stamp, [m[@"duration"] integerValue]);

		cell.contactCallButton.hidden = NO;
		cell.contactCallButton.frame =
				CGRectMake(layout.bubbleFrame.size.width - rightBtnW - TGMetricPadSmall,
						fwd + TGCenteredOrigin(layout.bubbleFrame.size.height - fwd, kCallButton),
						kCallButton, kCallButton);
		[cell.contactCallButton setImage:[TGIcons callArrowOutgoing:YES missed:NO] forState:UIControlStateNormal];
		[cell.contactCallButton setTitle:nil forState:UIControlStateNormal];
		cell.contactCallButton.tag = indexPath.row;
		[cell.contactCallButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
		[cell.contactCallButton addTarget:self action:@selector(callCellButtonTapped:) forControlEvents:UIControlEventTouchUpInside];

		cell.picture.hidden = YES;
		cell.time.text = @"";
		cell.ticks.hidden = YES;
		return YES;
	}

	// Audio Tracks
	if (layout.isTrack) {
		TGTheme *cardTheme = [TGTheme shared];
		CGFloat fwd = [self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width]
				+ (layout.senderName.length ? TGMetricSenderLineHeight : TGMetricZero);
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [cardTheme bubbleMineColour]
										   : [cardTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [cardTheme bubbleCornerRadius];

		CGFloat artY = fwd + TGCenteredOrigin(kTrackRow, kTrackArt) - TGMetricPadTiny;
		cell.artwork.hidden = NO;
		cell.artwork.frame = CGRectMake(kPadH, artY, kTrackArt, kTrackArt);
		UIImage *cover = [self artworkForTrack:m];
		cell.artwork.image = cover;
		cell.artwork.backgroundColor = cover ? [UIColor clearColor]
											 : [cardTheme bubblePlaceholderColour:mine];

		BOOL isCurrent = [TGMusicPlayer shared].currentMessageId ==
						 [m[@"id"] longLongValue];
		cell.disc.hidden = NO;
		UIImage *trackGlyph = (isCurrent && [TGMusicPlayer shared].playing)
				? [TGIcons pause] : [TGIcons play];
		// iOS 6 tints nothing here: the glyph is filled with the theme.
		if ([TGTheme drawsSkeuomorphicChrome])
			trackGlyph = [TGIcons image:trackGlyph
						   filledWith:[cardTheme primaryTextColour]] ?: trackGlyph;
		cell.disc.image = trackGlyph;
		cell.disc.frame = CGRectMake(kPadH + TGCenteredOrigin(kTrackArt, kTrackDisc),
									 artY + TGCenteredOrigin(kTrackArt, kTrackDisc),
									 kTrackDisc, kTrackDisc);
		[cell.bubble bringSubviewToFront:cell.disc];

		CGFloat textX = kPadH + kTrackArt + TGMetricPadSmall + TGMetricPadTiny;
		CGFloat textW = MAX(layout.bubbleFrame.size.width - textX - kPadH, TGMetricZero);

		NSString *title = [m[@"audioTitle"] length] ? m[@"audioTitle"]
				: ([m[@"docName"] length] ? m[@"docName"] : @"Audio");
		cell.body.hidden = NO;
		cell.body.numberOfLines = 1;
		cell.body.font = TGFontBodyStrong();
		cell.body.textColor = [cardTheme primaryTextColour];
		cell.body.text = title;
		TGPlaceTitleDetail(cell, textX, artY, textW);

		NSInteger seconds = [m[@"duration"] integerValue];
		NSString *length = seconds > 0
				? TGUIFormatCallDuration(seconds)
				: @"";
		NSString *performer = m[@"audioPerformer"];
		NSString *second = performer.length
				? (length.length ? [NSString stringWithFormat:@"%@ - %@",
						performer, length] : performer)
				: length;
		cell.subtitle.hidden = NO;
		cell.subtitle.font = TGFontCaption();
		cell.subtitle.textColor = [cardTheme bubbleSecondaryColour:mine];
		cell.subtitle.text = second;

		NSString *caption = [m[@"caption"] isKindOfClass:NSString.class]
				? m[@"caption"] : @"";
		if (caption.length) {
			CGFloat capW = layout.bubbleFrame.size.width - TGDoubled(kPadH);
			CGSize capSize = TGTextSize(caption, TGFontBody(), capW);
			cell.captionLabel.hidden = NO;
			cell.captionLabel.font = TGFontBody();
			cell.captionLabel.textColor = [cardTheme primaryTextColour];
			NSArray *entities = [m[@"entities"] isKindOfClass:NSArray.class] ? m[@"entities"] : nil;
			if (entities.count) {
				cell.captionLabel.attributedText = TGAttributedMessageText(caption, entities, cell.captionLabel.font, cell.captionLabel.textColor);
			} else {
				cell.captionLabel.text = caption;
			}
			cell.captionLabel.frame = CGRectMake(kPadH, fwd + kTrackRow + TGMetricPadSmall,
					capW, capSize.height);
			[cell.bubble bringSubviewToFront:cell.captionLabel];
		} else {
			cell.captionLabel.hidden = YES;
		}
		cell.transcriptionLabel.hidden = YES;

		// The time and ticks were laid out and never written in, so a track
		// was the one bubble with no time on it.
		cell.time.hidden = NO;
		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [cardTheme timeMineColour] : [cardTheme timeColour];
		cell.time.frame = layout.timeFrame;
		cell.ticks.hidden = !mine;
		if (mine){
			cell.ticks.image = [self ticksForMessage:m white:NO];
			cell.ticks.frame = layout.stampTicksFrame;
		}
		// The performer line stops short of the time on the same line.
		CGRect sub = cell.subtitle.frame;
		if (CGRectGetMaxY(sub) > layout.timeFrame.origin.y && layout.timeFrame.size.width > 0)
			sub.size.width = MAX(TGMetricZero, MIN(sub.size.width,
					layout.timeFrame.origin.x - TGMetricPadSmall - sub.origin.x));
		cell.subtitle.frame = sub;
		return YES;
	}

	// Voice notes
	if (layout.isVoice) {
		TGTheme *voiceTheme = [TGTheme shared];
		CGFloat disc = kVoiceDisc;
		CGFloat left = kPadH + disc + TGMetricPad;
		BOOL isPlaying = (self.playingMessageId == [m[@"id"] longLongValue] && self.voicePlayer && self.voicePlayer.playing);

		cell.voiceMessageId = [m[@"id"] longLongValue];

		// Every other branch stands its own bubble up; this one never did,
		// so the pill kept whatever frame the reused cell came with and the
		// disc, the waveform and the clock floated on the wallpaper.
		CGFloat fwd = [self layoutForwardIn:cell message:m width:layout.bubbleFrame.size.width]
				+ (layout.senderName.length ? TGMetricSenderLineHeight : TGMetricZero);
		cell.bubble.frame = layout.bubbleFrame;
		cell.bubble.backgroundColor = mine ? [voiceTheme bubbleMineColour]
										   : [voiceTheme bubbleTheirsColour];
		cell.bubble.layer.borderWidth = TGMetricBorderNone;
		cell.bubble.layer.borderColor = [UIColor clearColor].CGColor;
		cell.bubble.layer.cornerRadius = [voiceTheme bubbleCornerRadius];

		cell.disc.hidden = NO;
		cell.disc.userInteractionEnabled = YES;
		BOOL sending = [m[@"sending"] boolValue];
		cell.disc.image = sending ? [TGIcons cancelDiscOfSide:disc]
				: [TGIcons mediaDiscOfSide:disc playing:isPlaying];
		cell.disc.frame = CGRectMake(kPadH, fwd + TGCenteredOrigin(TGMetricPersonRow, disc),
				disc, disc);
		if (sending)
			[cell showSendRingWithProgress:[self ringProgressForMessage:m]];
		else
			[cell hideSendRing];
		if (!cell.disc.gestureRecognizers.count) {
			[cell.disc addGestureRecognizer:[[UITapGestureRecognizer alloc]
					initWithTarget:self action:@selector(voiceDiscTapped:)]];
		}

		BOOL unplayed = [self showsUnplayedMarkFor:m];

		cell.wave.hidden = NO;
		CGSize waveSize = CGSizeMake(layout.bubbleFrame.size.width - left - kPadH, kVoiceWaveHeight);
		[cell setWaveform:m[@"waveform"] size:waveSize
				   colour:[voiceTheme bubbleAccentColour:mine]];
		[cell setWavePlayed:(isPlaying ? [self playedFraction]
									   : (unplayed && !mine ? 1.0f : 0))];
		cell.wave.frame = CGRectMake(left, fwd + kVoiceWaveTop, waveSize.width, waveSize.height);
		cell.wave.userInteractionEnabled = YES;
		if (!cell.wave.gestureRecognizers.count) {
			[cell.wave addGestureRecognizer:[[UIPanGestureRecognizer alloc]
					initWithTarget:self action:@selector(waveformScrubbed:)]];
			[cell.wave addGestureRecognizer:[[UITapGestureRecognizer alloc]
					initWithTarget:self action:@selector(waveformScrubbed:)]];
		}

		NSInteger seconds = [m[@"duration"] integerValue];
		NSString *durText = TGUIFormatCallDuration(seconds);
		// The "1" their client puts before the clock: the note goes away the
		// first time it is opened, so the run keeps one listening in it.
		if ([m[@"viewOnce"] boolValue])
			durText = [@"1 " stringByAppendingString:durText];
		cell.body.hidden = NO;
		cell.body.numberOfLines = 1;
		cell.body.font = TGFontMeta();
		cell.body.textColor = [voiceTheme bubbleSecondaryColour:mine];
		cell.body.text = durText;
		cell.body.frame = CGRectMake(left, fwd + TGMetricPersonRow - TGMetricLineRow,
				MAX(TGTextSize(durText, TGFontMeta(), 0).width, kVoiceClockMinimum), TGMetricLineMicro);

		NSString *caption = [m[@"caption"] isKindOfClass:NSString.class]
				? m[@"caption"] : @"";
		NSString *transcription = [m[@"transcription"] isKindOfClass:NSString.class]
				? m[@"transcription"] : @"";
		if ([m[@"transcriptionPending"] boolValue])
			transcription = @"Transcribing...";
		CGFloat textW = layout.bubbleFrame.size.width - TGDoubled(kPadH);
		CGFloat underRow = fwd + TGMetricPersonRow + TGMetricPadSmall;
		CGSize capSize = CGSizeZero;
		if (caption.length) {
			capSize = TGTextSize(caption, TGFontBody(), textW);
			cell.captionLabel.hidden = NO;
			cell.captionLabel.font = TGFontBody();
			cell.captionLabel.textColor = [voiceTheme primaryTextColour];
			NSArray *entities = [m[@"entities"] isKindOfClass:NSArray.class] ? m[@"entities"] : nil;
			if (entities.count) {
				cell.captionLabel.attributedText = TGAttributedMessageText(caption, entities, cell.captionLabel.font, cell.captionLabel.textColor);
			} else {
				cell.captionLabel.text = caption;
			}
			cell.captionLabel.frame = CGRectMake(kPadH, underRow, textW, capSize.height);
			[cell.bubble bringSubviewToFront:cell.captionLabel];
		} else {
			cell.captionLabel.hidden = YES;
		}
		if (transcription.length) {
			CGFloat transY = underRow + capSize.height
					+ (caption.length ? TGMetricPadTiny : TGMetricZero);
			CGSize transSize = TGTextSize(transcription, TGFontSubhead(), textW);
			cell.transcriptionLabel.hidden = NO;
			cell.transcriptionLabel.font = TGFontSubhead();
			cell.transcriptionLabel.textColor = [voiceTheme bubbleSecondaryColour:mine];
			cell.transcriptionLabel.text = transcription;
			cell.transcriptionLabel.frame = CGRectMake(kPadH, transY, textW, transSize.height);
			[cell.bubble bringSubviewToFront:cell.transcriptionLabel];
		} else {
			cell.transcriptionLabel.hidden = YES;
		}

		cell.unreadDot.hidden = !unplayed;
		if (unplayed){
			CGRect inCell = [cell.contentView convertRect:cell.body.frame fromView:cell.bubble];
			cell.unreadDot.frame = CGRectMake(
					CGRectGetMinX(inCell) + TGTextSize(cell.body.text, cell.body.font, 0).width + TGMetricPadSmall,
					CGRectGetMinY(inCell) + TGCenteredOrigin(CGRectGetHeight(inCell), TGMetricUnreadDotSide),
					TGMetricUnreadDotSide, TGMetricUnreadDotSide);
			cell.unreadDot.layer.cornerRadius = TGCornerCapsule(TGMetricUnreadDotSide);
			cell.unreadDot.backgroundColor = [voiceTheme accentColour];
		}

		cell.picture.hidden = YES;
		cell.time.text = layout.stamp;
		cell.time.textColor = mine ? [voiceTheme timeMineColour] : [voiceTheme timeColour];
		TGPlaceStamp(cell, layout.bubbleFrame, layout.timeWidth, mine);
		cell.ticks.hidden = !mine;
		if (mine) {
			cell.ticks.image = [self ticksForMessage:m white:NO];
			TGPlaceTicks(cell, layout.bubbleFrame);
		}
		return YES;
	}

	return NO;
}

@end

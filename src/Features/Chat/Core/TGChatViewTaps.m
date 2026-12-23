#import "TGOptions.h"
#import "TGServiceMessageText.h"
#import "TGStarsStore.h"
#import "TGErrorText.h"
#import "TGFileRow.h"
#import "TGDownloadStore.h"
#import "TGPerf.h"
#import "TGChatViewController.h"
#import "TGMessageStore.h"
#import "TGProfileStore.h"
#import "TGMediaStore.h"
#import "TGTheme.h"
#import "TGIcons.h"
#import "TGForwardPicker.h"
#import "TGVoiceRecorder.h"
#import "TGProfileViewController.h"
#import "TGThemeFile.h"
#import "TGCapabilities.h"
#import "TGDevice.h"
#import "TGURLSafety.h"
#import <AddressBookUI/AddressBookUI.h>
#import <CoreLocation/CoreLocation.h>
#import <AssetsLibrary/AssetsLibrary.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import <QuartzCore/QuartzCore.h>
#import <MediaPlayer/MediaPlayer.h>
#import <MapKit/MapKit.h>
#import <AVFoundation/AVFoundation.h>
#import "TGVoiceDecoder.h"
#import "TGEmojiData.h"
#import "TGCustomEmojiStore.h"
#import "UIImage+WebP.h"
#import "TGLottieView.h"
#import "TGDevShowcase.h"
#import "TGWallpaperPreviewController.h"
#import "TGCallViewController.h"
#import "TGPopupMenu.h"
#import "TGSnackbar.h"
#import "TGMediaViewer.h"
#import "TGPollPresentation.h"
#import "TGMessageRowLayout.h"
#import "TGChecklistPresentation.h"
#import "TGGiftViewController.h"
#import "TGStoryViewerViewController.h"
#import "TGCommunityViewController.h"
#import "TGMusicPlayer.h"
#import "TGDevShowcase.h"
#import "TGMessageLayout.h"
#import "TGBubbleCell.h"
#import "TGChatViewControllerInternal.h"
#import "TGPaymentReceiptViewController.h"
#import "TGMessageStreamStore.h"
#import "TGLocalization.h"
#import "TGSettingsStore.h"
#import "TGStyle.h"
#import "TGAlertSheet.h"
#import "TGDMTopicsViewController.h"

#if TG_DEV
#endif



#pragma mark - controller


static NSString *TGPlainText(NSString *text) {
	return [text stringByReplacingOccurrencesOfString:@"**" withString:@""];
}

@implementation TGChatViewController (TGChatViewTaps)

#pragma mark - taps

- (void)simulateTapOnRow:(NSInteger)row {
	if (row < 0 || row >= (NSInteger)self.messages.count){
		NSLog(@"tap: row %ld out of range (%lu)",
				(long)row, (unsigned long)self.messages.count);
		return;
	}
	NSLog(@"tap: row %ld, kind %@", (long)row, self.messages[row][@"kind"]);
	[self tableView:self.table
			didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
}

- (void)callCellButtonTapped:(UIButton *)btn {
	if (!self.isGroup) {
		[TGCallViewController presentForUserId:self.chatId
										  name:self.chatTitle
									  outgoing:YES];
	}
}

/// MESSAGE: the contact's own chat, as official opens it.
- (void)contactCallButtonTapped:(UIButton *)btn {
	NSInteger row = btn.tag;
	if (row < 0 || row >= (NSInteger)self.messages.count)
		return;
	NSDictionary *m = self.messages[row];
	NSDictionary *contact = [m[@"contact"] isKindOfClass:NSDictionary.class] ? m[@"contact"] : nil;
	int64_t userId = [contact[@"userId"] longLongValue];
	if (!userId)
		return;
	TGChatViewController *chat = [[TGChatViewController alloc] init];
	chat.chatId = userId;
	chat.chatTitle = contact[@"name"] ?: @"";
	chat.hidesBottomBarWhenPushed = YES;
	[self.navigationController pushViewController:chat animated:YES];
}

- (void)contactAddButtonTapped:(UIButton *)btn {
	NSInteger row = btn.tag;
	if (row >= 0 && row < (NSInteger)self.messages.count) {
		[self presentAddContactForMessage:self.messages[row]];
	}
}

- (void)unknownPersonViewController:(ABUnknownPersonViewController *)unknownCardViewController didResolveToPerson:(ABRecordRef)person {
}

- (void)handleContactTapForMessage:(NSDictionary *)m {
	NSDictionary *contact = [m[@"contact"] isKindOfClass:NSDictionary.class] ? m[@"contact"] : nil;
	NSString *phone = contact[@"phoneNumber"] ?: @"";
	if (!phone.length) {
		NSArray *parts = [m[@"text"] componentsSeparatedByString:@"\n"];
		if (parts.count > 1) phone = parts[1];
	}
	NSString *name = contact[@"name"] ?: @"";
	if (!name.length) {
		NSArray *parts = [m[@"text"] componentsSeparatedByString:@"\n"];
		if (parts.count) name = parts[0];
	}

	__weak typeof(self) weakSelf = self;
	NSString *dialable = [[phone componentsSeparatedByCharactersInSet:
			[[NSCharacterSet characterSetWithCharactersInString:@"+0123456789"]
					invertedSet]] componentsJoinedByString:@""];
	[TGAlertSheet showChoices:@[phone.length ? [NSString stringWithFormat:@"Call %@", phone]
											 : @"Call",
								@"Add to Contacts",
								@"Copy Phone Number"]
						title:name.length ? name : @"Contact"
			 destructiveIndex:-1
					   inView:self.view
					 onChoice:^(NSInteger index){
		TGChatViewController *me = weakSelf;
		if (index == 0){
			if (dialable.length)
				[[UIApplication sharedApplication] openURL:[NSURL URLWithString:
						[NSString stringWithFormat:@"tel:%@", dialable]]];
		} else if (index == 1){
			[me presentAddContactForMessage:m];
		} else {
			TGCopySensitiveStringToPasteboard(phone ?: @"", 60.0);
			[TGSnackbar showInView:me.view text:@"Phone number copied to clipboard."
						   seconds:2 onCommit:^{}];
		}
	}];
}

- (void)openBankCard:(NSString *)number {
	__weak typeof(self) weakSelf = self;
	[[TGSettingsStore shared] bankCardInfoForNumber:number
										 completion:^(NSDictionary *info, NSString *error){
		TGChatViewController *me = weakSelf;
		if (!me)
			return;
		// An error is not shown: the sheet still opens, titled with the
		// number when there is no info.
		NSString *title = [info[@"title"] isKindOfClass:NSString.class] ? info[@"title"] : number;
		[TGAlertSheet showChoices:@[TGLocalized(@"Copy Card Number")]
							title:title
				  destructiveIndex:-1
						   inView:me.view
						onChoice:^(NSInteger index){
			TGCopySensitiveStringToPasteboard(number ?: @"", 60.0);
			[TGSnackbar showInView:me.view text:TGLocalized(@"Card number copied to clipboard")
						   seconds:2 onCommit:nil];
		}];
	}];
}

- (void)copyTonAddress:(NSString *)address {
	TGCopySensitiveStringToPasteboard(address ?: @"", 60.0);
	[TGSnackbar showInView:self.view text:TGLocalized(@"TON address copied to clipboard")
				   seconds:2 onCommit:nil];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)recognizer shouldReceiveTouch:(UITouch *)touch {
	if (recognizer == self.touchRecorder){
		self.lastTouchPoint = [touch locationInView:self.table];
		self.hasTouchPoint = YES;
		return NO;
	}
	return YES;
}

/// The part of row `row` the last touch hit; the whole row when no touch was
/// recorded.
- (TGMessageTapPart)tapPartForRow:(NSInteger)row {
	if (!self.hasTouchPoint)
		return TGMessageTapWhole;
	self.hasTouchPoint = NO;
	CGRect rowRect = [self.table rectForRowAtIndexPath:[NSIndexPath indexPathForRow:row inSection:0]];
	CGPoint inRow = CGPointMake(self.lastTouchPoint.x - rowRect.origin.x,
			self.lastTouchPoint.y - rowRect.origin.y);
	TGMessageLayout *layout = [self layoutForMessage:self.messages[(NSUInteger)row] atRow:row];
	return TGMessageTapPartAt(layout, inRow);
}

/// A "0:42" in a message: its own video, or the video it answers, plays
/// from there (textEntityTypeMediaTimestamp). Other media keep the link inert.
- (void)openMediaOfMessage:(NSDictionary *)m atSeconds:(int32_t)seconds {
	NSDictionary *target = m;
	if (![m[@"kind"] isEqualToString:@"messageVideo"]){
		int64_t replyId = [m[@"replyId"] isKindOfClass:NSNumber.class] ? [m[@"replyId"] longLongValue] : 0;
		target = nil;
		for (NSDictionary *row in self.rawMessages)
			if (replyId && [row[@"id"] longLongValue] == replyId)
				target = row;
	}
	if (![target[@"kind"] isEqualToString:@"messageVideo"])
		return;
	NSMutableDictionary *item = [target mutableCopy];
	item[@"startSeconds"] = @(seconds);
	item[@"playNow"] = @YES;
	[TGMediaViewer presentItems:@[item] startAt:0 inChat:self.chatId isAlbum:NO];
}

- (void)playLinkedMessage:(int64_t)messageId {
	int32_t seconds = self.initialMediaSeconds;
	self.initialMediaSeconds = 0;
	for (NSDictionary *m in seconds > 0 ? self.rawMessages : nil)
		if ([m[@"id"] longLongValue] == messageId)
			[self openMediaOfMessage:m atSeconds:seconds];
}

/// A plain retry, unless TDLib says it would fail again: a chat that now
/// charges more asks to pay (official's Confirm Payment), and a message only
/// another identity may send says why instead of bouncing once more.
- (void)retryFailedMessage:(NSDictionary *)m {
	int64_t messageId = [m[@"id"] longLongValue];
	NSString *blocker = m[@"failBlocker"];
	if ([blocker isEqualToString:@"stars"]){
		int64_t stars = [m[@"failStars"] longLongValue];
		int64_t chatId = self.chatId;
		NSString *button = TGLocalizedPluralValue(@"Pay for %@ Message", @"Pay for %@ Messages", @"1", 1);
		[TGAlertSheet showConfirm:TGPaidResendConfirmText(self.chatTitle, stars)
							title:TGLocalized(@"Confirm Payment")
						   action:button
					  destructive:NO
						   inView:self.view
						onConfirm:^{
			[[TGSendStore shared] retryMessageId:messageId inChat:chatId paidStars:stars];
		}];
		return;
	}
	if ([blocker isEqualToString:@"sender"]){
		NSString *reason = [m[@"errorMessage"] length] ? m[@"errorMessage"]
				: TGLocalized(@"An error occurred.");
		[TGAlertSheet showMessage:reason title:nil inView:self.view];
		return;
	}
	// Sent again before the server's wait is over, it only fails again.
	NSInteger wait = TGFailedSendWait(m, [[NSDate date] timeIntervalSince1970]);
	if (wait > 0){
		[TGAlertSheet showMessage:TGErrorTextFromMessage([NSString stringWithFormat:@"FLOOD_WAIT_%ld",
				(long)wait]) title:nil inView:self.view];
		return;
	}
	[[TGSendStore shared] retryMessageId:messageId inChat:self.chatId];
}

/// Official's answers to a suggested profile photo or birthdate: set it on
/// your own profile after one question. NO for any other message.
/// View Wallpaper: official's Background Preview, starting from the
/// sender's blur, motion and dimming, with Apply for Me.
- (void)applyWallpaperOfMessage:(NSDictionary *)m {
	NSDictionary *wallpaper = [m[@"wallpaper"] isKindOfClass:NSDictionary.class] ? m[@"wallpaper"] : nil;
	int64_t backgroundId = [wallpaper[@"backgroundId"] longLongValue];
	if (!backgroundId)
		return;
	NSDictionary *type = [wallpaper[@"type"] isKindOfClass:NSDictionary.class] ? wallpaper[@"type"] : @{};
	BOOL picture = [type[@"@type"] isEqualToString:@"backgroundTypeWallpaper"];
	TGWallpaperPreviewController *preview = [[TGWallpaperPreviewController alloc] initWithImage:nil];
	preview.offersBlur = picture;
	preview.blurred = [wallpaper[@"blurred"] boolValue];
	preview.moving = [wallpaper[@"moving"] boolValue];
	preview.showsDimming = [[TGTheme shared] isDark];
	preview.dimming = [wallpaper[@"dimming"] integerValue];
	preview.topText = TGLocalized(@"Apply the wallpaper in this chat.");
	preview.bottomText = TGLocalized(@"Enjoy the view.");
	preview.actionTitles = @[TGLocalized(@"Apply for Me")];
	__weak TGWallpaperPreviewController *weakPreview = preview;
	NSInteger fileId = [wallpaper[@"fileId"] integerValue] ?: [wallpaper[@"thumbFileId"] integerValue];
	if (fileId > 0)
		[[TGMediaStore shared] downloadFile:fileId priority:16 completion:^(NSString *path){
			UIImage *image = path.length ? [UIImage imageWithContentsOfFile:path] : nil;
			if (image)
				dispatch_async(dispatch_get_main_queue(), ^{ weakPreview.image = image; });
		}];
	int64_t chatId = self.chatId;
	preview.onAction = ^(TGWallpaperPreviewController *p, NSInteger index){
		(void)index;
		[p setBusy:YES];
		[[TGMessageStore shared] setChatBackground:chatId wallpaper:@{
			@"backgroundId" : @(backgroundId), @"type" : type,
			@"blurred" : @(p.blurred), @"moving" : @(p.moving),
			@"dimming" : @(p.showsDimming ? p.dimming : 0),
		} onlyForSelf:YES completion:^(BOOL ok, NSString *error){
			[p setBusy:NO];
			if (ok)
				[TGPresent dismissModal:p];
			else
				[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:p.view];
		}];
	};
	[TGPresent presentModal:preview kind:TGModalBare from:self];
}

/// Accept or Reject for an offer on one of this account's gifts, each asked
/// again (official Chat.GiftPurchaseOffer).
- (BOOL)answerGiftOfferOfMessage:(NSDictionary *)m {
	NSDictionary *offer = [m[@"giftOffer"] isKindOfClass:NSDictionary.class] ? m[@"giftOffer"] : nil;
	if (!offer || [m[@"outgoing"] boolValue] || [offer[@"until"] doubleValue] <= [[NSDate date] timeIntervalSince1970])
		return NO;
	int64_t messageId = [m[@"id"] longLongValue];
	NSString *who = self.chatTitle ?: @"";
	int64_t stars = [offer[@"stars"] longLongValue];
	__weak typeof(self) weakSelf = self;
	void (^answer)(BOOL) = ^(BOOL accept){
		[[TGStarsStore shared] processGiftPurchaseOfferMessage:messageId accept:accept completion:^(BOOL ok, NSString *error){
			dispatch_async(dispatch_get_main_queue(), ^{
				if (!ok && weakSelf)
					[TGAlertSheet showMessage:error ?: TGLocalized(@"An error occurred.") title:nil inView:weakSelf.view];
			});
		}];
	};
	[TGAlertSheet showChoices:@[TGLocalized(@"Accept"), TGLocalized(@"Reject")] title:offer[@"gift"]
			 destructiveIndex:1 inView:self.view onChoice:^(NSInteger index){
		if (!weakSelf)
			return;
		if (index == 1) {
			[TGAlertSheet showConfirm:TGPlainText(TGLocalizedFormat(@"Are you sure you want to reject the offer from **%@**?", who))
								title:TGLocalized(@"Reject Offer") action:TGLocalized(@"Reject")
						  destructive:YES inView:weakSelf.view onConfirm:^{ answer(NO); }];
			return;
		}
		// Telegram keeps a part of the price; what is left is said before the sale.
		int64_t share = TGOptionInteger(stars > 0 ? "gift_resale_star_earnings_per_mille" : "gift_resale_gram_earnings_per_mille", 1000);
		int64_t cents = [offer[@"gramCents"] longLongValue];
		NSString *(^worth)(int64_t) = ^NSString *(int64_t perMille){
			int64_t count = stars * perMille / 1000;
			return stars > 0 ? TGLocalizedPluralValue(@"%@ Star", @"%@ Stars", [NSString stringWithFormat:@"%lld", (long long)count], (NSInteger)count)
					: TGServiceTon(cents * perMille / 1000 * 10000000);
		};
		[TGAlertSheet showConfirm:TGPlainText(TGLocalizedFormat(@"Do you want to sell **%1$@** to %2$@ for **%3$@**? You'll receive **%4$@** after fees.",
						offer[@"gift"], who, worth(1000), worth(share)))
							title:TGLocalized(@"Confirm Sale") action:TGLocalized(@"Confirm Sale")
					  destructive:NO inView:weakSelf.view onConfirm:^{ answer(YES); }];
	}];
	return YES;
}

- (BOOL)acceptSuggestionOfMessage:(NSDictionary *)m {
	if ([self answerGiftOfferOfMessage:m])
		return YES;
	NSString *kind = m[@"kind"];
	if ([kind isEqualToString:@"messageSuggestProfilePhoto"]) {
		int32_t fileId = [m[@"suggestedPhotoFileId"] intValue];
		if (fileId > 0) {
			__weak typeof(self) weakSelf = self;
			[TGAlertSheet showConfirm:@"Do you want to set this suggested photo as your profile photo?"
								title:@"Suggested Profile Photo"
							   action:@"Set Photo"
						  destructive:NO
							   inView:self.view
							onConfirm:^{
				[[TGMediaStore shared] downloadFile:fileId priority:16 completion:^(NSString *path){
					if (!path.length) {
						[TGAlertSheet showMessage:@"Could not download the photo."
											title:@"Suggested Profile Photo"
										   inView:weakSelf.view];
						return;
					}
					[[TGProfileStore shared] setProfilePhotoAtPath:path completion:^(BOOL ok){
						[TGSnackbar showInView:weakSelf.view
										  text:(ok ? @"Profile photo updated." : @"Telegram refused that.")
									   seconds:2 onCommit:nil];
					}];
				}];
			}];
			return YES;
		}
	}

	if ([kind isEqualToString:@"messageSuggestBirthdate"]) {
		NSDictionary *bd = [m[@"suggestedBirthdate"] isKindOfClass:NSDictionary.class]
				? m[@"suggestedBirthdate"] : nil;
		NSInteger day = [bd[@"day"] integerValue];
		NSInteger month = [bd[@"month"] integerValue];
		NSInteger year = [bd[@"year"] integerValue];
		if (day > 0 && month > 0) {
			NSString *dateStr = year > 0
					? [NSString stringWithFormat:@"%02ld.%02ld.%ld", (long)day, (long)month, (long)year]
					: [NSString stringWithFormat:@"%02ld.%02ld", (long)day, (long)month];
			__weak typeof(self) weakSelf = self;
			[TGAlertSheet showConfirm:[NSString stringWithFormat:@"Set your birthdate to %@?", dateStr]
								title:TGLocalized(@"Date of Birth")
							   action:TGLocalized(@"Add to My Profile")
						  destructive:NO
							   inView:self.view
							onConfirm:^{
				[[TGProfileStore shared] setBirthdayDay:day month:month year:year
											 completion:^(BOOL ok, NSString *error){
					[TGSnackbar showInView:weakSelf.view
									  text:(ok ? @"Birthdate updated." : (error ?: @"Telegram refused that."))
								   seconds:2 onCommit:nil];
				}];
			}];
			return YES;
		}
	}

	return NO;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	if (indexPath.row < 0 || indexPath.row >= (NSInteger)self.messages.count)
		return;
	NSDictionary *m = self.messages[indexPath.row];
	if (self.chatSearchBar) {
		int64_t msgId = [m[@"id"] longLongValue];
		if (msgId) {
			[self endChatSearch];
			[self showMessageId:msgId gone:@"Message Deleted."];
			return;
		}
	}
	if (self.isEditingMessages) {
		if ([m[@"service"] boolValue])
			return;
		int64_t msgId = [m[@"id"] longLongValue];
		if (msgId) {
			[self toggleMessageSelection:msgId];
		}
		return;
	}
	NSString *kind = m[@"kind"];
	// Beside the bubble is nothing; a file and a photo open only from
	// themselves, and a reply jumps only from its quote.
	TGMessageTapPart part = [self tapPartForRow:indexPath.row];
	if (part == TGMessageTapNone)
		return;

	// A message Telegram refused: the tap is the retry. The hold menu's Retry
	// row stays for anyone who looks for it there.
	int64_t failedId = [m[@"id"] longLongValue];
	TGSendState sendState = [[TGSendStore shared] stateForMessageId:failedId
															 inChat:self.chatId];
	if (sendState == TGSendStateFailed || [m[@"failed"] boolValue]){
		[self retryFailedMessage:m];
		return;
	}

	// A message still going out has an X on its disc: the tap takes it back
	// rather than opening something that is not there yet.
	if ([m[@"sending"] boolValue]){
		[self cancelSendingRow:m];
		return;
	}

	// Official: "Tap to see original text" under an AI Summary.
	if ([m[@"isSummary"] boolValue] && [self showOriginalOfSummary:m])
		return;

	// Official: "Show more" under a part of a rich message loads the rest
	// into the same bubble.
	if ([kind isEqualToString:@"messageRichMessage"] && part != TGMessageTapQuote &&
			[self showMoreOfRichMessage:m])
		return;

	// "Alice pinned a message" leads to that message, as official does.
	if ([kind isEqualToString:@"messagePinMessage"] && [m[@"pinnedMessageId"] longLongValue]){
		[self jumpToReplyById:[m[@"pinnedMessageId"] longLongValue]];
		return;
	}

	// So do a game score, a checklist or poll change, a suggested post's
	// outcome and "set the same wallpaper": each leads to the message it is about.
	if ([m[@"serviceTargetId"] isKindOfClass:[NSNumber class]] && [m[@"serviceTargetId"] longLongValue]){
		[self jumpToReplyById:[m[@"serviceTargetId"] longLongValue]];
		return;
	}

	// Official opens the receipt from "You paid ..." and from the bot's own line.
	if ([kind isEqualToString:@"messagePaymentSuccessful"] || [kind isEqualToString:@"messagePaymentSuccessfulBot"]){
		[TGPresent openController:[[TGPaymentReceiptViewController alloc] initWithChatId:self.chatId
				messageId:[m[@"id"] longLongValue]] from:self];
		return;
	}

	if ([self acceptSuggestionOfMessage:m])
		return;

	// Contact card tap
	if ([kind isEqualToString:@"messageContact"]){
		[self handleContactTapForMessage:m];
		return;
	}

	// Location card tap -> open in Apple Maps
	if ([kind isEqualToString:@"messageLocation"] || [kind isEqualToString:@"messageVenue"] || [kind isEqualToString:@"messageLiveLocation"]){
		double lat = [m[@"lat"] doubleValue];
		double lon = [m[@"lon"] doubleValue];
		if (lat != 0 || lon != 0){
			NSString *title = [m[@"venue"] isKindOfClass:[NSDictionary class]] ? m[@"venue"][@"title"] : nil;
			NSString *urlStr = nil;
			if (title.length){
				NSString *esc = [title stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
				urlStr = [NSString stringWithFormat:@"https://maps.apple.com/?q=%@&ll=%f,%f", esc, lat, lon];
			} else {
				urlStr = [NSString stringWithFormat:@"https://maps.apple.com/?ll=%f,%f", lat, lon];
			}
			[[UIApplication sharedApplication] openURL:[NSURL URLWithString:urlStr]];
			return;
		}
	}

	// A call log entry calls back, which is the only thing anyone wants from
	// one - and a missed call is otherwise a dead end.
	if ([kind isEqualToString:@"messageCall"] && !self.isGroup){
		[TGCallViewController presentForUserId:self.chatId
										  name:self.chatTitle
									  outgoing:YES];
		return;
	}

	// A poll is voted in by tapping an option, which is a button of its own.
	if ([kind isEqualToString:@"messagePoll"])
		return;

	// A reply is unreadable if you cannot get to what it answers.
	// The flattened message stores absent values as NSNull, which answers no
	// number selector - asking it for a long long is what brought the app
	// down on the first tap on a voice note.
	NSNumber *replyTo = [m[@"replyId"] isKindOfClass:NSNumber.class] ? m[@"replyId"] : nil;
	if (replyTo && (part == TGMessageTapQuote || part == TGMessageTapWhole)){
		[self jumpToReplyOf:m];
		return;
	}

	// A theme file is the one document worth opening in place: tapping it
	// applies the theme, the way the official clients do.
	if ([kind isEqualToString:@"messageDocument"] &&
		[TGThemeFile handlesFile:(m[@"docName"] ?: @"")]){
		[self applyThemeFromMessage:m];
		return;
	}

	if ([kind isEqualToString:@"messageDocument"]){
		if (part == TGMessageTapDocument || part == TGMessageTapWhole)
			[self openDocumentMessage:m fromCell:[tableView cellForRowAtIndexPath:indexPath]];
		return;
	}

	// A video note plays where it sits, in its own circle - handing it to the
	// full-screen player turns a two-second glance into a modal screen.
	if ([kind isEqualToString:@"messageVideoNote"]){
		if (self.playingMessageId == [m[@"id"] longLongValue] && self.videoNotePlayer){
			[self togglePlayback];
			return;
		}
		[self playVideoNoteForMessage:m atRow:indexPath.row];
		return;
	}

	// Official: a tap on locked paid media opens its Stars checkout, as the
	// Unlock button on it does.
	if ([kind isEqualToString:@"messagePaidMedia"] || [m[@"paidPreview"] boolValue]){
		[self payInvoiceOfMessage:m];
		return;
	}

	// Official (ChatController openMessage): with no wallet in the app a TON
	// Connect request says so.
	if ([kind isEqualToString:@"messageTonConnectRequest"]){
		[TGSnackbar showInView:self.view text:TGLocalized(@"Wallet is currently unavailable.")
					   seconds:2 onCommit:nil];
		return;
	}

	// 18+ media asks first (official chatAgeRestrictionAlertController); View
	// Anyway takes the veil off for this visit. Official's "Always show 18+
	// media" switch in the same alert is not offered: the alert has no
	// checkbox on iOS 6, and the setting lives in Data and Storage.
	if ([m[@"sensitive"] boolValue] && m[@"id"] && ![self.revealedSpoilers containsObject:m[@"id"]]){
		NSNumber *messageId = m[@"id"];
		__weak typeof(self) weakSelf = self;
		NSString *text = [TGLocalized(@"This media may contain sensitive content suitable only for adults.\nDo you still want to view it?")
				stringByReplacingOccurrencesOfString:@"\n" withString:@" "];
		[TGAlertSheet showConfirm:text
							title:TGLocalized(@"18+ Content")
						   action:TGLocalized(@"View Anyway")
					  destructive:NO
						   inView:self.view
						onConfirm:^{
			TGChatViewController *me = weakSelf;
			if (!me)
				return;
			if (!me.revealedSpoilers)
				me.revealedSpoilers = [NSMutableSet set];
			[me.revealedSpoilers addObject:messageId];
			[me.table reloadData];
		}];
		return;
	}

	// The first tap on a spoiler takes the cover off; the next opens it.
	if ([m[@"hasSpoiler"] boolValue] && m[@"id"] && ![self.revealedSpoilers containsObject:m[@"id"]] &&
		![m[@"viewOnce"] boolValue] && ![m[@"destructSeconds"] integerValue] &&
		![m[@"secretMedia"] boolValue]){
		if (!self.revealedSpoilers)
			self.revealedSpoilers = [NSMutableSet set];
		[self.revealedSpoilers addObject:m[@"id"]];
		[tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationFade];
		return;
	}

	// Text spoilers keep the same bargain for the words: the first tap draws
	// them out from under their plate, and they stay revealed for this visit.
	NSArray *textEntities = m[@"entities"];
	if (TGEntitiesHaveSpoiler(textEntities) && m[@"id"] &&
		![self.revealedSpoilers containsObject:m[@"id"]]) {
		if (!self.revealedSpoilers)
			self.revealedSpoilers = [NSMutableSet set];
		[self.revealedSpoilers addObject:m[@"id"]];
		[tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationFade];
		return;
	}

	// A one-time or timed picture opens alone - no paging to its neighbours -
	// and tells TDLib it was opened, which starts the sender's clock. TDLib
	// then swaps the content for "expired"; the viewer keeps the file it has.
	// A secret chat's GIF goes the same way.
	if (([kind isEqualToString:@"messagePhoto"] || [kind isEqualToString:@"messageVideo"] ||
		 [kind isEqualToString:@"messageAnimation"]) &&
		([m[@"viewOnce"] boolValue] || [m[@"destructSeconds"] integerValue] > 0 ||
		 [m[@"secretMedia"] boolValue])){
		[[TGMessageStore shared] openContentOfMessage:[m[@"id"] longLongValue] inChat:self.chatId];
		[TGMediaViewer presentItems:@[m] startAt:0 inChat:self.chatId isAlbum:NO];
		return;
	}

	// Video and photos share one viewer: it pages between them, which is how
	// every current client shows a chat's media.
	if ([kind isEqualToString:@"messageVideo"] ||
		[kind isEqualToString:@"messageAnimation"] ||
		[kind isEqualToString:@"messagePhoto"] ||
		([m[@"isAlbum"] boolValue] && ![kind isEqualToString:@"messageDocument"])){
		if (part != TGMessageTapPicture && part != TGMessageTapWhole)
			return;
		NSArray *albumMsgs = [m[@"isAlbum"] boolValue] ? m[@"albumMessages"] : nil;
		if (albumMsgs.count) {
			[TGMediaViewer presentItems:albumMsgs
								startAt:0
								 inChat:self.chatId
								isAlbum:YES];
			return;
		}
		NSArray *pool = self.rawMessages.count ? self.rawMessages : self.messages;
		NSInteger targetIdx = [pool indexOfObject:m];
		if (targetIdx == NSNotFound) targetIdx = 0;
		// The picture grows out of its bubble, when the bubble is on screen.
		id tappedCell = [tableView cellForRowAtIndexPath:indexPath];
		UIView *source = [tappedCell isKindOfClass:TGBubbleCell.class]
				? ((TGBubbleCell *)tappedCell).picture : nil;
		[TGMediaViewer presentItems:pool
							startAt:targetIdx
							 inChat:self.chatId
							isAlbum:NO
						   fromView:source];
		return;
	}

	// A track is not a voice note: it belongs to the run of music in this chat
	// and it keeps playing when the app goes away.
	if ([kind isEqualToString:@"messageAudio"]){
		if ([TGMusicPlayer shared].currentMessageId == [m[@"id"] longLongValue]){
			[[TGMusicPlayer shared] togglePlayPause];
			return;
		}
		if (self.voicePlayer)
			[self stopPlayback];
		[[TGMusicPlayer shared] playTracks:self.messages
								   atIndex:indexPath.row
									inChat:self.chatId];
		[self showMusicBar];
		return;
	}

	// Voice notes are Opus, which iOS 7 cannot decode - convert, then play.
	if ([kind isEqualToString:@"messageVoiceNote"]){
		[self playVoiceNoteForMessage:m atRow:indexPath.row];
		return;
	}
}

- (void)showPlaybackFailure {
	[TGAlertSheet showMessage:@"An error occurred." title:nil inView:self.view];
}

- (void)openDocumentMessage:(NSDictionary *)m fromCell:(UITableViewCell *)cell {
	NSArray *albumMsgs = [m[@"isAlbum"] boolValue] ? m[@"albumMessages"] : nil;
	if (albumMsgs.count > 1) {
		NSMutableArray *buttons = [NSMutableArray array];
		for (NSDictionary *doc in albumMsgs) {
			NSString *name = [doc[@"docName"] length] ? doc[@"docName"] : @"Document";
			[buttons addObject:name];
		}
		__weak typeof(self) weakSelf = self;
		[TGAlertSheet showChoices:buttons
							title:@"Open File"
				 destructiveIndex:-1
						   inView:self.view
						 onChoice:^(NSInteger index){
			if (index >= 0 && index < (NSInteger)albumMsgs.count) {
				[weakSelf downloadAndPresentDocument:albumMsgs[(NSUInteger)index] fromCell:cell];
			}
		}];
		return;
	}
	[self downloadAndPresentDocument:m fromCell:cell];
}

/// As official: the first tap fetches the file, a tap while it is on its way
/// stops it, and only a tap on a file that is here opens it.
- (void)downloadAndPresentDocument:(NSDictionary *)doc fromCell:(UITableViewCell *)cell {
	NSNumber *docId = doc[@"docId"];
	if (![docId isKindOfClass:NSNumber.class] || docId.longLongValue <= 0)
		return;
	NSInteger fileId = docId.integerValue;

	if (self.fileFractions[docId]){
		[self.fileFractions removeObjectForKey:docId];
		[[TGMessageStore shared] cancelDownloadOfFile:fileId onlyIfPending:NO];
		[self refreshRowsOfFile:fileId];
		return;
	}

	if (![doc[@"docReady"] boolValue] && ![self.filesReady containsObject:docId]){
		if (!self.fileFractions)
			self.fileFractions = [NSMutableDictionary dictionary];
		self.fileFractions[docId] = @0;
		[self watchFileProgress];
		[self fetchFileOfRow:docId];
		[self refreshRowsOfFile:fileId];
		return;
	}

	__weak typeof(self) weakSelf = self;
	[[TGMessageStore shared] downloadFile:fileId priority:TGDownloadPriorityOnScreen completion:^(NSString *path){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGChatViewController *me = weakSelf;
			if (!me || !path.length)
				return;
			NSURL *url = [NSURL fileURLWithPath:path];
			me.docInteractionController = [UIDocumentInteractionController interactionControllerWithURL:url];
			me.docInteractionController.delegate = (id<UIDocumentInteractionControllerDelegate>)me;
			if (![me.docInteractionController presentPreviewAnimated:YES]) {
				UIView *source = cell ?: me.view;
				CGRect rect = cell ? cell.bounds : CGRectMake(TGHalf(me.view.bounds.size.width), TGHalf(me.view.bounds.size.height), TGMetricHairline, TGMetricHairline);
				// No app here takes the type (an .ipa): the share sheet still sends it on.
				if (![me.docInteractionController presentOpenInMenuFromRect:rect inView:source animated:YES])
					[TGPresent shareItems:@[url] from:me sourceView:source];
			}
		});
	}];
}

- (void)fetchFileOfRow:(NSNumber *)docId {
	__weak typeof(self) weakSelf = self;
	NSDate *asked = [NSDate date];
	[[TGMessageStore shared] downloadFile:docId.integerValue priority:TGDownloadPriorityOnScreen
							   completion:^(NSString *path){
		dispatch_async(dispatch_get_main_queue(), ^{
			TGChatViewController *me = weakSelf;
			if (!me.fileFractions[docId])
				return;
			// The store answers nil when its wait runs out while a large file
			// is still arriving; an earlier nil is Telegram's refusal.
			if (!path.length && -asked.timeIntervalSinceNow >= TGFileWaiterTimeoutSeconds - 1){
				[me fetchFileOfRow:docId];
				return;
			}
			[me.fileFractions removeObjectForKey:docId];
			if (path.length){
				if (!me.filesReady)
					me.filesReady = [NSMutableSet set];
				[me.filesReady addObject:docId];
			}
			[me refreshRowsOfFile:docId.integerValue];
		});
	}];
}

- (void)watchFileProgress {
	__weak typeof(self) weakSelf = self;
	[TGMessageStore shared].onFileProgress = ^(NSInteger fileId, float progress){
		TGChatViewController *me = weakSelf;
		[me showDownloadHUDProgress:progress ofFile:fileId];
		if (!me.fileFractions[@(fileId)])
			return;
		me.fileFractions[@(fileId)] = @(progress);
		[me refreshRowsOfFile:fileId];
	};
}

/// Only the rows on screen, and only their state: reloading the row would
/// rebuild the bubble ten times a second.
- (void)refreshRowsOfFile:(NSInteger)fileId {
	for (TGBubbleCell *cell in self.table.visibleCells){
		if (![cell isKindOfClass:TGBubbleCell.class])
			continue;
		for (UIView *view in cell.bubble.subviews)
			if ([view isKindOfClass:TGFileRow.class] && ((TGFileRow *)view).fileId == fileId)
				[self showFileStateInRow:(TGFileRow *)view
						ready:[self.filesReady containsObject:@(fileId)] sending:NO];
	}
}

- (void)showFileStateInRow:(TGFileRow *)row ready:(BOOL)ready sending:(BOOL)sending {
	NSNumber *fraction = self.fileFractions[@(row.fileId)];
	ready = ready || [self.filesReady containsObject:@(row.fileId)];
	[row showState:(sending || fraction) ? TGFileDiscLoading : ready ? TGFileDiscReady : TGFileDiscRemote
		  progress:fraction.floatValue];
}


@end

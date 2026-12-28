//
// TGChatViewControllerInternal.h - Private class extension for TGChatViewController categories
//
#ifndef TGCHATVIEWCONTROLLERINTERNAL_H
#define TGCHATVIEWCONTROLLERINTERNAL_H

#import "TGChatViewController.h"
#import "TGUI.h"
#import "TGMessageStore.h"
#import "TGVideoNoteViewController.h"
#import "TGRecordBar.h"
#import "TGSheet.h"
#import "TGTheme.h"
#import "TGMessageCard.h"
#import "TGComposerText.h"
#import "TGIcons.h"
#import "TGSnackbar.h"
#import "TGMessageLayout.h"
#import "TGBubbleCell.h"
#import "TGChatCell.h"
#import "TGMediaViewer.h"
#import "TGEmojiPanel.h"
#import "TGStreamingVoicePlayer.h"
#import "TGImageLruCache.h"
#import "TGCustomEmojiStore.h"
@class TGAttachSheet;
@class TGLottieView;
#import "TGSendStore.h"
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreLocation/CoreLocation.h>
#import <AddressBookUI/AddressBookUI.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import "TGStyle.h"

#import "TGChatGeometry.h"
#import "TGChatParityModel.h"
#import "TGUIFormat.h"

static const NSInteger kChatMuteBarTag = 0x9020;
static const NSInteger kChatJoinGroupBarTag = 0x9021;
static const NSInteger kChatUnblockBarTag = 0x9025;
/// The reason Telegram closed a chat on this platform, over its empty table.
static const NSInteger kChatRestrictionTag = 0x9026;
static const NSInteger kChatJoinChannelBarTag = 0x9022;
static const NSInteger kChatDiscussBarTag = 0x9023;
static const NSInteger kChatChannelBottomBarTag = 0x9024;

@class TGMessageStreamStore;

FOUNDATION_EXPORT TGMessageCard *TGChatCardForRow(NSDictionary *m, NSString *chatTitle);

/// The composer's text view. UITextView has no placeholder or enabled flag,
/// and the rest of the chat already speaks those two; the composer class
/// implements them without a second text model.
@class TGFileRow;

@interface UITextView (TGComposerInput)
@property (nonatomic, copy) NSString *placeholder;
@property (nonatomic, assign, getter=isEnabled) BOOL enabled;
/// The bot keyboard's toggle used to ride in a text field's rightView. The
/// composer keeps the same call site by drawing it inside the text view.
@property (nonatomic, strong) UIView *rightView;
@property (nonatomic, assign) UITextFieldViewMode rightViewMode;
@end

/// A TDLib minithumbnail (its base64 "data", or raw bytes) as a picture.
UIImage *TGImageFromMinithumbnail(id mini);

@interface TGChatViewController () <UISearchBarDelegate, CLLocationManagerDelegate, TGEmojiPanelDelegate,
		UIScrollViewDelegate, AVAudioPlayerDelegate, TGStreamingVoicePlayerDelegate,
		ABPeoplePickerNavigationControllerDelegate, UIDocumentInteractionControllerDelegate,
		UIDocumentPickerDelegate, MPMediaPickerControllerDelegate, UIGestureRecognizerDelegate>

@property (nonatomic, strong) UIDocumentInteractionController *docInteractionController;

@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIView *inputBar;
@property (nonatomic, strong) UITextView *input;
@property (nonatomic, strong) UIButton *attachButton;
@property (nonatomic, strong) UIButton *aiButton;
@property (nonatomic, strong) UIImageView *composerWell;
@property (nonatomic, strong) UIImageView *composerBack;
@property (nonatomic, strong) UIView *composerHair;
@property (nonatomic, strong) UIButton *sendButton;
/// The input bar's current height: the old capsule plus whatever the field
/// has grown by. Keyboard and panel shifts read it instead of kInputHeight.
@property (nonatomic, assign) CGFloat composerBarHeight;
@property (nonatomic, strong) NSArray *messages;          // flattened TDLib dicts (may contain grouped album composites)
@property (nonatomic, strong) NSArray *rawMessages;       // raw flattened messages before grouping
@property (nonatomic, strong) TGImageLruCache *images;    // fileId -> UIImage (cap 40)
@property (nonatomic, strong) NSMutableSet *imagesRequested;
@property (nonatomic, strong) TGStreamingVoicePlayer *voicePlayer;
@property (nonatomic, assign) BOOL anchorToBottom;
@property (nonatomic, assign) BOOL isChannel;
@property (nonatomic, assign) BOOL isChannelMember;
@property (nonatomic, assign) BOOL hiddenFromLists;   // the channel is in News only
- (void)newsFromChat:(UIButton *)button;
- (void)applyPostingRightsForGroup:(BOOL)isGroup channel:(BOOL)isChannel member:(BOOL)isMember;
/// The composer's placeholder follows what the next send would do. Silent
/// posting and anonymous admin posting are both allowed states; the field
/// says which one the message will use.
@property (nonatomic, assign) BOOL silentPosting;
/// The animated effect the next send carries (Add an animated effect); 0 none.
@property (nonatomic, assign) int64_t pendingEffectId;
@property (nonatomic, assign) BOOL canBeAnonymous;
@property (nonatomic, strong) NSMutableDictionary *lottiePaths;   // fileId -> path
/// Messages whose premium sticker effect already played in this visit.
@property (nonatomic, strong) NSMutableSet *playedStickerEffects;
/// Slot machines (message ids) that spun this chat visit; they rest on the result.
@property (nonatomic, strong) NSMutableSet *spunSlotMachines;
/// Animation files that have run their one loop since this chat was opened.
@property (nonatomic, strong) NSMutableSet *playedAnimations;
@property (nonatomic, strong) TGImageLruCache *maps;             // messageId -> UIImage (cap 20)
@property (nonatomic, strong) NSMutableSet *mapsRequested;
@property (nonatomic, strong) NSMutableDictionary *quotes;       // messageId -> flattened
@property (nonatomic, strong) NSMutableSet *quotesRequested;
@property (nonatomic, strong) NSDictionary *actionMessage;   // long-pressed
/// TDLib's messageProperties for actionMessage, fetched before its card opens.
@property (nonatomic, strong) NSDictionary *actionProperties;
@property (nonatomic, assign) int64_t actionPropertiesFor;
/// The held message's presentation: the dimmed chat behind it. Official keeps
/// the bubble in place; the cell never moves and the dim is the only view the
/// hold owns.
@property (nonatomic, strong) UIView *holdBackdropView;
/// The held bubble's picture over the blurred chat, and where it came from.
@property (nonatomic, strong) UIImageView *holdLiftView;
@property (nonatomic, assign) CGRect holdLiftOrigin;
/// Bumped for every hold and every dismissal; a late animation completion
/// that no longer matches this belongs to a hold that is gone.
@property (nonatomic, assign) NSInteger holdGeneration;
/// Whether the table was scrolling before the hold pinned it, so a dismiss
/// gives the chat back exactly as it was.
@property (nonatomic, assign) BOOL holdTableWasScrollable;
/// True while the dim is animating away. A second dismiss in that window is
/// the same dismissal, not a new one.
@property (nonatomic, assign) BOOL holdReturning;
@property (nonatomic, assign) int64_t replyToId;
/// The chat the answered message is in when it is not this one, else 0.
/// Setting replyToId clears it.
@property (nonatomic, assign) int64_t replyToChatId;
/// The bot message whose forced reply was already taken, so cancelling it sticks.
@property (nonatomic, assign) int64_t forcedReplyId;             // composing a reply
@property (nonatomic, copy) NSString *replyOptionId;         // the poll answer a reply is about
@property (nonatomic, copy) NSString *replyQuoteText;        // quoted excerpt for reply
@property (nonatomic, assign) NSInteger replyQuotePosition;  // UTF-16 offset in source text
@property (nonatomic, copy) NSArray *replyQuoteEntities;     // sliced entities for quote
/// inputSuggestedPostInfo while a post is being offered to the channel these
/// direct messages belong to; canSuggestPost puts the key for it in the field.
@property (nonatomic, copy) NSDictionary *suggestedOffer;
@property (nonatomic, assign) BOOL canSuggestPost;
- (void)refreshSuggestPostKey;
- (void)offerPost:(NSDictionary *)offer;
- (void)openSuggestedTerms;
@property (nonatomic, assign) int64_t editingId;             // editing instead
@property (nonatomic, strong) UIView *composeBanner;         // "Reply to ..."
@property (nonatomic, strong) UIButton *micButton;
/// NO records a voice note, YES a round video note. A tap on the mic
/// switches the mode; a hold records the selected one.
@property (nonatomic, assign) BOOL videoNoteMode;
/// The wait before the touch turns into a recording, so a short tap can stay
/// a mode switch instead of beginning to write.
@property (nonatomic, strong) NSTimer *recordStartPendingTimer;
@property (nonatomic, assign) CGPoint recordTouchStart;
@property (nonatomic, assign) CGFloat recordDragDeltaX;
@property (nonatomic, assign) BOOL recordLocked;
@property (nonatomic, assign) BOOL recordCancelled;
@property (nonatomic, assign) BOOL recordSendInFlight;
/// YES while the note being recorded was toggled view-once ("1"): one open
/// and it is gone, per Telegram's self destruct immediately.
@property (nonatomic, assign) BOOL recordOnce;
@property (nonatomic, strong) NSDate *recordBeganAt;
@property (nonatomic, assign) BOOL videoNoteOverlayActive;
@property (nonatomic, strong) TGVideoNoteViewController *videoNoteOverlay;
/// The local row a round note shows while it is still being transcoded, and
/// the pending message id TDLib gives it once sendMessage answers.
@property (nonatomic, assign) int64_t pendingNoteRowId;
@property (nonatomic, assign) int64_t pendingNoteRealId;
/// The same line the ring draws: transcode is the first half, upload the
/// second. Voice has no transcode, so its fraction is used as it is.
@property (nonatomic, assign) CGFloat pendingNoteProgress;
/// Set when the local row is cancelled while the transcode has already ended
/// and sendMessage is in flight; the answer is deleted instead of sent.
@property (nonatomic, strong) NSMutableSet *cancelledNoteRows;
- (NSArray *)groupedMessagesFromMessages:(NSArray *)messages;
- (void)resumeGifAutoplayAfterScrolling;
- (void)refreshSendRings;
- (CGFloat)ringProgressForMessage:(NSDictionary *)m;
- (void)cancelSendingRow:(NSDictionary *)m;
// The bar over a chat nobody has spoken to: report spam, add to contacts.
@property (nonatomic, strong) UIView *actionBarView;
@property (nonatomic, strong) UILabel *actionBarLabel;
/// The requests strip closed for this visit (official hides it until the
/// count changes).
@property (nonatomic, assign) NSInteger joinRequestsDismissedAt;
/// When slow mode next lets this account post here (0: no wait known).
@property (nonatomic, assign) NSTimeInterval slowModeUntil;
- (void)refreshSlowModeWait;
/// Following a reply: the quote header is the button; this is where it lands.
- (BOOL)scrollToMessageId:(int64_t)messageId;
- (void)jumpToReplyById:(int64_t)replyId;
- (void)jumpToReplyById:(int64_t)replyId shown:(void (^)(void))shown;
/// The same for reply `m`: when it quotes a part of a long message, the line quoted.
- (void)jumpToReplyOf:(NSDictionary *)m;
/// The story a message answers, in the story viewer.
- (void)openRepliedStoryOf:(NSDictionary *)m;
- (void)openStory:(int32_t)storyId ofChat:(int64_t)chatId;
- (void)refreshActionBar;
- (void)blockActionBarUser;
- (void)playLinkedMessage:(int64_t)messageId;
- (void)openProfile;
- (BOOL)isForumTopic;
- (void)headerHeld:(UILongPressGestureRecognizer *)hold;
- (void)titleHeld:(UILongPressGestureRecognizer *)hold;
@property (nonatomic, strong) UISearchBar *chatSearchBar;
@property (nonatomic, strong) UIView *searchSavedTitleView;
@property (nonatomic, strong) NSArray *searchSavedRightItems;
@property (nonatomic, strong) NSArray *messagesBeforeSearch;
@property (nonatomic, strong) NSTimer *recordTimer;
@property (nonatomic, strong) TGRecordBar *recordPanel;      // shown while holding
/// Bumped on every show, so a hide still sliding knows it has been overtaken.
/// Not the views' tags: the banner finds its labels with viewWithTag:, which
/// also looks at the banner itself.
@property (nonatomic, assign) NSUInteger composeBannerShows;
@property (nonatomic, assign) NSUInteger stickerPanelShows;
@property (nonatomic, strong) UIView *recordLockView;
@property (nonatomic, strong) UIButton *recordCancelButton;
@property (nonatomic, strong) UIButton *recordSendButton;
@property (nonatomic, strong) UIButton *recordPauseButton;
@property (nonatomic, strong) UIButton *recordOnceButton;
@property (nonatomic, strong) UILabel *recordCancelSlideLabel;
@property (nonatomic, assign) int64_t playingMessageId;
/// The other end of the same thing: the history is open to its first message
/// and asking for more only costs a round trip.
@property (nonatomic, strong) TGMessageStreamStore *streamStore;
@property (nonatomic, strong) NSTimer *playbackTimer;
@property (nonatomic, strong) MPMoviePlayerController *videoNotePlayer;
@property (nonatomic, strong) CAShapeLayer *videoNoteProgressLayer;
@property (nonatomic, strong) UIView *playerBar;        // the strip under the header
@property (nonatomic, strong) UIView *playerProgress;   // its line
@property (nonatomic, strong) UIButton *playerToggle;
@property (nonatomic, strong) UIButton *playerSpeed;
/// The speed chosen on the strip. It carries over to the next note in the queue.
@property (nonatomic, assign) float playbackRate;
@property (nonatomic, strong) UIButton *musicPrevious;
@property (nonatomic, strong) UIButton *musicNext;
@property (nonatomic, strong) UILabel *playerLabel;
@property (nonatomic, strong) TGImageLruCache *senderAvatars;   // userId -> UIImage (cap 120)
@property (nonatomic, strong) NSMutableSet *senderAvatarsRequested;
@property (nonatomic, strong) UIView *downloadHUD;
@property (nonatomic, assign) NSInteger downloadingFileId;
/// File id to fraction for the files being fetched from a message, and the
/// ids of those that arrived while the chat was open.
@property (nonatomic, strong) NSMutableDictionary *fileFractions;
@property (nonatomic, strong) NSMutableSet *filesReady;
@property (nonatomic, strong) CLLocationManager *locationManager;
/// The own live location this screen is holding open while it watches the
/// GPS: the message id that gets edited, the period it was sent for, and
/// the marks it is being edited against.
@property (nonatomic, assign) int64_t liveLocationMessageId;
@property (nonatomic, assign) NSInteger liveLocationSeconds;
@property (nonatomic, assign) NSTimeInterval liveLocationSince;
@property (nonatomic, assign) BOOL liveLocationInFlight;
@property (nonatomic, assign) NSInteger liveLocationRestarts;
@property (nonatomic, strong) NSTimer *liveLocationRefreshTimer;
@property (nonatomic, strong) UIImage *fullScreenImage;
@property (nonatomic, strong) UIImageView *wallpaperView;
@property (nonatomic, strong) UIButton *stickerButton;
@property (nonatomic, strong) TGEmojiPanel *stickerPanel;   // emoji, stickers, GIFs
@property (nonatomic, strong) TGMessageLayoutCache *layoutCache;
/// -[TGGroupStore ranksOfChat:] for this group; nil until it answers.
@property (nonatomic, strong) NSDictionary *memberRanks;
- (void)loadMemberRanks;
/// Row heights (CGFloat per row, 0 = not measured yet) for `heightsMessages`
/// while the layout cache's generation, the table width and the font size are
/// the ones they were measured with. Every debounced reloadData asked the
/// height of every row again, and each answer ran the run checks and the
/// layout lookup: ~15% of the main thread scrolling a chat on the iPod touch 4.
@property (nonatomic, strong) NSMutableData *rowHeights;
@property (nonatomic, strong) NSArray *heightsMessages;
@property (nonatomic, assign) NSUInteger heightsGeneration;
@property (nonatomic, assign) CGFloat heightsWidth;
@property (nonatomic, assign) CGFloat heightsFontSize;
/// When the table last moved; rows waiting for a redraw wait for it to stop.
@property (nonatomic, assign) double lastScrollTime;
@property (nonatomic, assign) double pushAnimatingUntil;
/// Text pictures and emoji decodes are held while the table moves.
@property (nonatomic, assign) BOOL backgroundHeld;
- (void)releaseBackgroundWhenStill;
/// lastScrollTime as the last still check saw it (tableStillOrRetry:).
@property (nonatomic, assign) double stillCheckedAt;
/// When that check ran; a late second look does not confirm it.
@property (nonatomic, assign) double stillCheckedWhen;
@property (nonatomic, strong) NSMutableDictionary *gifPaths;       // docId -> local MP4
/// Draft answers of a multiple-answer poll, per message id, before the Vote
/// button sends them all at once.
@property (nonatomic, strong) NSMutableDictionary *pendingPollVotes;
/// Ids of spoiler pictures tapped open in this visit, as official keeps them.
@property (nonatomic, strong) NSMutableSet *revealedSpoilers;
/// The composer's text with its custom emoji ids; follows every edit of self.input.
@property (nonatomic, strong) TGComposerText *composerText;
/// Image view overlays placed over custom emoji fallback glyphs in the composer.
@property (nonatomic, strong) NSMutableArray *composerEmojiViews;
// Chrome (TGChatViewController+Chrome)
@property (nonatomic, assign) int64_t readInboxAtOpen;   // where you had read up to
@property (nonatomic, assign) int64_t unreadFromId;      // the "Unread Messages" bar goes above it
@property (nonatomic, assign) BOOL unreadChecked;
/// The chat's saved newest page is on screen until TDLib's answer replaces it.
@property (nonatomic, assign) BOOL pageFromCache;
/// TDLib answered the first history request (a saved page measured later is dropped).
@property (nonatomic, assign) BOOL historyArrived;
/// TDLib's page is asked for and not on screen yet.
@property (nonatomic, assign) BOOL pageLoading;
/// Ids TDLib says changed, not read again yet; then those read and not drawn.
@property (nonatomic, strong) NSMutableSet *changedIds;
@property (nonatomic, strong) NSMutableSet *staleRowIds;
/// TDLib's first page, waiting for the table to stand still over a saved one.
@property (nonatomic, strong) NSArray *pendingHistoryPage;
@property (nonatomic, assign) BOOL pendingHistoryMeasured;
/// The saved page lacks newer messages and was all read: TDLib's page finds
/// the unread line and scrolls there, as a first load does.
@property (nonatomic, assign) BOOL unreadLeftToTDLib;
/// When the current bottom hold ends (holdBottomWhileMediaSettles).
@property (nonatomic, assign) double anchorToBottomUntil;
- (void)holdBottomWhileMediaSettles;
/// When the screen began to load and whether a page reached it: the open's
/// time to first content, which is what a reader waits for.
@property (nonatomic, assign) double openStart;
@property (nonatomic, assign) BOOL firstPageShown;
@property (nonatomic, strong) UILabel *floatingDate;
@property (nonatomic, strong) UIButton *jumpButton;
@property (nonatomic, strong) UILabel *jumpBadge;
@property (nonatomic, assign) NSInteger newWhileAway;
/// Over the down arrow: jump to the oldest unread reaction, then to the
/// oldest unread poll vote. Each carries its chat counter as a badge.
@property (nonatomic, strong) UIButton *mentionsJumpButton;
@property (nonatomic, assign) NSInteger unreadMentionJumps;
@property (nonatomic, strong) UIButton *reactionsJumpButton;
@property (nonatomic, strong) UIButton *pollVotesJumpButton;
@property (nonatomic, assign) NSInteger unreadReactionJumps;
@property (nonatomic, assign) NSInteger unreadPollVoteJumps;
/// Ids already reported seen for their reactions or votes this visit.
@property (nonatomic, strong) NSMutableSet *unreadMarksSeen;
- (void)refreshUnreadJumps;
- (void)forumTopicChanged:(NSNotification *)note;
- (void)retryFailedMessage:(NSDictionary *)m;
- (void)openMediaOfMessage:(NSDictionary *)m atSeconds:(int32_t)seconds;
- (void)openBankCard:(NSString *)number;
- (void)copyTonAddress:(NSString *)address;
- (void)noteUnreadMarksOfMessage:(NSDictionary *)m;
@property (nonatomic, strong) UIPanGestureRecognizer *replyPanRecognizer;
@property (nonatomic, weak) UITableViewCell *replySwipeCell;
@property (nonatomic, assign) NSInteger replySwipeRow;
@property (nonatomic, strong) UIImageView *replyHint;
@property (nonatomic, strong) NSTimer *typingTimer;
@property (nonatomic, copy) NSString *typingBase;
@property (nonatomic, assign) NSInteger typingStep;
// The three owners of the header subtitle. The resting status is what the
// last-seen answered; the network line shows whenever TDLib is not ready
// (B4 - a chat opened offline used to freeze at "last seen...").
@property (nonatomic, strong) NSString *restingSubtitle;
@property (nonatomic, strong) NSString *networkSubtitle;
- (void)titleSubtitleOwnerChanged:(NSNotification *)note;
@property (nonatomic, strong) NSMutableSet *gifsRequested;
@property (nonatomic, strong) UILabel *titleNameLabel;
@property (nonatomic, strong) UIImageView *titleStatusIcon;
@property (nonatomic, strong) UILabel *titleSubtitleLabel;
/// The message the chat has pinned, so the menu offers Unpin on that one and
/// Pin on every other. Zero when nothing is pinned.
@property (nonatomic, assign) int64_t pinnedMessageId;
@property (nonatomic, assign) int64_t pinnedThumbnailFileId;
@property (nonatomic, strong) NSArray *pinnedMessages;
@property (nonatomic, assign) NSInteger pinnedIndex;
- (void)updatePinnedBannerToCurrentIndex;
/// Scroll to a message, fetching history around it when it is not loaded.
- (void)showMessageId:(int64_t)messageId gone:(NSString *)gone;
- (void)showJumpToDateSheet;
- (void)openCommentsForMessage:(NSDictionary *)m;

// Bots (TGChatViewController+Bots.m)
@property (nonatomic, strong) NSDictionary *replyKeyboard;
@property (nonatomic, strong) UIScrollView *botKeyboardPanel;
@property (nonatomic, strong) UIButton *botKeyboardToggle;
- (void)botButtonTapped:(UIButton *)key;
- (void)refreshReplyKeyboard;
- (void)replyMarkupChanged:(NSNotification *)note;
- (void)hideBotKeyboard;
- (void)applyBotKeyboardTheme;
/// The chat's bot commands and official's "/" key in the field that lists
/// them over the composer.
@property (nonatomic, strong) NSArray *botCommands;
/// The other side of this private chat refuses voice and round messages.
@property (nonatomic, assign) BOOL voiceRestricted;
@property (nonatomic, strong) UIButton *botCommandsToggle;
/// A bot's answer still being written (TGChatViewController+Bots.m):
/// the TGPendingAnswerNotification userInfo, nil when there is none.
@property (nonatomic, copy) NSDictionary *pendingAnswer;
@property (nonatomic, assign) int64_t stoppedAnswerId;
@property (nonatomic, strong) UIButton *stopAnswerButton;
- (void)pendingAnswerArrived:(NSNotification *)note;
- (void)pendingAnswerStopped:(int64_t)draftId;
- (void)dropPendingAnswer;
@property (nonatomic, strong) UIScrollView *botCommandsPanel;
- (void)hideBotCommands;
@property (nonatomic, strong) UIScrollView *inlineBotPanel;
@property (nonatomic, strong) NSArray *inlineBotResults;
@property (nonatomic, assign) int64_t inlineBotQueryId;
@property (nonatomic, strong) NSDictionary *inlineBotButton;
@property (nonatomic, assign) int64_t inlineBotUserId;
@property (nonatomic, copy) NSString *inlineBotName;
@property (nonatomic, strong) NSArray *inlineBotSuggestions;
- (void)checkInlineBotQuery;
- (void)performInlineBotQuery;
- (void)hideInlineBotResults;
- (void)showInlineBotResults:(NSArray *)results
                     queryId:(int64_t)queryId
                      button:(NSDictionary *)button
                   botUserId:(int64_t)botUserId;
- (void)inlineBotResultTapped:(UIButton *)btn;
- (BOOL)botKeyboardShown;
- (void)toggleBotKeyboard;
@property (nonatomic, strong) UIView *pinnedBannerView;
/// The video chat strip above the pinned one; nil when the chat has no call.
@property (nonatomic, strong) UIView *callBarView;
@property (nonatomic, assign) int32_t callBarCallId;
@property (nonatomic, strong) UIView *pinnedBannerHair;
@property (nonatomic, assign) BOOL isEditingMessages;
/// Where the last finger came down on the table. didSelectRowAtIndexPath
/// carries only the row, and a file opened from a tap anywhere on it.
@property (nonatomic, strong) UITapGestureRecognizer *touchRecorder;
@property (nonatomic, assign) CGPoint lastTouchPoint;
@property (nonatomic, assign) BOOL hasTouchPoint;
@property (nonatomic, strong) NSMutableSet *selectedMessageIds;
@property (nonatomic, strong) UIView *editToolbar;
@property (nonatomic, strong) UIButton *editDeleteButton;
@property (nonatomic, strong) UIButton *editCopyButton;
@property (nonatomic, strong) UIButton *editShareButton;
@property (nonatomic, strong) UIButton *editForwardButton;
/// Only while messages are picked for a report.
@property (nonatomic, strong) UIButton *editReportButton;
/// When "typing..." was last reported, so it is sent at most once every
/// four seconds while the composer is being typed into.
@property (nonatomic, assign) NSTimeInterval lastTypingReport;
/// True while the composer is editing a caption rather than a message's
/// text, which is a different request.
@property (nonatomic, assign) BOOL editingIsCaption;
/// True while the photo picker is choosing a replacement for an already
/// sent picture; the pick is an editMessageMedia, not a new message.
@property (nonatomic, assign) BOOL replacingPhoto;
/// The caption the replaced picture has to keep, since the picker may come
/// back long after the menu that named the message closed.
@property (nonatomic, copy) NSString *replacingPhotoCaption;
/// The link the composer has already asked Telegram about, so a second
/// keystroke on the same one does not ask again.
@property (nonatomic, copy) NSString *previewedLink;
/// The player strip's own parts. It is 48 points tall because a track needs
/// its cover, its title and who it is by, which one 36-point line could not
/// hold.
@property (nonatomic, strong) UIImageView *playerArtwork;
@property (nonatomic, strong) UILabel *playerDetail;
@property (nonatomic, strong) UILabel *playerClock;
@property (nonatomic, strong) UIView *playerThumb;
@property (nonatomic, strong) UIButton *playerClose;

@property (nonatomic, strong) UIView *savedTitleView;
@property (nonatomic, strong) UIBarButtonItem *savedRightBarButtonItem;
@property (nonatomic, strong) NSArray *savedRightBarButtonItems;

/// The secret chat behind this chat, 0 when it is not one. Its state is the
/// header subtitle, and updates to it arrive while the chat is open.
@property (nonatomic, assign) NSInteger secretChatId;
/// How far the composer stands above the bottom: the keyboard's, the emoji
/// panel's or the bot keyboard's height, 0 with none. Every layout pass
/// places the bar from it; iOS 7 lays the chat out again after the keyboard
/// arrives, and a pass that put the bar at the bottom hid it behind them.
@property (nonatomic, assign) CGFloat composerLift;
/// The other person in a secret chat: its chat id is not their user id.
@property (nonatomic, assign) int64_t secretUserId;
/// Official's "secret chats" panel while the chat has no messages.
@property (nonatomic, strong) UIView *secretPlaceholder;
/// The token of this chat's live feed (TGMessageStore addListenerForChat:).
@property (nonatomic, strong) id liveListener;
/// Ids of messages that arrived while this screen was covered.
@property (nonatomic, strong) NSMutableArray *readWhenShown;
- (void)refreshSecretState;
- (void)secretScreenshotTaken:(NSNotification *)note;

/// The scheduled queue's size, known when the send was last held, and the
/// picker sheet the hold's "Send At a Time..." opens.
@property (nonatomic, assign) NSInteger scheduledCount;
@property (nonatomic, copy) NSString *suppressedPreviewLink;
@property (nonatomic, strong) UIDatePicker *pickPicker;
@property (nonatomic, strong) UIButton *schedulePrimaryButton;
@property (nonatomic, assign) NSInteger pickRepeatSeconds;
@property (nonatomic, strong) TGSheet *pickSheet;
/// Jump-to-date sheet: the "N messages" line, filled when the count lands.
@property (nonatomic, strong) UILabel *pickCountLabel;
- (void)holdScheduledSheet;
- (void)showSendOptionsSheet;
- (void)openScheduledMessages;
- (void)updateComposerPlaceholder;
- (void)dismissPreviewOrCompose;
- (void)schedulePickerChanged:(UIDatePicker *)picker;
- (void)scheduleWhenOnline:(UIButton *)sender;
- (void)sendHeldText:(NSDictionary *)state;
- (void)sendHeldTextSilently;

- (void)reload;
- (void)showPlaybackFailure;
- (void)inputChanged;
/// Recomputes the field and bar height from the text's line count. The bar
/// grows up to TGMetricComposerMaxLines and the text view scrolls after.
- (void)updateComposerHeightAnimated:(BOOL)animated;
- (void)reportTyping;
- (void)refreshLinkPreview;
- (void)sendImageAlbum:(NSArray *)images;
- (void)offerPaidPhotosIn:(TGAttachSheet *)sheet;
- (void)sendPickedImages:(NSArray *)images caption:(NSString *)caption
				viewOnce:(BOOL)viewOnce seconds:(NSInteger)seconds
				  asFile:(BOOL)asFile hasSpoiler:(BOOL)hasSpoiler;
- (UIImage *)artworkForTrack:(NSDictionary *)m;
- (void)layoutPlayerBarForMusic:(BOOL)music;
- (void)joinChatByInviteLink:(NSString *)link;
- (void)openChatWithPhoneNumber:(NSString *)phone;
- (void)openChatWithUserToken:(NSString *)token;
- (void)presentExternalLink:(NSString *)link;
- (void)openChatWithUsername:(NSString *)username;
/// Opens a TGInternalLinkRoute; NO when the route is nil or has no screen.
- (BOOL)openInternalLinkRoute:(NSDictionary *)route;
- (void)classifyTelegramLink:(NSString *)clean
			  isTelegramHost:(BOOL)isTelegramHost
			isTelegramScheme:(BOOL)isTelegramScheme;
- (void)showExternalLink:(NSString *)link info:(NSDictionary *)info;
- (void)openInstantViewForLink:(NSString *)link;
- (void)openInstantViewForLink:(NSString *)link view:(NSDictionary *)view;
- (void)showLinkChoices:(NSString *)link host:(NSString *)host
				message:(NSMutableString *)message write:(BOOL)write;
- (void)resolveInternalLinkKind:(NSString *)kind value:(NSString *)value
					   original:(NSString *)original
				 isTelegramHost:(BOOL)isTelegramHost
			   isTelegramScheme:(BOOL)isTelegramScheme;
- (void)continueInternalLinkKind:(NSString *)kind value:(NSString *)value
							link:(NSString *)link
				   isTelegramHost:(BOOL)isTelegramHost
				 isTelegramScheme:(BOOL)isTelegramScheme;
- (void)openPlainLink:(NSURL *)url;
- (void)openTelegramLinkByPath:(NSString *)clean
						   url:(NSURL *)u
				isTelegramHost:(BOOL)isTelegramHost
			  isTelegramScheme:(BOOL)isTelegramScheme
						  host:(NSString *)host;
- (void)loadPinnedMessage;
- (void)showPinnedBanner:(NSString *)text;
- (void)showPinnedBanner:(NSString *)text entities:(NSArray *)entities;
- (void)hidePinnedBanner;
- (void)paintPinnedBanner;
- (void)updatePinnedBannerToCurrentIndex;
- (void)rebuildCallBar;
- (void)pinnedCloseTapped;
- (void)pinnedBannerTapped;
- (void)openPinnedMessagesList;
- (void)stopPlayback;
- (void)stopVideoNote;
- (BOOL)showsUnplayedMarkFor:(NSDictionary *)m;
- (void)playVideoNoteForMessage:(NSDictionary *)m atRow:(NSInteger)row;
- (void)playVideoNoteAtPath:(NSString *)path row:(NSInteger)row;
- (void)togglePlayback;
- (void)cyclePlaybackSpeed;
- (void)showMusicBar;
- (void)playVoiceNoteForMessage:(NSDictionary *)m atRow:(NSInteger)row;
- (void)scrollToBottomAnimated:(BOOL)animated;
- (TGBubbleCell *)finalizeCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine;
- (void)promptDeleteMessages:(NSArray *)ids;
- (void)executeDeleteMessages:(NSArray *)ids revoke:(BOOL)revoke;
- (void)updateEditToolbar;
- (void)reloadTableDebounced;
- (void)reloadSpecificMessageId:(int64_t)msgId orFallback:(int64_t)oldId;
- (void)applyPendingHistoryPage;
- (void)applyHistoryPage:(NSArray *)messages cached:(BOOL)cached;
- (void)playOnce:(TGLottieView *)view path:(NSString *)path settled:(BOOL)settled;
- (void)showChannelBottomBar;
- (void)showComposerStandIn:(NSString *)title action:(SEL)action tag:(NSInteger)tag;
- (void)paintInputBar;
- (void)updateStickerButtonIcon;
- (UIImage *)composerBarBackgroundImageForHeight:(CGFloat)height;
- (void)directMessagesFromChat:(UIButton *)sender;
- (void)showViewersOfActionMessage;
- (void)showPublicForwardsOfActionMessage;
- (void)showReactorsOfActionMessage;
- (void)showAuthorOfActionMessage;
- (void)translateActionMessage;
- (void)findQuoteInActionMessage;
- (void)showRecentLocationsInActionMessage;
- (void)pickReplacementPhoto;
- (void)showPlayerBar;
- (void)hidePlayerBar;
- (void)startPlaybackTimer;
- (void)videoNoteEnded;
- (void)applyVideoNoteRate;
- (void)playNextAfterMessage:(int64_t)messageId;
- (NSArray *)commonActionItemsForMessage:(NSDictionary *)m mine:(BOOL)mine heldId:(int64_t)heldId;
- (NSArray *)reactionsWithDefaultFirst:(NSArray *)reactions;
- (void)buildAvatarButton;
- (void)loadChatKindAndChrome;
- (void)downloadAndPresentDocument:(NSString *)path fromCell:(id)cell;

@end

@interface TGChatViewController (Audio)

- (void)updateRecordModeIcon;
- (void)toggleRecordMode;
- (void)recordStart;
- (void)recordFinish;
- (void)sendRecordedNoteOnce:(BOOL)once;
- (void)removeLocalNoteRowWithId:(int64_t)rowId;
- (void)recordPauseToggled;
- (void)toggleRecordOnce;
- (void)recordCancel;
- (void)recordTouchDown:(UIButton *)btn withEvent:(UIEvent *)event;
- (void)recordTouchUp:(UIButton *)btn withEvent:(UIEvent *)event;
- (void)recordTouchCancel;
- (void)recordDrag:(UIButton *)btn withEvent:(UIEvent *)event;
- (void)lockRecording;

@end

@interface TGChatViewController (Actions)

- (void)showActionsForRow:(NSInteger)row;
- (void)showActionsForRow:(NSInteger)row atPoint:(CGPoint)point;
- (void)messageHeld:(UILongPressGestureRecognizer *)hold;
/// Take the lift, the backdrop and the table's scroll state down. Safe to
/// call when nothing is lifted; the hold menu calls it as its dismissal.
- (void)endHoldPresentation;
/// Blur and dim the chat behind `cell`'s bubble and hold a sharp copy of the
/// bubble over it, moved only as far as the menu's room (`above` for the
/// reaction bar, `below` for the card) needs. Returns the rect it lands on -
/// the menu's anchor - or CGRectZero when the cell is not a bubble, in which
/// case the caller keeps the point-anchored menu. `didLift` runs when the
/// copy has landed.
- (CGRect)beginHoldPresentationForCell:(TGBubbleCell *)cell
								 above:(CGFloat)above
								 below:(CGFloat)below
                              didLift:(void (^)(CGRect anchor))didLift;
/// Remove any lift still on screen without its return animation. Used when a
/// new hold replaces one that is still fading, so its backdrop is not baked
/// into the next capture.
- (void)discardHoldPresentation;
- (void)runMessageAction:(NSString *)action;
/// The read/reaction line at the top of the hold card, or nil when official
/// does not put one on this message. Built from the message and the existing
/// getMessageViewers call, never from a cell.
- (UIView *)readSummaryHeaderForMessage:(NSDictionary *)m;
- (void)showReactorsOfMessage:(NSDictionary *)m;
- (void)showReactorsOfMessage:(NSDictionary *)m
						emoji:(NSString *)emoji
				customEmojiId:(int64_t)customEmojiId;
- (void)pickMedia;
- (void)sendCurrentLocation;
- (void)pickContact;
- (void)presentAddContactForMessage:(NSDictionary *)m;

@end

@interface TGChatViewController (Search)

- (void)toggleChatSearch;
- (void)endChatSearch;

@end

@interface TGChatViewController (Effects)
/// A message's effect (messageSendOptions.effect_id) plays once over its
/// bubble per chat visit, on the Full tier like a premium sticker's.
- (void)playMessageEffectIn:(TGBubbleCell *)cell message:(NSDictionary *)m;
- (void)playUnreadReactionOf:(NSDictionary *)m;
@end

@interface TGChatViewController (Payments)
/// getPaymentForm for the message's invoice, then official's Stars sheet.
- (void)payInvoiceOfMessage:(NSDictionary *)m;
/// A video chat card's Join: the group call screen joins on open.
- (void)openVideoChat:(int32_t)groupCallId;
- (void)refreshCallBar;
- (void)groupCallChangedForBar:(NSNotification *)note;
@end

@interface TGChatViewController (TGChatViewTaps)
/// A suggested profile photo or birthdate: set it after one question.
- (BOOL)acceptSuggestionOfMessage:(NSDictionary *)m;
- (void)applyWallpaperOfMessage:(NSDictionary *)m;
@end

@interface TGChatViewController (Bots)
- (void)pressBotButton:(NSDictionary *)button onMessage:(NSDictionary *)m;
/// A game card's Play: the page opens in the app.
- (void)playGameOfMessage:(NSDictionary *)m;
@end

@interface TGChatViewController (RichMessages)
/// A rich message's blocks in the Instant View reader; a partial one asks
/// getFullRichMessage first.
- (BOOL)showMoreOfRichMessage:(NSDictionary *)m;
/// A widget card's Open: the HTML on the Mini App screen.
- (void)openWidgetOfMessage:(NSDictionary *)m;
- (void)openGiveawayOfMessage:(int64_t)messageId giveawayId:(int64_t)giveawayId;
/// Summarize: official's AI Summary block replaces the text in the bubble.
- (void)summarizeMessageRow:(NSDictionary *)m;
/// A tap on a summarized bubble: the original comes back. NO if none.
- (BOOL)showOriginalOfSummary:(NSDictionary *)m;
/// AI summaries in place of the text of the grouped rows.
- (NSArray *)decoratedMessages:(NSArray *)grouped;
@end

@interface TGChatViewController (Translation)
- (BOOL)chatTranslationOffered;
- (NSString *)chatTranslationBarTitle;
- (void)toggleChatTranslation;
- (void)hideChatTranslationBar;
- (NSArray *)translatedMessages:(NSArray *)grouped;
- (void)regroupForTranslation;
@end

@interface TGChatViewController (Input)

- (void)sendTapped;
- (void)pickMessageEffect;
- (void)showFormattingSheet;
- (void)pickDocument;
- (void)pickAudio;
- (void)buildInputBar:(CGRect)b;
- (void)clearComposeState;
- (void)showComposeBanner:(NSString *)text;
- (void)showReplyOptions;
- (void)composeBannerTapped;
/// The strip's two lines as they stand.
- (NSArray *)composeBannerTexts;
/// replyToId for the requests that can only name a message of this chat.
- (int64_t)sameChatReplyToId;
- (void)showComposeBanner:(NSString *)text subtitle:(NSString *)subtitle;
- (void)toggleStickerPanel;
- (void)openStickerPanelTab:(NSString *)name;
- (void)hideStickerPanel;
- (void)attachTapped;
/// Puts the AI screen's result into the field without sending it.
- (void)applyComposerText:(NSString *)text;
- (void)shiftForKeyboardHeight:(CGFloat)height;
- (void)keyboardWillShow:(NSNotification *)note;
- (void)keyboardWillHide:(NSNotification *)note;

@end

@interface TGChatViewController (Media)

- (void)fetchMissingMaps;
- (void)resolveUnknownSenders;
- (void)fetchMissingQuotes;
- (void)fetchMissingImages;
- (void)applyThemeFromMessage:(NSDictionary *)m;
- (UIImage *)avatarForUser:(int64_t)userId name:(NSString *)name;
- (UIImage *)replierFaces:(NSArray *)peerIds;
- (UIImage *)mapCardForLatitude:(double)lat longitude:(double)lon;
- (void)watchFileProgress;
- (void)fetchFileOfRow:(NSNumber *)docId;
- (void)refreshRowsOfFile:(NSInteger)fileId;
- (void)showDownloadHUDProgress:(float)progress ofFile:(NSInteger)fileId;
- (void)beginDownloadHUDForFile:(NSInteger)fileId;
- (void)endDownloadHUD;

@end

@interface TGChatViewController ()

/// Whole-chat translation (TGChatViewController+Translation): on or off,
/// message id -> translated text, and the ids already asked for.
@property (nonatomic, assign) BOOL chatTranslationOn;
@property (nonatomic, strong) NSMutableDictionary *chatTranslations;
@property (nonatomic, strong) NSMutableSet *chatTranslationsAsked;
/// Message id -> AI summary shown in place of its text (+RichMessages).
@property (nonatomic, strong) NSMutableDictionary *chatSummaries;
/// getFullRichMessage answers by message id; the bubble shows them in place.
@property (nonatomic, strong) NSMutableDictionary *richFullMessages;
- (NSDictionary *)actionBarRow;
- (NSArray *)groupedMessagesFromMessages:(NSArray *)rawMessages;

// Layout and cell helpers
- (CGFloat)layoutForwardIn:(TGBubbleCell *)cell message:(NSDictionary *)m width:(CGFloat)width;
/// The final service line: who did it, plus the pinned message quoted when
/// that message is loaded. Layout and cell both draw this one string.
- (NSString *)serviceLineForMessage:(NSDictionary *)m;
- (UIImage *)imageFor:(NSDictionary *)m;
- (void)fetchImageForMessage:(NSDictionary *)m;
- (CGSize)imageSizeFor:(NSDictionary *)m;
- (TGMessageLayout *)layoutForMessage:(NSDictionary *)m atRow:(NSInteger)row;
/// Measures the bodies of `messages` off the main thread, then runs `then`
/// on it: the reloadData after is left with cache hits.
- (void)measureTextsOf:(NSArray *)messages then:(dispatch_block_t)then;
/// YES when the table has stood still long enough to rebuild rows or start
/// held work; otherwise `action` is scheduled to ask again.
- (BOOL)tableStillOrRetry:(SEL)action;
/// The newest page of the chat, shown at its bottom; what was loaded goes.
- (void)loadNewestPage;
/// The page around a message in place of the loaded rows, scrolled to it. A
/// topic answers NO to a message of another one and keeps its rows.
- (void)loadPageAround:(int64_t)messageId then:(void (^)(BOOL found))then;
/// A reply, a pin or a mention can point out of the topic on screen: the whole
/// chat is opened at it. `gone` runs when there is no such message, and at once
/// when the whole chat is what is on screen.
- (void)openWholeChatAt:(int64_t)messageId gone:(dispatch_block_t)gone;
/// Reads these messages again and puts them where they are, the reader's place
/// kept, once the table stands still. For everything that changes a message.
- (void)messagesChanged:(NSSet *)messageIds;
/// The same for what is on screen, for an answer that names no message.
- (void)refreshRowsOnScreen;
/// `change` swaps self.messages; the table is reloaded with the reader's rows
/// where they were on screen.
- (void)reloadKeepingPlace:(dispatch_block_t)change;
/// A message below the loaded rows: loads up to it for a reader at the bottom.
- (void)arrivedPastTheRows:(NSDictionary *)message;
/// The cache key of a message body's picture (TGRenderedLabel, iOS 6).
- (NSString *)bodyRenderKeyFor:(NSDictionary *)m layout:(TGMessageLayout *)layout
						  mine:(BOOL)mine revealed:(BOOL)revealed;
/// Draws the body pictures of the rows next to `row` ahead, off the main thread.
- (void)prefetchBodyTextsAroundRow:(NSInteger)row;
/// Runs: neighbouring bubbles from one sender a few minutes apart.
- (BOOL)runStartsAtRow:(NSInteger)row;
- (BOOL)runEndsAtRow:(NSInteger)row;
- (CGFloat)runHeightChangeAtRow:(NSInteger)row layout:(TGMessageLayout *)layout;
- (UIImage *)ticksForMessage:(NSDictionary *)m white:(BOOL)white;
- (void)applyBakedStampInCell:(TGBubbleCell *)cell
				   plateFrame:(CGRect)plate
					 eyeFrame:(CGRect)eyeFrame
					textFrame:(CGRect)textFrame
				   ticksFrame:(CGRect)ticksFrame
						stamp:(NSString *)stamp
					  message:(NSDictionary *)m
					   isMine:(BOOL)mine;
- (BOOL)continuesAlbumAtRow:(NSInteger)row;
- (BOOL)albumContinuesAfterRow:(NSInteger)row;
- (void)pollOptionTapped:(UIButton *)option;
- (void)checklistTaskTapped:(UIButton *)taskRow;
- (void)pollVoteTapped:(UIButton *)button;
- (void)pollAddOptionTapped:(UIButton *)button;
- (void)checklistAddTaskTapped:(UIButton *)button;
- (void)pollFooterTapped:(UIButton *)button;
/// The card button of a message row: open the person, chat, gift, story, game or giveaway.
- (void)openCard:(TGMessageCard *)card ofMessage:(int64_t)messageId;
/// Puts a custom emoji at the cursor: the field shows its fallback (or its
/// picture on iOS 7+), composerText keeps the id. Called by the emoji panel.
- (void)insertCustomEmoji:(int64_t)emojiId fallback:(NSString *)fallback;
/// Updates invisible fallback ranges and places picture overlays for custom emoji in self.input.
- (void)refreshComposerEmojiOverlay;
- (void)docRowTapped:(UIControl *)sender;
- (void)showFileStateInRow:(TGFileRow *)row ready:(BOOL)ready sending:(BOOL)sending;
- (void)callCellButtonTapped:(UIButton *)btn;
- (void)contactCallButtonTapped:(UIButton *)btn;
- (void)contactAddButtonTapped:(UIButton *)btn;
- (void)videoNoteDiscTapped:(UITapGestureRecognizer *)tap;
- (float)playedFraction;
- (void)voiceDiscTapped:(UITapGestureRecognizer *)tap;
- (void)waveformScrubbed:(UIGestureRecognizer *)gesture;

// Chrome
- (NSArray *)messagesWithSeparators:(NSArray *)grouped;
- (void)noteFirstUnreadIn:(NSArray *)raw;
- (NSInteger)unreadSeparatorRow;
- (void)buildChrome;
- (void)applyChromeTheme:(TGTheme *)theme;
- (void)layoutChrome;
- (void)updateJumpButton;
- (void)layoutUnreadJumps;
- (void)showChatStatistics;
- (void)speakActionMessage;
- (void)updateTitleEmojiStatus;
- (int64_t)quoteAuthorStatusIdFor:(NSDictionary *)m;
- (BOOL)isNearBottom;
- (void)noteArrivedWhileAway;
- (void)chromeDidScroll;
- (void)installSwipeToReply;
- (void)showChatAction:(NSString *)action resting:(NSString *)resting;
- (void)stopChrome;
- (void)sendImage:(UIImage *)image;
- (void)sendImage:(UIImage *)image viewOnce:(BOOL)viewOnce;
- (void)sendImage:(UIImage *)image viewOnce:(BOOL)viewOnce seconds:(NSInteger)seconds;
/// Asks whether the picture or video goes as a normal message or a one-time
/// one before staging the file.
- (void)confirmSendingImage:(UIImage *)image;
- (void)confirmSendingVideoAtPath:(NSString *)path;
- (void)sendVideoAtPath:(NSString *)path viewOnce:(BOOL)viewOnce;

- (BOOL)configureServiceCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine indexPath:(NSIndexPath *)indexPath;
- (BOOL)configureAudioCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine indexPath:(NSIndexPath *)indexPath;
- (BOOL)configureRoundOrStickerCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine;
/// The corners of what lies at `frame` in this row's bubble.
- (TGCornerRadii)cornersAt:(CGRect)frame inBubbleOf:(TGMessageLayout *)layout
					  mine:(BOOL)mine inner:(CGFloat)inner;
- (void)configureMediaForCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout isMine:(BOOL)mine;
- (void)configureReactionChipsForCell:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout;
- (void)reactionChipTapped:(UITapGestureRecognizer *)tap;
- (void)placeStickerEmoji:(TGBubbleCell *)cell message:(NSDictionary *)m inFrame:(CGRect)frame;
- (void)startGifIfWantedIn:(TGBubbleCell *)cell message:(NSDictionary *)m layout:(TGMessageLayout *)layout;

@end

// Cell placers and the sender colour palette live in TGChatGeometry.h.

#endif // TGCHATVIEWCONTROLLERINTERNAL_H

@interface TGChatViewController (TGChatPollOptionMenu)
/// The menu of the poll answer under `point` (table coordinates); NO when the
/// finger is beside them all.
- (BOOL)showPollOptionMenuAtPoint:(CGPoint)point inRow:(NSIndexPath *)path;
- (BOOL)showMenuOfPollOption:(NSInteger)index inMessage:(NSDictionary *)m;
@end

@interface TGChatViewController (TGChatStarReaction)
/// One Star on a message, with a few seconds to undo.
- (void)sendStarToMessage:(int64_t)messageId;
@end

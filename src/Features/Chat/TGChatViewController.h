//
// TGChatViewController - chat message history and composer controller.
//
#import <UIKit/UIKit.h>
#import <AddressBookUI/AddressBookUI.h>

@interface TGChatViewController : UIViewController
    <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate,
     UIImagePickerControllerDelegate, UINavigationControllerDelegate,
     ABUnknownPersonViewControllerDelegate,
     UIGestureRecognizerDelegate>

/// Returns the chatId of the chat controller currently active on screen, or 0.
+ (int64_t)activeChatId;

@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, copy)   NSString *chatTitle;
@property (nonatomic, assign) BOOL isGroup;
@property (nonatomic, assign) int64_t linkedChatId;
@property (nonatomic, assign) int64_t directMessagesChatId;
@property (nonatomic, assign) BOOL hasDirectMessages;
@property (nonatomic, assign) BOOL canManageDirectMessages;
/// Non-zero when this is one topic of a forum supergroup.
@property (nonatomic, assign) int64_t threadId;
/// The topic's forumTopicIcon colour, for its bubble in the bar; 0 is blue.
@property (nonatomic, assign) int32_t topicColour;
/// The message a link opened this chat to show: scrolled to on the first
/// load, fetched around if the first page does not carry it.
@property (nonatomic, assign) int64_t initialMessageId;
/// A link with a time in it (?t=42): the video of that message plays from there.
@property (nonatomic, assign) int32_t initialMediaSeconds;
/// Text a link brings, put in the field when the chat opens; it wins over a
/// saved draft.
@property (nonatomic, copy) NSString *initialText;
/// Set by a report that wants its messages named ("title" and "id" of the
/// reason): the chat opens picking them, and the bar reports instead.
@property (nonatomic, copy) NSDictionary *reportReason;

/// Run the tap handler for a row, without a touch. Used by
/// itglegacy://tap/N so playback and viewers can be exercised remotely.
- (void)simulateTapOnRow:(NSInteger)row;

/// The in-chat search bar opened on a tag the user tapped, collecting the
/// public wall or this account's saved notes.
- (void)toggleChatSearchOpenWithTag:(NSString *)tag;

@property (nonatomic, assign, readonly) BOOL isEditingMessages;
@property (nonatomic, strong, readonly) NSMutableSet *selectedMessageIds;
- (void)enterEditMode;
- (void)exitEditMode;
- (void)toggleMessageSelection:(int64_t)messageId;
- (void)selectMessageAtIndex:(NSInteger)index;
- (void)deleteSelectedMessages;
- (void)executeDeleteMessages:(NSArray *)ids revoke:(BOOL)revoke;
- (void)forwardSelectedMessages;
- (void)reportMessages:(NSArray *)ids title:(NSString *)title optionId:(NSString *)optionId;

/// Opens a community: its chats as a list to pick from (the full community
/// screen in dev builds, where its admin tools live).
+ (void)openCommunity:(int64_t)communityId
		 navigation:(UINavigationController *)navigation
			 inView:(UIView *)view;

- (void)clearMemoryCaches;

/// Opens a link the way a tap on it in a message does.
- (void)handleOpenLink:(NSString *)urlStr;
/// A Telegram link opened from any screen, over `host`.
+ (void)openLink:(NSString *)link from:(UIViewController *)host;

@end

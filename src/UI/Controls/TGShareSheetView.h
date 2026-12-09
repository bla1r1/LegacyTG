//
// TGShareSheetView - opaque iOS 6-12 Forward / Share sheet matching official
// Telegram's Forward screen:
// - Search bar + horizontal folder tabs (All + user folders with unread badges)
// - Full chat-list table (Saved Messages first, pinned tint + pin icon, ticks,
//   dates, snippets) and Contacts tab, plus inline forum topics drill-down
// - Bottom Chats | Contacts switcher in normal mode
// - Comment field (with emoji toggle) + Send (N) with hold options in Select mode
//
#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, TGShareSheetSegment) {
	TGShareSheetSegmentChats = 0,
	TGShareSheetSegmentContacts = 1,
};

@interface TGShareSheetView : UIView

@property (nonatomic, readonly) UISearchBar *searchBar;
@property (nonatomic, readonly) UITextField *commentField;
@property (nonatomic, readonly) UIButton *emojiButton;
@property (nonatomic, readonly) UIButton *sendButton;

@property (nonatomic, copy) void (^onQueryChanged)(NSString *query);
@property (nonatomic, copy) void (^onSelectFolder)(NSInteger folderId);
@property (nonatomic, copy) void (^onSegmentChanged)(TGShareSheetSegment segment);
@property (nonatomic, copy) void (^onTapPeer)(NSDictionary *peer);
@property (nonatomic, copy) void (^onTapTopic)(NSDictionary *topic);
@property (nonatomic, copy) void (^onToggleStartAt)(void);
@property (nonatomic, copy) void (^onToggleEmoji)(void);
@property (nonatomic, copy) void (^onPrimaryAction)(void);
@property (nonatomic, copy) void (^onSendHold)(UIView *sourceView);

- (void)applyTheme;
- (void)setFolders:(NSArray *)folders
	unreadByFolder:(NSDictionary *)unreadByFolder
  selectedFolderId:(NSInteger)folderId;
- (void)setSegment:(TGShareSheetSegment)segment;
- (void)setMultiSelect:(BOOL)multiSelect;
- (void)setPeers:(NSArray *)peers
		 avatars:(NSDictionary *)avatars
	 selectedIds:(NSSet *)selectedIds
	topicByChat:(NSDictionary *)topicTitleByChat;
- (void)setTopics:(NSArray *)topics loading:(BOOL)loading;
- (void)setStartAtTitle:(NSString *)title checked:(BOOL)checked;
- (void)setSelectedCount:(NSUInteger)count copyActionTitle:(NSString *)copyActionTitle;
- (void)setEmojiPanelOpen:(BOOL)open;
- (void)setBottomKeyboardHeight:(CGFloat)keyboardHeight;

@end

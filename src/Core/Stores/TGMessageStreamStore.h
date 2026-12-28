//
// TGMessageStreamStore.h - C++ backed high-performance message stream manager.
//
// Maintains bidirectional chronological message stream with O(1) duplicate
// detection and boundary tracking for chat pagination.
//
#import <Foundation/Foundation.h>

@interface TGMessageStreamStore : NSObject

@property (nonatomic, readonly) NSArray *messages;
@property (nonatomic, readonly) NSUInteger count;
@property (nonatomic, readonly) int64_t oldestMessageId;
@property (nonatomic, readonly) int64_t newestMessageId;

/// Replace all messages with a new initial set (ordered oldest to newest).
- (void)resetWithMessages:(NSArray *)messages;

/// Prepend older messages to the beginning of the stream.
/// Filters out duplicates. Returns number of newly prepended messages.
- (NSUInteger)prependOlderMessages:(NSArray *)older;

/// Append newer messages to the end of the stream.
/// Filters out duplicates. Returns number of newly appended messages.
- (NSUInteger)appendNewerMessages:(NSArray *)newer;

/// Check if a message ID is already present in the stream.
- (BOOL)containsMessageId:(int64_t)msgId;

/// Remove a message by ID.
- (BOOL)removeMessageId:(int64_t)msgId;

/// Messages read again by id (TGMessageStore messagesInChat:), put where the
/// ones they replace are; an NSNull takes its message out. Nothing else moves,
/// so older pages and the reader's place outlive a changed view count.
/// Returns the ids that did change.
- (NSSet *)replaceMessages:(NSArray *)fresh forIds:(NSArray *)ids;

/// YES while the chat may hold messages after the stream's last one: rows were
/// trimmed off the bottom, the chat was opened around an old message, or the
/// network was away. loadNewerInChat clears it when it reaches the end.
@property (nonatomic, assign) BOOL missingNewer;

/// Appends a message that has just arrived. NO when newer ones are missing:
/// put after the last row it would hide the messages between the two.
- (BOOL)appendArrived:(NSDictionary *)message;

/// Trims messages from the newer (bottom) end so count <= limit.
- (NSUInteger)trimNewerToLimit:(NSUInteger)limit;

/// Trims messages from the older (top) end so count <= limit.
- (NSUInteger)trimOlderToLimit:(NSUInteger)limit;

/// Clear the entire stream.
- (void)clear;

// ─── paging ──────────────────────────────────────────────────────────────────
// The stream owns the "is there more" state and the history request; the chat
// view only keeps the table offset around the inserted rows.

@property (nonatomic, readonly) BOOL loadingOlder;
@property (nonatomic, readonly) BOOL reachedStart;
@property (nonatomic, readonly) BOOL loadingNewer;
@property (nonatomic, readonly) BOOL reachedEnd;
/// Pre-upgrade basic group migration metadata (supergroupFullInfo). When set,
/// loadOlderInChat continues into the old basic group once the supergroup hits start.
@property (nonatomic, assign) int64_t upgradedFromBasicGroupId;
@property (nonatomic, assign) int64_t upgradedFromMaxMessageId;

/// Fetches the page before `oldestMessageId`, prepends it and answers whether
/// the stream grew. Runs the completion on the main queue. `threadId` is the
/// chat screen's; a topic is paged by its own messages, 0 is the whole chat.
- (void)loadOlderInChat:(int64_t)chatId thread:(int64_t)threadId limit:(NSInteger)limit
			 completion:(void (^)(BOOL added))completion;

/// The same at the other end, after `newestMessageId`.
- (void)loadNewerInChat:(int64_t)chatId thread:(int64_t)threadId limit:(NSInteger)limit
			 completion:(void (^)(BOOL added))completion;

/// Forgets the boundary flags, e.g. when the chat is opened again.
- (void)resetPaging;

// ─── the flat scalar index ───────────────────────────────────────────────────
// Answered from a contiguous buffer of 88-byte PODs rather than from the
// message dictionaries: no NSNumber unboxing, no objc_msgSend per field.

/// The message id at a position in the stream, or 0 past the end.
- (int64_t)messageIdAtIndex:(NSUInteger)index;

/// Its unix timestamp, or 0 past the end.
- (int32_t)dateAtIndex:(NSUInteger)index;

/// Whether it is ours, false past the end.
- (BOOL)isOutgoingAtIndex:(NSUInteger)index;

/// Where a message id sits in the stream, or NSNotFound.
- (NSUInteger)indexOfMessageId:(int64_t)msgId;

/// Bytes the flat index occupies - what the saving is measured against.
- (NSUInteger)indexByteSize;

@end

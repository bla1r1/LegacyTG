//
// TGUpdateRouter.h - decides what an incoming TDLib object is.
//
// A reply to one of our requests goes to its completion and stops there. A
// real update is batched on the main queue and handed to one handler; the
// coalescer turns the chat/user churn into one rebuild per 100 ms.
//
#import <Foundation/Foundation.h>
#import "TGUpdateBatcher.hpp"

@interface TGUpdateRouter : NSObject

+ (instancetype)shared;

/// Set by TGClient: the object is a real update, not a request reply.
@property (nonatomic, copy) void (^onUpdate)(NSDictionary *obj);
/// The list order changed: at most one call per 100 ms.
@property (nonatomic, copy) void (^onChatsRebuilt)(void);
/// Message-level churn from the coalescer: (chatId, nil, 0).
@property (nonatomic, copy) void (^onMessagesChanged)(int64_t chatId, NSSet *messageIds);

/// Main queue: routes request replies and batches the rest.
- (void)routeBatch:(NSArray *)batch;
/// Main queue: runs `work` as one batch of updates. While a list scrolls it
/// waits (5 s at most), unless `urgent`, which runs what waited first.
- (void)routeUpdates:(void (^)(void))work urgent:(BOOL)urgent;
/// YES when the object was an answer to a pending request.
- (BOOL)deliverResponse:(NSDictionary *)obj;

@property (nonatomic, readonly) TGUpdateCoalescer *coalescer;
@property (nonatomic, assign) BOOL batchingUpdates;
@property (nonatomic, assign) BOOL chatsNeedRebuild;
/// YES while a list scrolls; back to NO runs what waited.
@property (nonatomic, assign) BOOL updatesHeld;

/// Coalesced (100 ms) "messages in these chats changed" batch. userInfo
/// "chatIds" is an NSArray of NSNumber chat ids. Posted from the client side;
/// the message store reposts it under its own name for the screens.
FOUNDATION_EXPORT NSString *const TGMessagesChangedNotification;

/// Marks a chat dirty; one notification per 100 ms batch.
- (void)noteMessagesChangedInChat:(int64_t)chatId;

- (void)reset;

@end

//
// TGUpdateRouter.m - request replies vs real updates, plus coalescing.
//
#import "TGUpdateRouter.h"
#import "TGTransport.h"

@interface TGUpdateRouter ()
@property (nonatomic, strong) TGUpdateCoalescer *coalescer;
/// Blocks, oldest first; nil while nothing waits.
@property (nonatomic, strong) NSMutableArray *heldUpdates;
@end

static const NSTimeInterval kLongestHoldSeconds = 5.0;

NSString *const TGMessagesChangedNotification = @"TGMessagesChangedNotification";

@implementation TGUpdateRouter

+ (instancetype)shared {
	static TGUpdateRouter *router = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		router = [[TGUpdateRouter alloc] init];
		router.coalescer = [[TGUpdateCoalescer alloc] initWithIntervalMs:100];
		__weak TGUpdateRouter *weakSelf = router;
		[router.coalescer setFlushHandler:^(NSSet *dirtyChatIds, NSSet *dirtyUserIds,
											BOOL orderChanged) {
			TGUpdateRouter *me = weakSelf;
			if (!me)
				return;
			if ((orderChanged || dirtyChatIds.count > 0) && me.onChatsRebuilt)
				me.onChatsRebuilt();
		}];
		[router.coalescer setMessagesHandler:^(NSDictionary *messageIdsByChat) {
			TGUpdateRouter *me = weakSelf;
			if (!me || !me.onMessagesChanged)
				return;
			for (NSNumber *chatId in messageIdsByChat)
				me.onMessagesChanged([chatId longLongValue], messageIdsByChat[chatId]);
		}];
	});
	return router;
}

/// Everything held, then `work`, as one batch: the list is rebuilt once, by
/// the coalescer, so a stream of small batches costs ten rebuilds a second.
- (void)runHeldThen:(void (^)(void))work {
	NSArray *held = self.heldUpdates;
	self.heldUpdates = nil;
	self.batchingUpdates = YES;
	for (void (^older)(void) in held)
		older();
	if (work)
		work();
	self.batchingUpdates = NO;

	if (self.chatsNeedRebuild){
		self.chatsNeedRebuild = NO;
		[self.coalescer markOrderDirty];
	}
}

- (void)setUpdatesHeld:(BOOL)held {
	if (_updatesHeld == held)
		return;
	_updatesHeld = held;
	if (!held && self.heldUpdates)
		[self runHeldThen:nil];
}

- (void)routeUpdates:(void (^)(void))work urgent:(BOOL)urgent {
	if (!self.updatesHeld || urgent){
		[self runHeldThen:work];
		return;
	}
	if (!self.heldUpdates){
		self.heldUpdates = [NSMutableArray array];
		// A list popped while it slid never says it stopped, and the app
		// must not go silent for it.
		__weak typeof(self) weakSelf = self;
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(kLongestHoldSeconds * NSEC_PER_SEC)),
				dispatch_get_main_queue(), ^{
			[weakSelf setUpdatesHeld:NO];
		});
	}
	[self.heldUpdates addObject:[work copy]];
}

- (void)routeBatch:(NSArray *)batch {
	NSMutableArray *updates = [NSMutableArray arrayWithCapacity:batch.count];
	for (NSDictionary *obj in batch){
		if (![obj isKindOfClass:NSDictionary.class])
			continue;
		if ([self deliverResponse:obj])
			continue;
		[updates addObject:obj];
	}
	if (!updates.count)
		return;
	[self routeUpdates:^{
		for (NSDictionary *obj in updates){
			if (self.onUpdate)
				self.onUpdate(obj);
		}
	} urgent:NO];
}

- (BOOL)deliverResponse:(NSDictionary *)obj {
	NSString *extra = obj[@"@extra"];
	if (![extra isKindOfClass:NSString.class])
		return NO;
	void (^completion)(NSDictionary *) = [TGTransport shared].pendingRequests[extra];
	if (!completion)
		return NO;
	[[TGTransport shared].pendingRequests removeObjectForKey:extra];
	// A claimed error never reaches the "<<< ERROR" line; without this the
	// log said only "first error" and not which request failed or why.
	if ([obj[@"@type"] isEqualToString:@"error"])
		NSLog(@"TGClient: %@ failed: %@ %@", extra, obj[@"code"], obj[@"message"]);
	completion(obj);
	return YES;
}

- (void)noteMessagesChangedInChat:(int64_t)chatId {
	if (chatId == 0)
		return;
	static NSMutableSet *dirty = nil;
	static BOOL scheduled = NO;
	@synchronized (self){
		if (!dirty)
			dirty = [NSMutableSet set];
		[dirty addObject:@(chatId)];
		if (scheduled)
			return;
		scheduled = YES;
	}
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.1 * NSEC_PER_SEC)),
			dispatch_get_main_queue(), ^{
		NSArray *chatIds = nil;
		@synchronized (self){
			chatIds = dirty.allObjects;
			[dirty removeAllObjects];
			scheduled = NO;
		}
		[[NSNotificationCenter defaultCenter]
				postNotificationName:TGMessagesChangedNotification
							  object:self
							userInfo:@{@"chatIds" : chatIds ?: @[]}];
	});
}

- (void)reset {
	self.batchingUpdates = NO;
	self.chatsNeedRebuild = NO;
	_updatesHeld = NO;
	self.heldUpdates = nil;
	[self.coalescer reset];
}

@end

// vim:ft=objc

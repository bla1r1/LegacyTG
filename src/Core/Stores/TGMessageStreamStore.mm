//
// TGMessageStreamStore.mm - C++ backed high-performance message stream manager.
//
#import "TGMessageStreamStore.h"
#import "TGFlattenedMessage.hpp"
#import "TGMessageStore.h"
#include <vector>
#include <unordered_set>

/// The flat scalar index that runs beside the dictionaries: one 88-byte POD
/// per message, in the same order. Bounds, de-duplication, removal and the
/// scalar accessors read this and never touch an NSDictionary - walking fifty
/// of those, unboxing an NSNumber each time, was the store's whole cost.
///
/// ponytail: the dictionaries stay, because every cell and layout still reads
/// m[@"text"] and friends; replacing those is the rest of the migration, and
/// it is a change to every view in the app rather than to this file.
static TGFlattenedMessage TGIndexFromDictionary(NSDictionary *m) {
	TGFlattenedMessage out;
	TGFlattenedMessageClear(out);
	out.messageId = [m[@"id"] longLongValue];
	out.chatId    = [m[@"chatId"] longLongValue];
	out.senderId  = [m[@"senderId"] longLongValue];
	out.date      = (int32_t)[m[@"date"] longLongValue];
	out.duration  = (int32_t)[m[@"duration"] intValue];
	out.set(TGMessageFlagOutgoing, [m[@"outgoing"] boolValue]);
	out.set(TGMessageFlagEdited,   [m[@"edited"] boolValue]);
	out.set(TGMessageFlagService,  [m[@"service"] boolValue]);
	out.set(TGMessageFlagFailed,   [m[@"failed"] boolValue]);
	out.set(TGMessageFlagUnplayed, [m[@"unplayed"] boolValue]);
	NSString *kind = m[@"kind"];
	out.kind = TGMessageKindFromTypeName(kind.length ? kind.UTF8String : "");
	return out;
}

@interface TGMessageStreamStore () {
	std::vector<id> _messagesVector;
	std::vector<TGFlattenedMessage> _index;
	std::unordered_set<int64_t> _messageIds;
	BOOL _loadingOlder;
	BOOL _reachedStart;
	BOOL _loadingNewer;
	BOOL _reachedEnd;
	BOOL _missingNewer;
	int64_t _arrivedId;      // the newest message turned away by appendArrived:
	NSUInteger _generation;  // a page asked for before a reset is not for this stream
	BOOL _migratingToBasicGroup;
	int64_t _oldestMigratedMessageId;
}
@end

@implementation TGMessageStreamStore

- (instancetype)init {
	self = [super init];
	if (self) {
		_messagesVector.reserve(128);
		_index.reserve(128);
	}
	return self;
}

- (void)clear {
	_messagesVector.clear();
	_index.clear();
	_messageIds.clear();
	[self resetPaging];
}

- (BOOL)loadingOlder { return _loadingOlder; }
- (BOOL)reachedStart { return _reachedStart; }
- (BOOL)loadingNewer { return _loadingNewer; }
- (BOOL)reachedEnd { return _reachedEnd; }

- (void)resetPaging {
	_loadingOlder = NO;
	_reachedStart = NO;
	_loadingNewer = NO;
	_reachedEnd = NO;
	_missingNewer = NO;
	_arrivedId = 0;
	_generation++;
}

- (BOOL)missingNewer { return _missingNewer; }
- (void)setMissingNewer:(BOOL)missing {
	_missingNewer = missing;
	if (missing)
		_reachedEnd = NO;
}

- (BOOL)appendArrived:(NSDictionary *)message {
	if (_missingNewer) {
		_arrivedId = MAX(_arrivedId, (int64_t)[message[@"id"] longLongValue]);
		return NO;
	}
	[self appendNewerMessages:message ? @[message] : @[]];
	return YES;
}

- (NSSet *)replaceMessages:(NSArray *)fresh forIds:(NSArray *)ids {
	NSMutableSet *changed = [NSMutableSet set];
	if (fresh.count != ids.count)
		return changed;   // an error answers with nothing
	for (NSUInteger i = 0; i < ids.count; i++) {
		int64_t messageId = [ids[i] longLongValue];
		NSUInteger at = [self indexOfMessageId:messageId];
		if (at == NSNotFound)
			continue;
		NSDictionary *now = fresh[i];
		if (![now isKindOfClass:NSDictionary.class]) {
			// The rows of the basic group this one grew from have ids of
			// their own, which this chat does not know.
			if (!_migratingToBasicGroup && [self removeMessageId:messageId])
				[changed addObject:ids[i]];
			continue;
		}
		NSDictionary *was = _messagesVector[at];
		// The same id in the old basic group is another message.
		if ([was isEqualToDictionary:now] ||
				(_migratingToBasicGroup && [was[@"date"] longLongValue] != [now[@"date"] longLongValue]))
			continue;
		_messagesVector[at] = now;
		_index[at] = TGIndexFromDictionary(now);
		[changed addObject:ids[i]];
	}
	return changed;
}

- (NSUInteger)count {
	return _messagesVector.size();
}

- (int64_t)oldestMessageId {
	for (const TGFlattenedMessage &entry : _index) {
		if (entry.messageId > 0) return entry.messageId;
	}
	return 0;
}

- (int64_t)newestMessageId {
	for (auto it = _index.rbegin(); it != _index.rend(); ++it) {
		if (it->messageId > 0) return it->messageId;
	}
	return 0;
}

- (BOOL)containsMessageId:(int64_t)msgId {
	if (msgId <= 0) return NO;
	return _messageIds.find(msgId) != _messageIds.end();
}

- (void)resetWithMessages:(NSArray *)messages {
	[self clear];
	if (!messages.count) return;

	_messagesVector.reserve(messages.count);
	_index.reserve(messages.count);
	for (id item in messages) {
		if ([item isKindOfClass:[NSDictionary class]]) {
			int64_t mid = [item[@"id"] longLongValue];
			if (mid > 0) {
				if (_messageIds.find(mid) != _messageIds.end()) {
					continue; // skip duplicate
				}
				_messageIds.insert(mid);
			}
			_messagesVector.push_back(item);
			_index.push_back(TGIndexFromDictionary(item));
		}
	}
}

- (NSUInteger)prependOlderMessages:(NSArray *)older {
	if (!older.count) return 0;

	std::vector<id> toPrepend;
	std::vector<TGFlattenedMessage> indexToPrepend;
	toPrepend.reserve(older.count);
	indexToPrepend.reserve(older.count);

	for (id item in older) {
		if ([item isKindOfClass:[NSDictionary class]]) {
			int64_t mid = [item[@"id"] longLongValue];
			if (mid > 0) {
				if (_messageIds.find(mid) != _messageIds.end()) {
					continue; // skip duplicate
				}
				_messageIds.insert(mid);
			}
			toPrepend.push_back(item);
			indexToPrepend.push_back(TGIndexFromDictionary(item));
		}
	}

	if (toPrepend.empty()) return 0;

	size_t addedCount = toPrepend.size();
	toPrepend.insert(toPrepend.end(), _messagesVector.begin(), _messagesVector.end());
	_messagesVector = std::move(toPrepend);
	indexToPrepend.insert(indexToPrepend.end(), _index.begin(), _index.end());
	_index = std::move(indexToPrepend);

	return addedCount;
}

- (NSUInteger)appendNewerMessages:(NSArray *)newer {
	if (!newer.count) return 0;

	NSUInteger addedCount = 0;
	for (id item in newer) {
		if ([item isKindOfClass:[NSDictionary class]]) {
			int64_t mid = [item[@"id"] longLongValue];
			if (mid > 0) {
				if (_messageIds.find(mid) != _messageIds.end()) {
					continue; // skip duplicate
				}
				_messageIds.insert(mid);
			}
			_messagesVector.push_back(item);
			_index.push_back(TGIndexFromDictionary(item));
			addedCount++;
		}
	}

	return addedCount;
}

- (BOOL)removeMessageId:(int64_t)msgId {
	if (msgId <= 0) return NO;
	auto idIt = _messageIds.find(msgId);
	if (idIt == _messageIds.end()) return NO;
	_messageIds.erase(idIt);

	for (size_t i = 0; i < _index.size(); i++) {
		if (_index[i].messageId != msgId)
			continue;
		_messagesVector.erase(_messagesVector.begin() + (long)i);
		_index.erase(_index.begin() + (long)i);
		return YES;
	}
	return NO;
}

- (NSUInteger)trimNewerToLimit:(NSUInteger)limit {
	if (limit == 0 || _messagesVector.size() <= limit) return 0;
	size_t removed = _messagesVector.size() - limit;
	for (size_t i = limit; i < _messagesVector.size(); i++) {
		int64_t mid = _index[i].messageId;
		if (mid > 0) _messageIds.erase(mid);
	}
	_messagesVector.resize(limit);
	_index.resize(limit);
	self.missingNewer = YES;
	return removed;
}

- (NSUInteger)trimOlderToLimit:(NSUInteger)limit {
	if (limit == 0 || _messagesVector.size() <= limit) return 0;
	size_t removed = _messagesVector.size() - limit;
	for (size_t i = 0; i < removed; i++) {
		int64_t mid = _index[i].messageId;
		if (mid > 0) _messageIds.erase(mid);
	}
	_messagesVector.erase(_messagesVector.begin(), _messagesVector.begin() + (long)removed);
	_index.erase(_index.begin(), _index.begin() + (long)removed);
	_reachedStart = NO;
	return removed;
}

#pragma mark - flat index

- (int64_t)messageIdAtIndex:(NSUInteger)index {
	return (index < _index.size()) ? _index[index].messageId : 0;
}

- (int32_t)dateAtIndex:(NSUInteger)index {
	return (index < _index.size()) ? _index[index].date : 0;
}

- (BOOL)isOutgoingAtIndex:(NSUInteger)index {
	return (index < _index.size()) &&
			_index[index].has(TGMessageFlagOutgoing);
}

- (NSUInteger)indexOfMessageId:(int64_t)msgId {
	if (msgId > 0) {
		for (size_t i = 0; i < _index.size(); i++) {
			if (_index[i].messageId == msgId)
				return i;
		}
	}
	return NSNotFound;
}

- (NSUInteger)indexByteSize {
	return _index.size() * sizeof(TGFlattenedMessage);
}

- (NSArray *)messages {
	if (_messagesVector.empty()) return @[];
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:_messagesVector.size()];
	for (id item : _messagesVector) {
		[out addObject:item];
	}
	return out;
}


- (void)loadOlderInChat:(int64_t)chatId thread:(int64_t)threadId limit:(NSInteger)limit
			 completion:(void (^)(BOOL added))completion {
	if (_loadingOlder || _reachedStart){
		if (completion) completion(NO);
		return;
	}
	int64_t targetChat = _migratingToBasicGroup ? self.upgradedFromBasicGroupId : chatId;
	int64_t from = _migratingToBasicGroup ? _oldestMigratedMessageId : self.oldestMessageId;
	if (!from){
		_reachedStart = YES;
		if (completion) completion(NO);
		return;
	}
	_loadingOlder = YES;
	NSUInteger generation = _generation;
	[[TGMessageStore shared] historyForChat:targetChat thread:threadId fromMessageId:from offset:0 limit:limit
								 completion:^(NSArray *older){
		dispatch_async(dispatch_get_main_queue(), ^{
			if (generation != _generation) {
				if (completion) completion(NO);
				return;
			}
			_loadingOlder = NO;
			// Known only once the chat's full info is here, which can be after
			// the page was asked for. A topic has nothing before the upgrade.
			BOOL hasBasicGroup = !threadId && self.upgradedFromBasicGroupId != 0 && self.upgradedFromMaxMessageId > 0;
			if (!older.count){
				if (!_migratingToBasicGroup && hasBasicGroup) {
					_migratingToBasicGroup = YES;
					_oldestMigratedMessageId = self.upgradedFromMaxMessageId + 1;
					[self loadOlderInChat:chatId thread:threadId limit:limit completion:completion];
					return;
				}
				_reachedStart = YES;
				if (completion) completion(NO);
				return;
			}
			if (_migratingToBasicGroup) {
				int64_t minId = [older.firstObject[@"id"] longLongValue];
				if (minId > 0) _oldestMigratedMessageId = minId;
			}
			NSUInteger added = [self prependOlderMessages:older];
			if (!added && !_migratingToBasicGroup) {
				if (hasBasicGroup) {
					_migratingToBasicGroup = YES;
					_oldestMigratedMessageId = self.upgradedFromMaxMessageId + 1;
					[self loadOlderInChat:chatId thread:threadId limit:limit completion:completion];
					return;
				}
				_reachedStart = YES;
			} else if (!added) {
				_reachedStart = YES;
			}
			if (completion) completion(added > 0);
		});
	}];
}

- (void)loadNewerInChat:(int64_t)chatId thread:(int64_t)threadId limit:(NSInteger)limit
			 completion:(void (^)(BOOL added))completion {
	if (_loadingNewer || _reachedEnd){
		if (completion) completion(NO);
		return;
	}
	int64_t from = self.newestMessageId;
	if (!from){
		_reachedEnd = YES;
		if (completion) completion(NO);
		return;
	}
	_loadingNewer = YES;
	NSUInteger generation = _generation;
	int64_t arrivedBefore = _arrivedId;
	[[TGMessageStore shared] historyForChat:chatId thread:threadId fromMessageId:from offset:-limit limit:limit
								 completion:^(NSArray *newer){
		dispatch_async(dispatch_get_main_queue(), ^{
			if (generation != _generation) {
				if (completion) completion(NO);
				return;
			}
			_loadingNewer = NO;
			NSUInteger added = [self appendNewerMessages:newer];
			// A short page is not the end: TDLib picks the batch size itself.
			// Nothing new is, unless a message arrived while it was asked.
			if ([self containsMessageId:_arrivedId] || (!added && _arrivedId == arrivedBefore)) {
				_reachedEnd = YES;
				_missingNewer = NO;
				_arrivedId = 0;
			}
			if (completion) completion(added > 0);
		});
	}];
}

@end

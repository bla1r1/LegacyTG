//
// TGMessageModel.m - see TGMessageModel.h.
//
#import "TGMessageModel.h"

@implementation TGMessageModel {
	NSDictionary *_extra;
	NSArray *_allKeys;
}

enum {
	TGFieldId = 1, TGFieldSenderId, TGFieldDate, TGFieldViewCount, TGFieldReplyCount,
	TGFieldOutgoing, TGFieldService, TGFieldEdited, TGFieldChannelPost, TGFieldCanComment,
	TGFieldKind, TGFieldText, TGFieldEntities, TGFieldReactionGroups, TGFieldSending,
};

/// The keys kept in ivars, in the enum's order.
static NSArray *TGMessageHotKeys(void) {
	static NSArray *keys;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		keys = @[@"id", @"senderId", @"date", @"viewCount", @"replyCount",
				@"outgoing", @"service", @"edited", @"channelPost", @"canComment",
				@"kind", @"text", @"entities", @"reactionGroups", @"sending"];
	});
	return keys;
}

/// Which ivar holds `key`, 0 for none. One lookup: compared with the 15 keys in
/// turn, a key that is not among them cost 15 string compares, and a page of
/// history asks thousands of times.
static NSInteger TGMessageField(NSString *key) {
	static CFMutableDictionaryRef fields;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		fields = CFDictionaryCreateMutable(NULL, 0, &kCFTypeDictionaryKeyCallBacks, NULL);
		NSInteger field = 0;
		for (NSString *hot in TGMessageHotKeys())
			CFDictionarySetValue(fields, (__bridge const void *)hot, (const void *)++field);
	});
	return (NSInteger)CFDictionaryGetValue(fields, (__bridge const void *)key);
}

- (instancetype)initWithDictionary:(NSDictionary *)dict {
	if (![dict isKindOfClass:NSDictionary.class])
		return nil;
	self = [super init];
	if (self) {
		_messageId   = [dict[@"id"] longLongValue];
		_senderId    = [dict[@"senderId"] longLongValue];
		_date        = [dict[@"date"] intValue];
		_viewCount   = [dict[@"viewCount"] intValue];
		_replyCount  = [dict[@"replyCount"] intValue];
		_outgoing    = [dict[@"outgoing"] boolValue];
		_service     = [dict[@"service"] boolValue];
		_edited      = [dict[@"edited"] boolValue];
		_channelPost = [dict[@"channelPost"] boolValue];
		_canComment  = [dict[@"canComment"] boolValue];
		_sending     = [dict[@"sending"] boolValue];
		_kind        = [dict[@"kind"] isKindOfClass:NSString.class] ? [dict[@"kind"] copy] : @"";
		_text        = [dict[@"text"] isKindOfClass:NSString.class] ? [dict[@"text"] copy] : @"";
		_entities    = [dict[@"entities"] isKindOfClass:NSArray.class] ? dict[@"entities"] : @[];
		_reactionGroups = [dict[@"reactionGroups"] isKindOfClass:NSArray.class] ? dict[@"reactionGroups"] : @[];

		NSMutableDictionary *rest = [NSMutableDictionary dictionaryWithCapacity:dict.count];
		[dict enumerateKeysAndObjectsUsingBlock:^(id key, id obj, BOOL *stop) {
			if (![key isKindOfClass:NSString.class] || !TGMessageField(key))
				rest[key] = obj;
		}];
		_extra = [rest copy];
	}
	return self;
}

- (NSUInteger)count {
	return _extra.count + (_sending ? 15 : 14);
}

- (id)objectForKey:(id)aKey {
	if (![aKey isKindOfClass:NSString.class])
		return nil;
	switch (TGMessageField(aKey)) {
	case TGFieldId: return @(_messageId);
	case TGFieldSenderId: return @(_senderId);
	case TGFieldDate: return @(_date);
	case TGFieldViewCount: return @(_viewCount);
	case TGFieldReplyCount: return @(_replyCount);
	case TGFieldOutgoing: return @(_outgoing);
	case TGFieldService: return @(_service);
	case TGFieldEdited: return @(_edited);
	case TGFieldChannelPost: return @(_channelPost);
	case TGFieldCanComment: return @(_canComment);
	case TGFieldKind: return _kind;
	case TGFieldText: return _text;
	case TGFieldEntities: return _entities;
	case TGFieldReactionGroups: return _reactionGroups;
	case TGFieldSending: return _sending ? @YES : nil;
	default: return _extra[aKey];
	}
}

- (NSEnumerator *)keyEnumerator {
	if (!_allKeys) {
		NSMutableArray *keys = [TGMessageHotKeys() mutableCopy];
		if (!_sending)
			[keys removeLastObject];
		[keys addObjectsFromArray:_extra.allKeys];
		_allKeys = [keys copy];
	}
	return [_allKeys objectEnumerator];
}

- (id)copyWithZone:(NSZone *)zone {
	return self;
}

@end

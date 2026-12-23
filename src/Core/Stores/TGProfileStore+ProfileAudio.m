//
// TGClient+ProfileAudio.m - the list, its order, and the add/remove calls.
//
#import "TGProfileStore.h"
#import "TGErrorText.h"
#import "TGClient.h"
#import "TGClientInternal.h"

static NSString *TGProfileAudioError(NSDictionary *result) {
	if (![result[@"@type"] isEqualToString:@"error"])
		return nil;
	return TGErrorTextFromTDError(result);
}

/// One audio object flattened for a row. The player needs the file id and a
/// title; the row shows the performer and the length as its second line.
@implementation TGProfileStore (ProfileAudio)

- (void)profileAudiosForUser:(int64_t)userId
                      offset:(NSInteger)offset
                       limit:(NSInteger)limit
                  completion:(void (^)(NSArray *, NSInteger, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type" : @"getUserProfileAudios",
		@"user_id" : @(userId),
		@"offset" : @(offset),
		@"limit" : @(limit),
	} completion:^(NSDictionary *result){
		NSString *error = TGProfileAudioError(result);
		if (error){
			if (completion)
				completion(@[], 0, error);
			return;
		}
		NSMutableArray *rows = [NSMutableArray array];
		NSArray *audios = result[@"audios"];
		if ([audios isKindOfClass:NSArray.class])
			for (NSDictionary *audio in audios){
				NSDictionary *row = TGProfileAudioRow(audio);
				if (row)
					[rows addObject:row];
			}
		if (completion)
			completion(rows, [result[@"total_count"] integerValue], nil);
	}];
}

- (void)addProfileAudioAtPath:(NSString *)path
                        title:(NSString *)title
                    performer:(NSString *)performer
                     duration:(NSInteger)duration
                   completion:(void (^)(BOOL, NSString *))completion {
	if (!path.length){
		if (completion)
			completion(NO, @"No audio file to add.");
		return;
	}
	NSDictionary *input = @{
		@"@type" : @"inputAudio",
		@"audio" : @{@"@type" : @"inputFileLocal", @"path" : path},
		@"album_cover_thumbnail" : [NSNull null],
		@"duration" : @(duration),
		@"title" : title ?: @"",
		@"performer" : performer ?: @"",
	};
	[[TGClient shared] request:@{@"@type" : @"addProfileAudio", @"audio" : input}
	   completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileAudioError(result) == nil,
					   TGProfileAudioError(result));
	}];
}

/// A track Telegram already has, met in a story: nothing is uploaded.
static NSDictionary *TGProfileKnownAudio(NSDictionary *music) {
	return @{
		@"@type" : @"inputAudio",
		@"audio" : @{@"@type" : @"inputFileId", @"id" : music[@"fileId"] ?: @0},
		@"album_cover_thumbnail" : [NSNull null],
		@"duration" : music[@"duration"] ?: @0,
		@"title" : music[@"title"] ?: @"",
		@"performer" : music[@"performer"] ?: @"",
	};
}

- (void)saveStoryMusic:(NSDictionary *)music toProfile:(BOOL)toProfile
			completion:(void (^)(BOOL, NSString *))completion {
	NSDictionary *audio = TGProfileKnownAudio(music);
	NSDictionary *request = toProfile ? @{@"@type" : @"addProfileAudio", @"audio" : audio} : @{
		@"@type" : @"sendMessage",
		@"chat_id" : [TGClient shared].me[@"id"] ?: @0,
		@"input_message_content" : @{@"@type" : @"inputMessageAudio", @"audio" : audio, @"caption" : [NSNull null]},
	};
	[[TGClient shared] request:request completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileAudioError(result) == nil, TGProfileAudioError(result));
	}];
}

- (void)removeProfileAudioFileId:(NSInteger)fileId
                     completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type" : @"removeProfileAudio",
		@"file_id" : @(fileId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileAudioError(result) == nil,
					   TGProfileAudioError(result));
	}];
}

- (void)setProfileAudioFileId:(NSInteger)fileId
                  afterFileId:(NSInteger)afterFileId
                   completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{
		@"@type" : @"setProfileAudioPosition",
		@"file_id" : @(fileId),
		@"after_file_id" : @(afterFileId),
	} completion:^(NSDictionary *result){
		if (completion)
			completion(TGProfileAudioError(result) == nil,
					   TGProfileAudioError(result));
	}];
}

- (void)isProfileAudioFileId:(NSInteger)fileId
                  completion:(void (^)(BOOL, NSString *))completion {
	[[TGClient shared] request:@{@"@type" : @"isProfileAudio", @"file_id" : @(fileId)}
	   completion:^(NSDictionary *result){
		NSString *error = TGProfileAudioError(result);
		if (completion)
			completion(error == nil, error);
	}];
}

@end

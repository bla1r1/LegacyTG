//
// TGUpdateHandlers.h - the update switch, out of TGClient.
//
#import <Foundation/Foundation.h>
#import "TGNativeBridge.h"
#import "TGClientTypes.h"

@class TGClient;

@interface TGUpdateHandlers : NSObject

+ (instancetype)shared;

/// Set by TGClient before dispatch; the handlers read and write its caches.
@property (nonatomic, weak) TGClient *client;

- (void)handleUpdate:(NSDictionary *)obj;
- (void)handleNativeEvent:(int32_t)typeId requestId:(uint64_t)requestId data:(const void *)data;
- (BOOL)handleNativeFilesEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (BOOL)handleNativeNotificationsEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (BOOL)handleNativeStoriesEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (BOOL)handleNativeAccountEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (BOOL)handleNativeMiscEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (BOOL)handleNativeChatsEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (BOOL)handleNativeCoreEvent:(TGNativeTypeId)typeId data:(const void *)data;
- (NSMutableDictionary *)ensureChatRowForId:(int64_t)chatId;
- (void)finishChatRowUpdate:(int64_t)chatId;

@end

@interface TGUpdateHandlers (NativeHelpers)
/// Says so when an option has just given News to this account or taken it away.
- (void)noteOptionChangedFromOffered:(BOOL)wasOffered;
- (void)applyConnectionState:(TGConnectionState)state text:(NSString *)text;
- (void)applyUnreadMessageCount:(NSInteger)count isMainList:(BOOL)mainList;
- (void)applyFileUpdateId:(NSInteger)fid
             expectedSize:(double)expected
      isDownloadingActive:(BOOL)dlActive
           downloadedSize:(double)got
   isDownloadingCompleted:(BOOL)dlDone
                localPath:(NSString *)path
        isUploadingActive:(BOOL)ulActive
             uploadedSize:(double)uploaded
               legacyFile:(NSDictionary *)file;
@end

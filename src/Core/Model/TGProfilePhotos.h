//
// TGProfilePhotos.h - the photo history of a person, a group or a channel,
// flattened from td_api's chatPhoto records.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// One chatPhoto as "photoId" (to delete it by), "fileId" (the smallest size,
/// for a tile), "bigFileId" (the largest) and "date". nil without an id or a
/// file to draw.
NSDictionary *TGProfilePhotoFrom(NSDictionary *chatPhoto);

/// What a new picture is sent as: an MP4 is a video avatar, a TGStickerPhoto
/// string an emoji or sticker on a fill, anything else a still JPEG. The clip is
/// cut and cropped before it comes here.
NSDictionary *TGInputChatPhoto(NSString *path);

/// The name of a video avatar's file. It carries the cover frame (seconds from
/// the cut's start), so the picker still hands over one path.
NSString *TGAvatarMovieName(NSString *unique, double cover);

/// An emoji ("emojiId") or a sticker ("setId", "stickerId") on one to four
/// 0xRRGGBB colours, as the string the picker hands over in place of a path.
NSString *TGStickerPhoto(NSDictionary *pick, NSArray *colours);
BOOL TGIsStickerPhoto(NSString *path);

/// The stickers of a `stickers` answer an avatar can be made of: "emojiId" or
/// "setId" + "stickerId", with "thumbId" and "emoji" to draw them by.
NSArray *TGAvatarStickers(NSDictionary *stickers);

/// Photos in the order the profile pages them: the one only this account sees
/// (personal_photo) first, then the history newest first, then the one shown
/// to people who may not see the rest (public_photo). `current` (full info
/// `photo`) is added when the history does not have it. No photo comes twice.
NSArray *TGProfilePhotoHistory(NSDictionary *fullInfo, NSArray *history);

/// The chatPhotos set by the messages of a searchMessagesFilterChatPhoto
/// answer; a group or a channel has no other history.
NSArray *TGProfilePhotosInMessages(NSArray *messages);

#ifdef __cplusplus
}
#endif

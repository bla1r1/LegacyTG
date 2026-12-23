//
// TGAttachSheet - Telegram's attach sheet: a grid of the newest photos to tick
// and send, a camera tile in front of them, and a row of the other kinds of
// attachment along the bottom.
//
#import "TGSheet.h"

typedef NS_ENUM(NSInteger, TGAttachChoice) {
	TGAttachChoiceGallery = 0,
	TGAttachChoiceLocation,
	TGAttachChoiceContact,
	TGAttachChoiceChecklist,
	TGAttachChoiceQuickReply,
	/// The stake dice panel and the ephemeral composer do not attach a file;
	/// they open a screen of their own at the end of the same row.
	TGAttachChoiceDice,
	TGAttachChoiceEphemeral,
	TGAttachChoiceDocument,
	TGAttachChoiceAudio,
	/// The first tile of the grid. Last in the enum so the values the strip
	/// maps to its tiles keep their numbers.
	TGAttachChoiceCamera,
	TGAttachChoicePoll,
	/// official's Article: the rich text editor
	TGAttachChoiceArticle
};

@interface TGAttachSheet : TGSheet

/// Called with a full-size picture when exactly one tile was ticked.
@property (nonatomic, copy) void (^onPhoto)(UIImage *image);

/// Called instead of `onPhoto` when set, carrying the separate timer button's choice.
@property (nonatomic, copy) void (^onPhotoWithTimer)(UIImage *image, BOOL viewOnce, NSInteger seconds);

/// Several pictures at once, in the order they were ticked. A tap on a tile
/// ticks and unticks it; the Send button takes the place of the bottom row
/// while anything is ticked.
@property (nonatomic, copy) void (^onPhotos)(NSArray *images);
/// Rich send callback carrying caption, self-destruct timer, "as file"
/// (uncompressed) and "hide with spoiler" options. When set, takes precedence over onPhoto/onPhotos.
@property (nonatomic, copy) void (^onSendSelection)(NSArray *images, NSString *caption,
		BOOL viewOnce, NSInteger seconds, BOOL asFile, BOOL hasSpoiler);
/// A channel that may sell its media: the options offer a price, and photos
/// with one go here.
@property (nonatomic, assign) BOOL allowsPaid;
@property (nonatomic, copy) void (^onSendPaid)(NSArray *images, NSString *caption, NSInteger stars);
@property (nonatomic, copy) void (^onChoice)(TGAttachChoice choice);
/// A secret chat cannot carry a poll; official leaves the row out there.
@property (nonatomic, assign) BOOL hidesPoll;
/// Only 1-to-1 chats (positive chatId) allow View Once / self-destruct media.
@property (nonatomic, assign) BOOL allowsSelfDestruct;
@property (nonatomic, copy) NSArray *attachmentBots;
@property (nonatomic, copy) void (^onAttachmentBot)(NSDictionary *bot);

/// Covers `view` with a dimmed backdrop and slides the sheet up from the
/// bottom, both TGSheet's. The photos are read once the slide is over, so
/// the sheet is not held up by the library.
+ (TGAttachSheet *)showInView:(UIView *)view;

@end

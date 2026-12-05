//
// TGGiftCollectionPages.h - the two pages behind a gift collection: ticking the
// gifts that go into it, and the order the collections stand in.
//
#import "TGRowsViewController.h"

/// Every received gift as a tile with a tick. `tileForGift` draws one, the
/// profile's own way; -rebuildSections shows a picture that arrived later.
@interface TGGiftPickerViewController : TGGridRowsViewController
@property (nonatomic, strong) NSDictionary *owner;        // a messageSender
@property (nonatomic, assign) NSInteger collectionId;     // its gifts are not offered
@property (nonatomic, copy) NSMutableDictionary *(^tileForGift)(NSDictionary *gift);
@property (nonatomic, copy) void (^onDone)(NSArray *giftIds);
- (void)rebuildSections;
@end

@interface TGGiftCollectionOrderViewController : TGRowsViewController
@property (nonatomic, strong) NSArray *collections;       // "id", "name"
@property (nonatomic, copy) void (^onMove)(NSArray *collections);
@end

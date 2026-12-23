//
// TGPlacesViewController - the places around you, to send one (the list under
// the map of official's Location picker).
//
#import "TGRowsViewController.h"

@interface TGPlacesViewController : TGRowsViewController
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) int64_t threadId;
@end

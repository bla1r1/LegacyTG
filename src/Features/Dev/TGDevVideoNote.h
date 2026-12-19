//
// TGDevVideoNote.h - itglegacy://videonote[/stop|/pause|/resume|/cancel].
//
#import <UIKit/UIKit.h>

#if TG_DEV

/// The round video recorder over whatever is showing, bound to a chat that does
/// not exist: its look and its clock can be checked without opening a real
/// conversation, which would mark it read. `stop`, `pause`, `resume` and `cancel`
/// drive the recorder that is up; stop exports the note and only logs it, so
/// nothing is ever sent.
void TGDevVideoNote(NSString *step, UITabBarController *tabs);

#endif

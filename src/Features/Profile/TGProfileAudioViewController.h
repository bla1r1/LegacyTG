//
// TGProfileAudioViewController - the music on a profile.
//
// A profile audio row plays through TGMusicPlayer, the same queue the chat's
// audio tracks use, so the lock screen and the transport do not fork.
//
#import <UIKit/UIKit.h>
#import "TGRowsViewController.h"

/// A track's cover (or the note tile) with the play/pause disc over it;
/// the profile's Music tab marks its current row with the same picture.
UIImage *TGProfileAudioArtwork(UIImage *cover, BOOL playing);

@interface TGProfileAudioViewController : TGRowsViewController

@property (nonatomic, assign) int64_t userId;
@property (nonatomic, copy)   NSString *subjectTitle;
/// The strip under a profile header opens this screen to start the list; the
/// first page plays as soon as it answers.
@property (nonatomic, assign) BOOL autoplay;

@end

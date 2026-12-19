//
// TGVideoNoteRecorder - a square round-video note recorder for iOS 6–12.
//
// AVCaptureMovieFileOutput records the camera's native frame; a video note is
// square, so the file is cropped and scaled to at most 480x480 with a video
// composition before it is handed to TDLib.
//
#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

@interface TGVideoNoteRecorder : NSObject

+ (instancetype)shared;

@property (nonatomic, readonly) BOOL recording;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readonly) BOOL paused;
@property (nonatomic, readonly) BOOL isFrontCamera;   ///< which side the lens looks
@property (nonatomic, readonly) AVCaptureSession *session;

/// Fires once once the lens is up and running (main queue). The overlay adds
/// the preview layer here instead of waiting for `start` to return - warm-up
/// is off-thread, so the overlay is already on screen by then.
@property (nonatomic, copy) void (^onSession)(AVCaptureSession *session);
/// Fires once the file open lands and the clock may count (main queue).
@property (nonatomic, copy) void (^onReady)(void);
/// The lens changed; a preview must ask for portrait again (main queue).
@property (nonatomic, copy) void (^onCameraSwitched)(void);
/// The side of the square a finished note was exported at.
@property (nonatomic, readonly) NSInteger noteSide;
/// The note's first frame as a JPEG, made after the transcode; nil when it
/// could not be read. The send puts it in the payload so the receiver sees the
/// face instead of a black circle while the note downloads.
@property (nonatomic, readonly) NSString *thumbnailPath;

- (BOOL)start;
- (void)pause;
- (void)resume;
/// Both blocks run on the main queue: `progress` is the export's share of the
/// note, 0..1 across every segment, at most five times a second; `completion`
/// comes after the export. Another note may be recorded meanwhile: exports wait
/// for each other, and each keeps its own files and blocks.
- (void)stopWithProgress:(void (^)(CGFloat progress))progress
			  completion:(void (^)(NSString *path, NSTimeInterval duration))completion;
- (void)switchCamera;
/// Changes lens without losing the note: the running file closes, the lens
/// changes, a new file opens. `completion` runs on the main queue.
- (void)flipCameraWithCompletion:(void (^)(void))completion;
- (BOOL)setTorchEnabled:(BOOL)enabled;
/// Throws away what is being recorded. Notes already stopped still go out.
- (void)cancel;
/// The account is going away: stopped notes are dropped as well.
- (void)cancelAll;

@end

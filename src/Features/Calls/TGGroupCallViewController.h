//
// TGGroupCallViewController - one group call or video chat.
//
// The screen shows Telegram's real record: title, participant count, who is
// speaking, whether this account is joined, the recording state and the
// duration of the session. Every control sends the matching group-call
// request and redraws from the answer or from updateGroupCall.
//
// Audio and the camera go through TGGroupCallEngine (ICE, DTLS, SRTP, Opus,
// VP8). The camera is offered where a private video call is
// (TGCapabilities canEncodeVideoCall). Incoming video is one picture: the
// SFU's per-endpoint video requests need an SCTP data channel this engine
// does not have yet.
//
#import <UIKit/UIKit.h>

@interface TGGroupCallViewController : UIViewController

@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, assign) int32_t groupCallId;

/// The hash of an invite link to the call; it lets the user speak at once.
@property (nonatomic, copy) NSString *inviteHash;

/// A zero id asks the chat record for its video chat. A chat with none gets
/// the setup screen instead of an invented call.
- (instancetype)initWithChatId:(int64_t)chatId groupCallId:(int32_t)groupCallId;

@end

// vim:ft=objc

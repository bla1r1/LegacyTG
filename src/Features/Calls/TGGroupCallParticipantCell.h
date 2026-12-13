//
// TGGroupCallParticipantCell - one person in a group call, as row data.
//
// The call screen and the full participant list describe a person with the
// same TGPeerRow; the drawing is TGPeerRowCell's. This file is the shared
// description, not a cell: a screen hands the row to TGRowsDataSource and the
// table renders it.
//
#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// What the row says under the name. One line, in the order a person scans
/// it: mute, hand, video, screen, volume. Shared by both lists.
FOUNDATION_EXPORT NSString *TGGroupCallParticipantDetail(NSDictionary *participant);
/// Talking and heard: speaking, not muted by an admin or by you.
FOUNDATION_EXPORT BOOL TGGroupCallParticipantSpeaks(NSDictionary *participant);
/// Accent for you, green while talking, grey otherwise.
FOUNDATION_EXPORT UIColor *TGGroupCallParticipantDetailColour(NSDictionary *participant);
/// The microphone's tint: green talking, red muted by an admin, else grey.
FOUNDATION_EXPORT UIColor *TGGroupCallParticipantMicColour(NSDictionary *participant);

/// The TGPeerRow for one participant. Speaking turns the subtitle to the
/// accent colour, the current user turns the name to it, and a muted row
/// carries `mutedIcon` (TGRowTrailingImage) so the state is a row key rather
/// than a second cell class.
FOUNDATION_EXPORT NSMutableDictionary *TGGroupCallParticipantRow(
		NSDictionary *participant, UIColor *accentColour, UIImage *mutedIcon);

/// What the call screen does after a call record arrives. Official's screen
/// is the joined call: opening it joins, and it closes when the call ends or
/// you are no longer in it.
typedef NS_ENUM(NSInteger, TGGroupCallStep) {
	TGGroupCallStepNone,
	TGGroupCallStepJoin,
	TGGroupCallStepClose,
};
/// `tried`: a join was already sent from this screen. `wasIn`: this screen
/// saw you joined. needRejoin (the connection dropped) joins again.
FOUNDATION_EXPORT TGGroupCallStep TGGroupCallNextStep(NSDictionary *call, BOOL tried, BOOL wasIn);

/// Official's participant context menu (VideoChatScreenParticipantContextMenu)
/// as TGPopupMenu items, each with an `action`: volume (a slider row), hand,
/// mute, unmute, muteForMe, unmuteForMe, message, openChat, remove. The
/// can_* flags are TDLib's, which already fold in who may do what.
/// Who may start a video chat: the owner, or an administrator with
/// can_manage_video_chats (TDLib chatMemberStatus). Anyone else gets no offer.
FOUNDATION_EXPORT BOOL TGGroupCallCanStart(NSDictionary *memberStatus);

FOUNDATION_EXPORT NSArray *TGGroupCallParticipantMenu(NSDictionary *participant, BOOL canManage, BOOL channel);

#ifdef __cplusplus
}
#endif

// vim:ft=objc

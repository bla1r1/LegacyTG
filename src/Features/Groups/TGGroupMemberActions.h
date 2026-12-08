//
// TGGroupMemberActions - what a group member row does.
//
// A tap opens the person's profile; a hold (and the sheet's own Member Info)
// uses this class. The group profile and Group Settings draw the same member
// list, and the list used to own this menu. Keeping one copy means a promote,
// a removal or a handover cannot behave one way on the profile and another in
// settings.
//
#import <UIKit/UIKit.h>

@interface TGGroupMemberActions : NSObject

/// Opens the member's action sheet from `host`. `onChanged` runs after a
/// change Telegram accepted, so the screen that owns the list can re-read it.
+ (void)showForMember:(NSDictionary *)member
			   inChat:(int64_t)chatId
				 from:(UIViewController *)host
			onChanged:(void (^)(void))onChanged;

/// Opens the person's profile - never a private chat. This is what tapping a
/// member row and "Member Info" both mean. The profile is addressed the way
/// every other user profile is: the user id stands in for the chat id.
+ (void)openProfileForMember:(NSDictionary *)member from:(UIViewController *)host;

+ (void)showAdminRightsEditorForUser:(int64_t)userId
							   named:(NSString *)name
							  inChat:(int64_t)chatId
								from:(UIViewController *)host
						   onChanged:(void (^)(void))onChanged;

/// The same editor when the caller knows the chat kind.
+ (void)showAdminRightsEditorForUser:(int64_t)userId
							   named:(NSString *)name
							  inChat:(int64_t)chatId
							 channel:(BOOL)channel
							   forum:(BOOL)forum
								from:(UIViewController *)host
						   onChanged:(void (^)(void))onChanged;

/// Official ChannelBannedMemberController. `member` carries id, name and the
/// TDLib status; `defaults` is the group's permissions.
+ (void)showRestrictEditorForMember:(NSDictionary *)member
							 inChat:(int64_t)chatId
						   defaults:(NSDictionary *)defaults
							  forum:(BOOL)forum
							   from:(UIViewController *)host
						  onChanged:(void (^)(void))onChanged;

@end

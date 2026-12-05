//
// TGMemberTag.h - the tag beside a group member's name.
//
// Telegram shows one word per person: the tag the group gave them, or the role
// itself for an owner or administrator without one. A plain member without a
// tag shows nothing.
//
#import <Foundation/Foundation.h>

/// `role` is "owner", "admin" or anything else for a plain member.
FOUNDATION_EXPORT NSString *TGMemberTagText(NSString *role, id tag, NSString *ownerWord, NSString *adminWord);

/// The tag of one message's sender, {"role", "tag"}, or nil. `ranks` is
/// -[TGGroupStore ranksOfChat:]: TDLib's message.sender_tag is only right for a
/// supergroup's plain members, the rest answer with their current one.
FOUNDATION_EXPORT NSDictionary *TGMessageSenderRank(NSDictionary *message, NSDictionary *ranks);

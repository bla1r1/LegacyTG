//
// TGContactsStore.h - the Contacts feature's store surface.
//
// The address book, the count Telegram keeps of the numbers imported from a
// phone, the two ways a contact is made or renamed, and the member calls the
// picker sends when it finishes a group. Everything here owns its request.
//
#import <Foundation/Foundation.h>

/// Builds the account's shareable t.me invite link from its usernames record.
FOUNDATION_EXPORT NSString *TGAccountInviteLinkFromUsernames(NSDictionary *usernames);

/// Normalizes raw address-book entries ({firstName, lastName, phone}) into
/// TDLib importedContact dictionaries, dropping entries without a name or phone.
FOUNDATION_EXPORT NSArray *TGNormalizePhoneBookContacts(NSArray *rawContacts);

/// Formats a phone number string with spaces after its calling code.
FOUNDATION_EXPORT NSString *TGFormatPhoneNumber(NSString *raw);

/// Strips formatting characters from a phone number while keeping a leading +.
FOUNDATION_EXPORT NSString *TGStripPhoneFormatting(NSString *formatted);

/// Official's sentence for an inviteUsersToBot refusal: TDLib's error code and
/// message (BOT_INVITE_ALREADY_STARTED, USER_PRIVACY_RESTRICTED, ...).
FOUNDATION_EXPORT NSString *TGBotInviteErrorText(NSInteger code, NSString *message, NSInteger count);

/// Why failedToAddMember entries could not be added, in official's words; nil
/// when nobody was refused.
FOUNDATION_EXPORT NSString *TGRefusedMembersText(NSArray *entries);
/// Whether someone of the refusal last put in words can be sent the link: some
/// take messages from Premium users only.
FOUNDATION_EXPORT BOOL TGRefusedMemberTakesLink(NSNumber *userId);

@interface TGContactsStore : NSObject

+ (instancetype)shared;

/// Every contact as the row shape the list draws: id, names, phone, username,
/// photo file id and status.
- (void)contactsWithCompletion:(void (^)(NSArray *users))completion;

/// How many contacts this account uploaded from a phone's address book.
- (void)importedContactCountWithCompletion:(void (^)(NSInteger count))completion;

/// Batch-imports normalized address-book contacts via importContacts and
/// returns the updated importedContactCount.
- (void)importPhoneBookContacts:(NSArray *)rawContacts
					 completion:(void (^)(NSInteger importedCount))completion;

/// Adds someone to your Telegram contacts, or renames a contact the user id
/// already names. The phone number is what the server matches on.
- (void)addContactWithUserId:(int64_t)userId
				   firstName:(NSString *)firstName
					lastName:(NSString *)lastName
					   phone:(NSString *)phone
				  completion:(void (^)(BOOL ok))completion;

/// The same, and with `sharePhone` this account's number becomes visible to
/// the new contact (addContact share_phone_number, official "Share My Phone
/// Number"). `note` is a formattedText; nil clears the one there is.
- (void)addContactWithUserId:(int64_t)userId
				   firstName:(NSString *)firstName
					lastName:(NSString *)lastName
					   phone:(NSString *)phone
						note:(NSDictionary *)note
				  sharePhone:(BOOL)sharePhone
				  completion:(void (^)(BOOL ok))completion;

/// Imports a number Telegram has never met. The id it answers with is the
/// user the contact is then added to; zero when the import answered nothing.
- (void)importContactNamed:(NSString *)firstName
				  lastName:(NSString *)lastName
					 phone:(NSString *)phone
				completion:(void (^)(int64_t userId))completion;

/// The picker's one-member form: addChatMember.
/// Invites up to ten people to a private chat with a bot this account owns.
/// `error` is nil when at least one was invited, else a line for the screen.
- (void)inviteUsers:(NSArray *)userIds
			  toBot:(int64_t)botUserId
		 completion:(void (^)(NSString *error))completion;
- (void)addUser:(int64_t)userId
		 toChat:(int64_t)chatId
	 completion:(void (^)(BOOL ok, NSArray *refused, NSString *why))completion;

/// The picker's batch form: addChatMembers, one request for the whole pick.
- (void)addUsers:(NSArray *)userIds
		  toChat:(int64_t)chatId
	  completion:(void (^)(BOOL ok, NSArray *refused, NSString *why))completion;

/// A basic group made from the picker's ticked contacts.
- (void)createGroupNamed:(NSString *)title
			   withUsers:(NSArray *)userIds
			  completion:(void (^)(int64_t chatId, NSArray *failedUserIds, NSString *why))completion;

@end

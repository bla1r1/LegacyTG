//
// TGPollPresentation.h - what a poll says about itself, apart from any view.
//
// These are pure functions over the poll dictionary that
// TGFlattenInteractiveContent builds. Keeping them here means the host suite
// can pin Telegram's wording and the chat only has to place the result.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef NS_ENUM(NSInteger, TGPollMark) {
	TGPollMarkNone = 0,
	TGPollMarkChosen,
	TGPollMarkCorrect,
	TGPollMarkWrong
};

/// The option's text. TDLib may hand a plain string or a formatted-text
/// object, so every reader goes through here.
NSString *TGPollOptionText(NSDictionary *option);

/// "Final results", "Anonymous Quiz", "Quiz", "Anonymous Poll" or "Poll".
NSString *TGPollKindLine(NSDictionary *poll);

/// "Nobody answered yet" / "N answered" for a quiz, votes for a poll.
NSString *TGPollVotesLine(NSDictionary *poll);

/// "ends in M:SS" / "ends in H:MM:SS" / "ends in N days"; nil when closed,
/// unscheduled or past.
NSString *TGPollClosesLine(NSDictionary *poll, NSTimeInterval now);

/// Closed polls show their tally, and so does any poll this account voted in
/// or may not vote in - unless the poll keeps its results from this account.
BOOL TGPollShowsResults(NSDictionary *poll);

/// An open poll this account has not answered and may answer.
BOOL TGPollCanVote(NSDictionary *poll);

/// Why a tap on an option does nothing for this account, in official's words
/// (displayPollRestrictedToast); nil when there is nothing to explain.
NSString *TGPollRefusalText(NSDictionary *poll, NSString *chatTitle, BOOL isMember);

/// The option shown at row `row`: TDLib's per-account order when the poll
/// shuffles its options, else `row` itself.
NSUInteger TGPollDisplayIndex(NSDictionary *poll, NSUInteger row);

/// The mark an option wears once results are visible.
TGPollMark TGPollMarkForOption(NSDictionary *poll, NSUInteger index);

/// The draft answers of a multiple-answer poll, ascending.
NSArray *TGPollVoteIndexes(NSIndexSet *pending);

/// A poll whose own vote can be taken back.
BOOL TGPollCanRetract(NSDictionary *poll);

/// The votes to send for a tap on answer `index` in its menu: the vote taken
/// back when it was there, added (or put in place of the other) when not.
/// Nil when this account cannot vote, or not again.
NSArray *TGPollVotesAfterToggle(NSDictionary *poll, NSInteger index);

/// "Added by Alice today at 12:30" for an answer somebody added to a running
/// poll; nil for the poll's own. `option` is TDLib's pollOption.
NSString *TGPollOptionAddedText(NSDictionary *option, int64_t myId, NSString *(^nameOf)(NSDictionary *sender));

/// An open poll that takes new options from this account: the "Add an Option"
/// row under the options (official ChatMessagePollAddOptionNode).
BOOL TGPollCanAddOption(NSDictionary *poll);

/// What a typed option sends: trimmed and cut to official's 100-character
/// field limit (characterLimit: 100), never mid-character. Empty when nothing
/// is left.
NSString *TGPollAddOptionText(NSString *typed);

#ifdef __cplusplus
}
#endif

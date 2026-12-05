//
// TGReportStep.h - one answer in the report conversation.
//
// Telegram asks for a reason, sometimes for a narrower one, then a comment, or
// for the messages the report is about. reportChat and reportStory answer with
// the same four results under their own names.
//
#import <Foundation/Foundation.h>

/// "state" is "ok", "options" ("title" and "options", each "id" and "text"),
/// "text" ("optionId", "optional") or "messages". Nil for an error.
FOUNDATION_EXPORT NSDictionary *TGReportStep(NSDictionary *result);

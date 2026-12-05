#import "TGChangePhoneFlow.h"
#import "TGAccountStore.h"
#import "TGAlertSheet.h"
#import "TGGroupLogic.h"
#import "TGLocalization.h"

static NSString *const kTitle = @"Change Number";

@implementation TGChangePhoneFlow

+ (void)startFrom:(UIViewController *)host changed:(void (^)(void))changed {
	__weak UIViewController *weakHost = host;
	[TGAlertSheet showConfirm:TGStripBoldMarkers(TGLocalizedKey(@"PhoneNumberHelp.Help",
			@"You can change your Telegram number here. Your account and all your cloud data — messages, media, contacts, etc. will be moved to the new number.\n\n**Important:** all your Telegram contacts will get your **new number** added to their address book, provided they had your old number and you haven't blocked them in Telegram."))
						title:kTitle action:kTitle destructive:NO inView:host.view onConfirm:^{
		[self askNumber:nil from:weakHost changed:changed];
	}];
}

+ (void)askNumber:(NSString *)typed from:(UIViewController *)host changed:(void (^)(void))changed {
	__weak UIViewController *weakHost = host;
	[TGAlertSheet showInput:kTitle
					message:@"We will send an SMS with a confirmation code to your new number."
				placeholder:@"Enter your new number" text:(typed ?: @"+") action:@"Next"
					 inView:host.view onSubmit:^(NSString *number){
		// The country and the way Telegram writes the number, to check it by.
		NSDictionary *info = [[TGAccountStore shared] phoneNumberInfoForPrefixSync:number];
		NSString *said = info ? [NSString stringWithFormat:@"%@ %@\n%@", info[@"flag"] ?: @"",
				info[@"name"] ?: @"", info[@"formatted"] ?: number] : number;
		[TGAlertSheet showConfirm:said title:kTitle action:@"Next" destructive:NO
						   inView:weakHost.view onConfirm:^{
			[[TGAccountStore shared] sendPhoneNumberChangeCode:number
													completion:^(NSDictionary *code, NSString *error){
				if (error){
					[TGAlertSheet showMessage:error title:kTitle inView:weakHost.view];
					return;
				}
				[self askCode:code from:weakHost changed:changed];
			}];
		}];
	}];
}

+ (void)askCode:(NSDictionary *)info from:(UIViewController *)host changed:(void (^)(void))changed {
	__weak UIViewController *weakHost = host;
	void (^again)(NSDictionary *, NSString *) = ^(NSDictionary *next, NSString *error){
		if (error)
			[TGAlertSheet showMessage:error title:kTitle inView:weakHost.view];
		[self askCode:next ?: info from:weakHost changed:changed];
	};
	[TGAlertSheet showChoices:@[@"Enter Code", @"Re-send Code", @"It Never Arrived"]
						title:kTitle message:info[@"phone"] destructiveIndex:-1
					   inView:host.view onChoice:^(NSInteger index){
		if (index == 1){
			[[TGAccountStore shared] resendPhoneNumberChangeCodeWithCompletion:again];
			return;
		}
		if (index == 2){
			[[TGAccountStore shared] reportPhoneNumberCodeMissingWithCompletion:^(NSString *error){
				again(nil, error);
			}];
			return;
		}
		[TGAlertSheet showInput:@"Enter Code" message:info[@"phone"] placeholder:@"Code" text:nil
						 action:@"Next" inView:weakHost.view onSubmit:^(NSString *code){
			[[TGAccountStore shared] checkPhoneNumberChangeCode:code completion:^(NSString *error){
				if (error){
					again(nil, error);
					return;
				}
				if (changed)
					changed();
			}];
		}];
	}];
}

@end

// vim:ft=objc

//
// TGTweakCalls.m - what the tweak draws is described here, so its screen has
// the call screen's colours, icons and words, and the tweak has none to keep.
//
#import "TGTweakCalls.h"
#import <UIKit/UIKit.h>
#import "TGCall.h"
#import "TGCallViewController.h"
#import "TGClient.h"
#import "TGIcons.h"
#import "TGLocalization.h"
#import "TGPeerStore.h"
#import "TGSettingsStore.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGTweakLink.h"

BOOL TGTweakHoldsApp(void) {
	return [TGSettingsStore shared].tweakCallsEnabled && [TGTweakLink shared].holdsApp;
}

static NSArray *TGTweakColour(UIColor *colour) {
	CGFloat r = 0, g = 0, b = 0, a = 1;
	[colour getRed:&r green:&g blue:&b alpha:&a];
	return @[@(r), @(g), @(b)];
}

static NSData *TGTweakGlyph(NSString *name) {
	return UIImagePNGRepresentation([TGIcons glyphNamed:name colour:[[TGTheme shared] onMediaColour]
			side:TGMetricCallGlyphSide]) ?: [NSData data];
}

static NSDictionary *TGTweakCallInfo(void) {
	TGCall *call = [TGCall shared];
	TGTheme *theme = [TGTheme shared];
	BOOL ringing = call.state == TGCallStatePending;
	BOOL talking = call.state == TGCallStateEstablished;
	NSString *name = [[TGClient shared] nameForUserId:call.peerUserId] ?: @"";
	CGFloat side = TGMetricCallAvatarSide;
	UIImage *photo = [[TGPeerStore shared] cachedAvatarForPeer:call.peerUserId side:side]
			?: [TGIcons avatarWithInitials:[TGIcons initialsForTitle:name] size:side colourId:call.peerUserId];
	NSArray *gradient = talking ? [theme callGradientColoursConnected] : [theme callGradientColours];
	NSMutableDictionary *info = [@{
		@"ringing" : @(ringing),
		@"name" : name,
		@"status" : !ringing ? TGLocalized(@"Connecting...")
				: call.isVideoCall ? TGLocalized(@"Incoming Video Call") : TGLocalized(@"Incoming call"),
		@"scale" : @([UIScreen mainScreen].scale),
		@"photo" : UIImagePNGRepresentation(photo) ?: [NSData data],
		@"top" : TGTweakColour(gradient[0]),
		@"bottom" : TGTweakColour(gradient[1]),
		@"red" : TGTweakColour([theme destructiveColour]),
		@"green" : TGTweakColour([theme callAcceptColour]),
		@"endGlyph" : TGTweakGlyph(@"endcall"),
		@"callGlyph" : TGTweakGlyph(@"call"),
		@"endTitle" : ringing ? TGLocalized(@"Decline") : TGLocalized(@"End"),
		@"callTitle" : ringing ? TGLocalized(@"Accept") : TGLocalized(@"Open"),
	} mutableCopy];
	if (talking)
		info[@"since"] = [NSDate dateWithTimeIntervalSinceNow:-[call duration]];
	return info;
}

BOOL TGTweakShowRingingCall(void (^refused)(void)) {
	TGTweakLink *link = [TGTweakLink shared];
	if (![TGSettingsStore shared].tweakCallsEnabled || !link.installed)
		return NO;
	[link showCall:TGTweakCallInfo() refused:refused];
	int32_t callId = [TGCall shared].callId;
	[[TGPeerStore shared] loadAvatarForPeer:[TGCall shared].peerUserId side:TGMetricCallAvatarSide completion:^(id image){
		if (image && link.callShown && [TGCall shared].callId == callId)
			[link showCall:TGTweakCallInfo() refused:nil];
	}];
	return YES;
}

void TGTweakCallsStart(void) {
	TGTweakLink *link = [TGTweakLink shared];
	link.onAnswer = ^{
		TGCall *call = [TGCall shared];
		if (call.state != TGCallStatePending || call.outgoing)
			return;
		// Under the tweak's screen already, for when the app comes to the front.
		[TGCallViewController presentForUserId:call.peerUserId
				name:[[TGClient shared] nameForUserId:call.peerUserId] outgoing:NO];
		[call accept];
	};
	link.onHangUp = ^{ [[TGCall shared] hangUp]; };

	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	NSOperationQueue *main = [NSOperationQueue mainQueue];
	[center addObserverForName:TGCallStateDidChangeNotification object:nil queue:main usingBlock:^(NSNotification *note){
		if (!link.callShown)
			return;
		TGCallState state = [TGCall shared].state;
		if (state >= TGCallStatePending && state <= TGCallStateEstablished)
			[link showCall:TGTweakCallInfo() refused:nil];
		else
			[link endCall];
	}];
	// In front the app's own call screen takes over.
	[center addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:main usingBlock:^(NSNotification *note){
		[link endCall];
	}];
	[link announce:[TGSettingsStore shared].tweakCallsEnabled];
}

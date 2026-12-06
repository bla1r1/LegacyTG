//
// TGInAppAlert.h - what a message that arrives while the app is open does.
//
// Official keeps In-App Sounds, In-App Vibrate and In-App Preview on the device
// (InAppNotificationSettings: sounds on, vibrate off, previews on), not on the
// server, so they are user defaults here too.
//
#ifndef TGINAPPALERT_H
#define TGINAPPALERT_H

#import <Foundation/Foundation.h>

static NSString *const TGInAppSoundsKey = @"TGInAppSounds";
static NSString *const TGInAppVibrateKey = @"TGInAppVibrate";
static NSString *const TGInAppPreviewKey = @"TGInAppPreview";

typedef struct {
	BOOL banner;
	BOOL sound;
	BOOL vibrate;
} TGInAppAlert;

static inline BOOL TGInAppAlertFlag(NSUserDefaults *defaults, NSString *key, BOOL fallback) {
	return [defaults objectForKey:key] ? [defaults boolForKey:key] : fallback;
}

static inline TGInAppAlert TGInAppAlertFromDefaults(NSUserDefaults *defaults) {
	TGInAppAlert alert;
	alert.banner = TGInAppAlertFlag(defaults, TGInAppPreviewKey, YES);
	alert.sound = TGInAppAlertFlag(defaults, TGInAppSoundsKey, YES);
	alert.vibrate = TGInAppAlertFlag(defaults, TGInAppVibrateKey, NO);
	return alert;
}

#endif

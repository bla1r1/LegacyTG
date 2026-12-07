#import "TGWebAppEvents.h"
#import "TGLocalization.h"

NSString *const TGWebAppScheme = @"legacytg-webapp";

NSString *const TGWebAppBridgeScript =
	@"(function(){if(window.TelegramWebviewProxy||!document.documentElement)return;"
	@"var q=window.__tgEvents=[];"
	@"window.TelegramWebviewProxy={postEvent:function(n,d){q.push([String(n),d==null?'':String(d)]);"
	@"setTimeout(function(){var f=document.createElement('iframe');f.style.display='none';"
	@"f.src='legacytg-webapp://event';document.documentElement.appendChild(f);"
	@"setTimeout(function(){if(f.parentNode)f.parentNode.removeChild(f);},0);},0);}};})()";

NSString *const TGWebAppDrainScript =
	@"window.__tgEvents?JSON.stringify(window.__tgEvents.splice(0)):''";

static id TGWebAppJSON(NSString *text) {
	NSData *data = [text isKindOfClass:NSString.class] ? [text dataUsingEncoding:NSUTF8StringEncoding] : nil;
	return data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
}

NSArray *TGWebAppEventsFromQueue(NSString *json) {
	NSArray *raw = TGWebAppJSON(json);
	NSMutableArray *events = [NSMutableArray array];
	if (![raw isKindOfClass:NSArray.class])
		return events;
	for (NSArray *pair in raw){
		if (![pair isKindOfClass:NSArray.class] || pair.count != 2 ||
				![pair[0] isKindOfClass:NSString.class])
			continue;
		NSDictionary *data = TGWebAppJSON(pair[1]);
		[events addObject:@{@"name" : pair[0],
				@"data" : [data isKindOfClass:NSDictionary.class] ? data : @{}}];
	}
	return events;
}

NSString *TGWebAppReceiveScript(NSString *name, NSDictionary *data) {
	NSData *json = [NSJSONSerialization dataWithJSONObject:@[name ?: @"", data ?: @{}]
												   options:0 error:nil];
	NSString *args = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
	// Two line separators are legal in JSON and end a statement in old
	// JavaScript.
	args = [args stringByReplacingOccurrencesOfString:@" " withString:@"\\u2028"];
	args = [args stringByReplacingOccurrencesOfString:@" " withString:@"\\u2029"];
	return [NSString stringWithFormat:@"(function(a){var g=window.TelegramGameProxy;"
			@"if(g&&g.receiveEvent)g.receiveEvent(a[0],a[1]);})(%@)", args];
}

NSDictionary *TGWebAppThemeParams(NSString *url) {
	NSRange hash = [url rangeOfString:@"#"];
	if (hash.location == NSNotFound)
		return nil;
	for (NSString *pair in [[url substringFromIndex:NSMaxRange(hash)] componentsSeparatedByString:@"&"]){
		if (![pair hasPrefix:@"tgWebAppThemeParams="])
			continue;
		NSString *value = [[pair substringFromIndex:@"tgWebAppThemeParams=".length]
				stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
		NSDictionary *params = TGWebAppJSON(value);
		return [params isKindOfClass:NSDictionary.class] ? params : nil;
	}
	return nil;
}

NSDictionary *TGWebAppRefusal(NSString *event, NSDictionary *data) {
	static NSDictionary *answers = nil;
	if (!answers)
		answers = @{
			@"web_app_read_text_from_clipboard" : @[@"clipboard_text_received", @{}],
			@"web_app_request_write_access" : @[@"write_access_requested", @{@"status" : @"cancelled"}],
			@"web_app_request_phone"        : @[@"phone_requested", @{@"status" : @"cancelled"}],
			@"web_app_open_invoice"         : @[@"invoice_closed", @{@"status" : @"cancelled"}],
			@"web_app_request_fullscreen"   : @[@"fullscreen_failed", @{@"error" : @"UNSUPPORTED"}],
			@"web_app_biometry_get_info"    : @[@"biometry_info_received", @{@"available" : @NO}],
			@"web_app_check_location"       : @[@"location_checked", @{@"available" : @NO}],
			@"web_app_request_location"     : @[@"location_requested", @{@"available" : @NO}],
			@"web_app_check_home_screen"    : @[@"home_screen_checked", @{@"status" : @"unsupported"}],
			@"web_app_add_to_home_screen"   : @[@"home_screen_failed", @{@"error" : @"UNSUPPORTED"}],
			@"web_app_request_emoji_status_access" : @[@"emoji_status_access_requested", @{@"status" : @"cancelled"}],
			@"web_app_set_emoji_status"     : @[@"emoji_status_failed", @{@"error" : @"UNSUPPORTED"}],
			@"web_app_request_file_download" : @[@"file_download_requested", @{@"status" : @"cancelled"}],
			@"web_app_send_prepared_message" : @[@"prepared_message_failed", @{@"error" : @"UNSUPPORTED"}],
			@"web_app_start_accelerometer"  : @[@"accelerometer_failed", @{@"error" : @"UNSUPPORTED"}],
			@"web_app_start_gyroscope"      : @[@"gyroscope_failed", @{@"error" : @"UNSUPPORTED"}],
			@"web_app_start_device_orientation" : @[@"device_orientation_failed", @{@"error" : @"UNSUPPORTED"}],
		};
	NSArray *answer = answers[event ?: @""];
	if (!answer){
		if ([event hasPrefix:@"web_app_device_storage_"])
			answer = @[@"device_storage_failed", @{@"error" : @"UNSUPPORTED"}];
		else if ([event hasPrefix:@"web_app_secure_storage_"])
			answer = @[@"secure_storage_failed", @{@"error" : @"UNSUPPORTED"}];
		else
			return nil;
	}
	NSMutableDictionary *body = [answer[1] mutableCopy];
	// The page matches an answer to its question by these.
	for (NSString *key in @[@"req_id", @"slug"])
		if (data[key])
			body[key] = data[key];
	return @{@"name" : answer[0], @"data" : body};
}

NSArray *TGWebAppPopupButtons(NSDictionary *data) {
	NSDictionary *words = @{@"ok" : TGLocalized(@"OK"), @"close" : TGLocalized(@"Close"),
							@"cancel" : TGLocalized(@"Cancel")};
	NSMutableArray *buttons = [NSMutableArray array];
	NSArray *raw = [data[@"buttons"] isKindOfClass:NSArray.class] ? data[@"buttons"] : @[];
	for (NSDictionary *button in raw){
		if (![button isKindOfClass:NSDictionary.class] || buttons.count == 3)
			continue;
		NSString *type = [button[@"type"] isKindOfClass:NSString.class] ? button[@"type"] : @"default";
		NSString *title = words[type] ?: ([button[@"text"] isKindOfClass:NSString.class] ? button[@"text"] : @"");
		if (title.length)
			[buttons addObject:@{@"title" : title,
					@"id" : [button[@"id"] isKindOfClass:NSString.class] ? button[@"id"] : @""}];
	}
	if (!buttons.count)
		[buttons addObject:@{@"title" : words[@"close"], @"id" : @""}];
	return buttons;
}

long TGWebAppColour(id value) {
	if (![value isKindOfClass:NSString.class] || [value length] != 7 || ![value hasPrefix:@"#"])
		return -1;
	unsigned int rgb = 0;
	NSScanner *scanner = [NSScanner scannerWithString:[value substringFromIndex:1]];
	return [scanner scanHexInt:&rgb] && scanner.isAtEnd ? (long)rgb : -1;
}

NSDictionary *TGWebAppStorageAnswer(NSString *event, NSDictionary *data, NSMutableDictionary *store, BOOL *changed) {
	BOOL secure = [event hasPrefix:@"web_app_secure_storage_"];
	if (!secure && ![event hasPrefix:@"web_app_device_storage_"])
		return nil;
	if (changed)
		*changed = NO;
	NSString *prefix = secure ? @"secure_storage_" : @"device_storage_";
	NSString *op = [event substringFromIndex:(secure ? @"web_app_secure_storage_" : @"web_app_device_storage_").length];
	id request = data[@"req_id"] ?: @"";
	NSString *key = [data[@"key"] isKindOfClass:NSString.class] ? data[@"key"] : nil;
	NSDictionary *(^answer)(NSString *, NSDictionary *) = ^NSDictionary *(NSString *name, NSDictionary *extra){
		NSMutableDictionary *body = [NSMutableDictionary dictionaryWithObject:request forKey:@"req_id"];
		[body addEntriesFromDictionary:extra];
		return @{@"name" : [prefix stringByAppendingString:name], @"data" : body};
	};
	NSDictionary *(^failed)(NSString *) = ^NSDictionary *(NSString *error){
		return answer(@"failed", @{@"error" : error});
	};
	if ([op isEqualToString:@"clear"]){
		[store removeAllObjects];
		if (changed) *changed = YES;
		return answer(@"cleared", @{});
	}
	if (!key.length)
		return failed(@"KEY_INVALID");
	if ([op isEqualToString:@"get_key"]){
		id value = store[key] ?: [NSNull null];
		return secure ? answer(@"key_received", @{@"value" : value, @"can_restore" : @NO})
					  : answer(@"key_received", @{@"value" : value});
	}
	if ([op isEqualToString:@"restore_key"])
		return failed(@"RESTORE_UNAVAILABLE");   // the keychain outlives a reinstall already
	if (![op isEqualToString:@"save_key"])
		return failed(@"UNSUPPORTED");
	id value = data[@"value"];
	if (![value isKindOfClass:NSString.class]){
		[store removeObjectForKey:key];
		if (changed) *changed = YES;
		return answer(@"key_saved", @{});
	}
	if (secure && !store[key] && store.count >= 10)
		return failed(@"QUOTA_EXCEEDED");
	if (!secure){
		NSUInteger total = key.length + [value length];
		for (NSString *other in store)
			if (![other isEqualToString:key])
				total += other.length + [store[other] length];
		if (total * sizeof(unichar) > 5 * 1024 * 1024)
			return failed(@"QUOTA_EXCEEDED");
	}
	store[key] = value;
	if (changed) *changed = YES;
	return answer(@"key_saved", @{});
}

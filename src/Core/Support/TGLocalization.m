#include <string.h>
#include <pthread.h>
#import "TGLocalization.h"

NSString *const TGAppLanguageChangedNotification = @"TGAppLanguageChangedNotification";
NSString *const TGLocalizationKeyPrefix = @"@@";
static NSString *const TGAppLanguageDefaultsKey = @"TGAppLanguage";
static NSDictionary *TGTelegramLookup = nil;
/// The pack's English values lowercased, for the app's Title Case and the
/// pack's ALL CAPS / lowercase spellings of the same short label. Only
/// unambiguous, single-line entries go in: a fold collision would turn a
/// label into another screen's wording.
static NSDictionary *TGTelegramLookupFolded = nil;
/// English plural other-value -> the pack's one/few/many/other forms.
static NSDictionary *TGTelegramPlurals = nil;

#pragma mark - strings no table translates

// Every UILabel text goes through TGLocalized (TGLocalizationUIKit), and in a
// chat that is times, names and message text the pack has no entry for. Each
// such miss folded the string (trim, lowercase, eight searches) and read the
// app table, whose language comes from NSUserDefaults: 3-5% of the main
// thread scrolling a chat on the iPod touch 4. A miss is remembered by a
// 64-bit hash of its UTF-16 in a fixed table, plain C, no allocation; any
// change to the tables starts a new generation, which empties it.
#define TG_MISS_SLOTS 4096
static uint64_t sMissHash[TG_MISS_SLOTS];
static uint32_t sMissGeneration[TG_MISS_SLOTS];
static uint32_t sMissCount, sMissCountGeneration;
static volatile uint32_t sTablesGeneration = 1;
static pthread_mutex_t sMissLock = PTHREAD_MUTEX_INITIALIZER;

static void TGLocalizationTablesChanged(void) {
	__sync_fetch_and_add(&sTablesGeneration, 1);
}

/// FNV-1a over the string's UTF-16 code units; never 0.
static uint64_t TGLocalizationHash(NSString *text) {
	CFStringRef string = (__bridge CFStringRef)text;
	CFIndex length = CFStringGetLength(string);
	const UniChar *direct = CFStringGetCharactersPtr(string);
	UniChar buffer[128];
	uint64_t hash = 1469598103934665603ULL;
	for (CFIndex at = 0; at < length;) {
		CFIndex count = MIN(length - at, (CFIndex)128);
		const UniChar *chunk = direct ? direct + at : buffer;
		if (!direct)
			CFStringGetCharacters(string, CFRangeMake(at, count), buffer);
		for (CFIndex i = 0; i < count; i++) {
			hash ^= chunk[i];
			hash *= 1099511628211ULL;
		}
		at += count;
	}
	return hash ? hash : 1;
}

/// Looks `hash` up among this generation's misses; with `insert`, adds it.
static BOOL TGLocalizationMiss(uint64_t hash, BOOL insert) {
	uint32_t generation = sTablesGeneration;
	BOOL found = NO;
	pthread_mutex_lock(&sMissLock);
	if (sMissCountGeneration != generation || (insert && sMissCount >= TG_MISS_SLOTS * 3 / 4)) {
		memset(sMissGeneration, 0, sizeof(sMissGeneration));
		sMissCount = 0;
		sMissCountGeneration = generation;
	}
	for (uint32_t probe = 0; probe < TG_MISS_SLOTS; probe++) {
		uint32_t slot = (uint32_t)(hash + probe) & (TG_MISS_SLOTS - 1);
		if (sMissGeneration[slot] != generation) {
			if (insert) {
				sMissHash[slot] = hash;
				sMissGeneration[slot] = generation;
				sMissCount++;
			}
			break;
		}
		if (sMissHash[slot] == hash) {
			found = YES;
			break;
		}
	}
	pthread_mutex_unlock(&sMissLock);
	return found;
}

static NSString *TGLocalizationFoldKey(NSString *text) {
	if (!text.length)
		return @"";
	NSString *folded = [[text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
	// One look for all that is replaced below, not ten searches: most labels are
	// names and messages, with nothing to replace.
	BOOL marks = NO, spaces = NO;
	unichar before = 0;
	CFStringInlineBuffer buffer;
	CFIndex length = (CFIndex)folded.length;
	CFStringInitInlineBuffer((__bridge CFStringRef)folded, &buffer, CFRangeMake(0, length));
	for (CFIndex i = 0; i < length; i++){
		unichar c = CFStringGetCharacterFromInlineBuffer(&buffer, i);
		marks = marks || (c >= 0x2013 && c <= 0x2026);
		spaces = spaces || c == '\t' || c == '\n' || (c == ' ' && before == ' ');
		before = c;
	}
	if (marks){
		NSString *plain[][2] = {
			{ @"\u2019", @"'" }, { @"\u2018", @"'" }, { @"\u201c", @"\"" }, { @"\u201d", @"\"" },
			{ @"\u2013", @"-" }, { @"\u2014", @"-" }, { @"\u2026", @"..." },
		};
		for (size_t i = 0; i < sizeof(plain) / sizeof(plain[0]); i++)
			folded = [folded stringByReplacingOccurrencesOfString:plain[i][0] withString:plain[i][1]];
	}
	if (spaces){
		NSArray *words = [folded componentsSeparatedByCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		NSMutableArray *kept = [NSMutableArray arrayWithCapacity:words.count];
		for (NSString *word in words){
			if (word.length)
				[kept addObject:word];
		}
		return [kept componentsJoinedByString:@" "];
	}
	return folded;
}

static void TGBuildFoldedLookup(void) {
	NSMutableDictionary *folded = [NSMutableDictionary dictionary];
	NSMutableSet *ambiguous = [NSMutableSet set];
	for (NSString *key in TGTelegramLookup){
		NSString *value = TGTelegramLookup[key];
		if (![value isKindOfClass:NSString.class] || !value.length ||
				[key hasPrefix:TGLocalizationKeyPrefix])
			continue;
		// Long paragraphs and plural forms with newline-separated variants are
		// exact-match only; folding them would guess at the wrong context.
		if ([value rangeOfString:@"\n"].location != NSNotFound || value.length > 120)
			continue;
		NSString *fold = TGLocalizationFoldKey(key);
		if (!fold.length)
			continue;
		NSString *seen = folded[fold];
		if (seen){
			if (![seen isEqualToString:value])
				[ambiguous addObject:fold];
			continue;
		}
		folded[fold] = value;
	}
	for (NSString *fold in ambiguous)
		[folded removeObjectForKey:fold];
	TGTelegramLookupFolded = folded.count ? [folded copy] : nil;
	TGLocalizationTablesChanged();
}

static NSString *TGLocalizationCachePath(NSString *packId) {
	if (!packId.length)
		return nil;
	NSString *dir = [NSSearchPathForDirectoriesInDomains(
			NSCachesDirectory, NSUserDomainMask, YES) firstObject];
	NSString *name = [NSString stringWithFormat:@"localization-%@.plist", packId];
	return [dir stringByAppendingPathComponent:name];
}

static NSString *TGLocalizationPluralCachePath(NSString *packId) {
	if (!packId.length)
		return nil;
	NSString *dir = [NSSearchPathForDirectoriesInDomains(
			NSCachesDirectory, NSUserDomainMask, YES) firstObject];
	NSString *name = [NSString stringWithFormat:@"localization-%@-plurals.plist", packId];
	return [dir stringByAppendingPathComponent:name];
}

/// The caches are written as binary plists: the 1.6 MB XML pack plus its
/// folded table took ~0.8 s to parse before main() on an A5 (binary: 0.6 s
/// for the whole stretch to main instead of 1.23 s).
static void TGWriteBinaryPlist(NSDictionary *dictionary, NSString *path) {
	if (!dictionary || !path.length)
		return;
	NSData *data = [NSPropertyListSerialization dataWithPropertyList:dictionary
			format:NSPropertyListBinaryFormat_v1_0 options:0 error:NULL];
	[data writeToFile:path atomically:YES];
}

/// An XML cache from an older build is rewritten as binary once, one file at
/// a time, after launch has settled, so it never competes with the first
/// screen on the single core.
static void TGConvertToBinaryLater(NSDictionary *dictionary, NSString *path) {
	static dispatch_queue_t queue;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		queue = dispatch_queue_create("org.legacy.itg.plist", DISPATCH_QUEUE_SERIAL);
		dispatch_set_target_queue(queue,
				dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0));
	});
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)),
			queue, ^{
		@autoreleasepool {
			TGWriteBinaryPlist(dictionary, path);
		}
	});
}

static NSDictionary *TGReadPlist(NSString *path) {
	if (!path.length)
		return nil;
	NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
	NSData *head = [file readDataOfLength:6];
	[file closeFile];
	NSDictionary *dictionary = [NSDictionary dictionaryWithContentsOfFile:path];
	if (![dictionary isKindOfClass:NSDictionary.class])
		return nil;
	if (head.length == 6 && memcmp(head.bytes, "bplist", 6) != 0)
		TGConvertToBinaryLater(dictionary, path);
	return dictionary;
}

/// The folded table is derived from the pack and only changes with it, so it
/// is stored next to it. "-v1" moves with TGLocalizationFoldKey's rules.
static NSString *TGLocalizationFoldedCachePath(NSString *packId) {
	NSString *path = TGLocalizationCachePath(packId);
	return path.length ? [path stringByReplacingOccurrencesOfString:@".plist"
			withString:@"-folded-v1.plist"] : nil;
}

/// Builds the folded table off the main thread and stores it. Built inline at
/// startup it was ~1.6 s before main() on an A5: 9500 strings, each lowercased
/// and searched for eight typographic characters, on every launch.
static void TGBuildFoldedLookupInBackground(NSString *packId) {
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
		TGBuildFoldedLookup();
		NSDictionary *folded = TGTelegramLookupFolded;
		NSString *path = TGLocalizationFoldedCachePath(packId);
		if (folded.count && path.length)
			TGWriteBinaryPlist(folded, path);
	});
}

static void TGLoadCachedLookup(void) {
	TGLocalizationTablesChanged();
	NSString *packId = TGAppLanguage();
	if (!packId.length || [packId isEqualToString:@"en"]){
		TGTelegramLookup = nil;
		TGTelegramLookupFolded = nil;
		TGTelegramPlurals = nil;
		return;
	}
	NSString *path = TGLocalizationCachePath(packId);
	NSDictionary *cached = path.length
			? TGReadPlist(path) : nil;
	TGTelegramLookup = [cached isKindOfClass:NSDictionary.class] ? cached : nil;
	NSString *foldedPath = TGLocalizationFoldedCachePath(packId);
	NSDictionary *folded = (TGTelegramLookup && foldedPath.length)
			? TGReadPlist(foldedPath) : nil;
	TGTelegramLookupFolded = [folded isKindOfClass:NSDictionary.class] ? folded : nil;
	// Exact matches work from here; the folded fallback follows shortly.
	if (TGTelegramLookup && !TGTelegramLookupFolded)
		TGBuildFoldedLookupInBackground(packId);
	NSString *pluralPath = TGLocalizationPluralCachePath(packId);
	NSDictionary *pluralCache = pluralPath.length
			? TGReadPlist(pluralPath) : nil;
	TGTelegramPlurals = [pluralCache isKindOfClass:NSDictionary.class]
			? pluralCache : nil;
}

/// Read once: iOS restarts its apps when the language changes, and every string
/// the pack does not have asks. The read is about 5 ms on the iPod touch 4.
static NSString *TGSystemLanguage(void) {
	static NSString *language = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSString *code = [[NSLocale preferredLanguages] firstObject] ?: @"en";
		NSRange dash = [code rangeOfString:@"-"];
		if (dash.location != NSNotFound)
			code = [code substringToIndex:dash.location];
		language = code.length ? code : @"en";
	});
	return language;
}

NSString *TGAppLanguage(void) {
	NSString *saved = [[NSUserDefaults standardUserDefaults]
			stringForKey:TGAppLanguageDefaultsKey];
	return saved.length ? saved : TGSystemLanguage();
}

BOOL TGAppLanguageIsSystem(void) {
	return [[[NSUserDefaults standardUserDefaults]
			stringForKey:TGAppLanguageDefaultsKey] length] == 0;
}

void TGSetAppLanguage(NSString *packId) {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if (packId.length)
		[defaults setObject:packId forKey:TGAppLanguageDefaultsKey];
	else
		[defaults removeObjectForKey:TGAppLanguageDefaultsKey];
	[defaults synchronize];
	TGLoadCachedLookup();
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGAppLanguageChangedNotification object:nil];
}

void TGSetTelegramLanguageLookup(NSDictionary *englishToTranslated) {
	TGTelegramLookup = [englishToTranslated isKindOfClass:NSDictionary.class]
			? [englishToTranslated copy] : nil;
	TGLocalizationTablesChanged();
	if (!TGTelegramLookup) {
		TGTelegramPlurals = nil;
		TGTelegramLookupFolded = nil;
	} else if (NSClassFromString(@"XCTestCase") != nil) {
		TGBuildFoldedLookup();
	} else {
		TGBuildFoldedLookupInBackground(TGAppLanguage());
	}
	NSString *packId = TGAppLanguage();
	NSString *path = TGLocalizationCachePath(packId);
	if (path.length && TGTelegramLookup) {
		NSDictionary *copy = [TGTelegramLookup copy];
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
			TGWriteBinaryPlist(copy, path);
		});
	}
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGAppLanguageChangedNotification object:nil];
}

BOOL TGTelegramLanguageMatches(NSDictionary *englishToTranslated,
		NSDictionary *englishToForms) {
	NSDictionary *lookup = TGTelegramLookup, *plurals = TGTelegramPlurals;
	return lookup.count && [lookup isEqualToDictionary:englishToTranslated ?: @{}] &&
			[plurals ?: @{} isEqualToDictionary:englishToForms ?: @{}];
}

void TGSetTelegramLanguagePlurals(NSDictionary *englishToForms) {
	TGTelegramPlurals = [englishToForms isKindOfClass:NSDictionary.class]
			? [englishToForms copy] : nil;
	NSString *packId = TGAppLanguage();
	NSString *path = TGLocalizationPluralCachePath(packId);
	if (path.length && TGTelegramPlurals) {
		NSDictionary *copy = [TGTelegramPlurals copy];
		dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_BACKGROUND, 0), ^{
			TGWriteBinaryPlist(copy, path);
		});
	}
	[[NSNotificationCenter defaultCenter]
			postNotificationName:TGAppLanguageChangedNotification object:nil];
}

/// Strings official Telegram has no key for (our own screens: This Device,
/// the usage statistics footer). resources/strings/app-<lang>.plist, read
/// once per language; the pack still wins wherever it has the string.
static NSDictionary *TGAppStringsTable(void) {
	static NSDictionary *table = nil;
	static NSString *tableLanguage = nil;
	NSString *lang = [[TGAppLanguage() componentsSeparatedByString:@"-"] firstObject] ?: @"";
	if (tableLanguage && [tableLanguage isEqualToString:lang])
		return table;
	tableLanguage = [lang copy];
	NSString *path = lang.length ? [[NSBundle mainBundle]
			pathForResource:[@"app-" stringByAppendingString:lang] ofType:@"plist"] : nil;
	NSDictionary *loaded = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
	table = [loaded isKindOfClass:NSDictionary.class] ? loaded : nil;
	return table;
}

NSString *TGLocalized(NSString *english) {
	if (!english.length)
		return @"";
	uint64_t hash = TGLocalizationHash(english);
	if (TGLocalizationMiss(hash, NO))
		return english;
	NSString *translated = TGTelegramLookup[english];
	if (!translated.length){
		NSString *fold = TGLocalizationFoldKey(english);
		translated = fold.length ? TGTelegramLookupFolded[fold] : nil;
	}
	if (!translated.length)
		translated = TGAppStringsTable()[english];
	if (!translated.length)
		TGLocalizationMiss(hash, YES);
	return translated.length ? translated : english;
}

NSString *TGLocalizedKey(NSString *packKey, NSString *english) {
	NSString *translated = packKey.length ? TGTelegramLookup[
			[TGLocalizationKeyPrefix stringByAppendingString:packKey]] : nil;
	return translated.length ? translated : TGLocalized(english);
}

NSString *TGLocalizedGender(NSString *packKey, NSString *english, TGGender gender) {
	if (gender != TGGenderUnknown) {
		NSString *suffix = (gender == TGGenderMale) ? @"_male" : @"_female";
		NSString *shortSuffix = (gender == TGGenderMale) ? @"_m" : @"_f";
		if (packKey.length) {
			NSString *k1 = [[TGLocalizationKeyPrefix stringByAppendingString:packKey] stringByAppendingString:suffix];
			NSString *v1 = TGTelegramLookup[k1];
			if (v1.length) return v1;
			NSString *k2 = [[TGLocalizationKeyPrefix stringByAppendingString:packKey] stringByAppendingString:shortSuffix];
			NSString *v2 = TGTelegramLookup[k2];
			if (v2.length) return v2;
		}
		if (english.length) {
			NSString *v3 = TGTelegramLookup[[english stringByAppendingString:suffix]];
			if (v3.length) return v3;
		}
	}
	return packKey.length ? TGLocalizedKey(packKey, english) : TGLocalized(english);
}

NSString *TGLocalizedOrNil(NSString *english) {
	return english.length ? TGLocalized(english) : english;
}

NSString *TGLocalizedFormat(NSString *english, ...) {
	va_list args;
	va_start(args, english);
	NSString *format = TGLocalized(english);
	NSString *answer = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);
	return answer;
}

static NSString *TGPluralFormKeyClassic(NSInteger count, NSString *lang);

NSString *TGPluralCategory(NSInteger count, NSString *language) {
	NSString *lang = [language lowercaseString];
	// CLDR cardinal rules for the languages whose packs carry zero and two
	// forms (official StringPluralization, numberPluralizationForm).
	if ([lang hasPrefix:@"ar"]){
		NSInteger mod100 = count % 100;
		if (count == 0) return @"zero";
		if (count == 1) return @"one";
		if (count == 2) return @"two";
		if (mod100 >= 3 && mod100 <= 10) return @"few";
		if (mod100 >= 11 && mod100 <= 99) return @"many";
		return @"other";
	}
	if ([lang hasPrefix:@"he"] || [lang hasPrefix:@"iw"]){
		if (count == 1) return @"one";
		if (count == 2) return @"two";
		return @"other";
	}
	if ([lang hasPrefix:@"sl"]){
		NSInteger mod100 = count % 100;
		if (mod100 == 1) return @"one";
		if (mod100 == 2) return @"two";
		if (mod100 == 3 || mod100 == 4) return @"few";
		return @"other";
	}
	if ([lang hasPrefix:@"ga"]){
		if (count == 1) return @"one";
		if (count == 2) return @"two";
		if (count >= 3 && count <= 6) return @"few";
		if (count >= 7 && count <= 10) return @"many";
		return @"other";
	}
	return TGPluralFormKeyClassic(count, lang);
}

static NSString *TGPluralFormKeyClassic(NSInteger count, NSString *lang) {
	// Slavic three-form rule: 1, 2-4, 5-20 and the teens.
	if ([lang hasPrefix:@"ru"] || [lang hasPrefix:@"uk"] || [lang hasPrefix:@"be"]){
		NSInteger mod10 = count % 10;
		NSInteger mod100 = count % 100;
		if (mod10 == 1 && mod100 != 11)
			return @"one";
		if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14))
			return @"few";
		return @"many";
	}
	if ([lang hasPrefix:@"pl"]){
		NSInteger mod10 = count % 10;
		NSInteger mod100 = count % 100;
		if (count == 1)
			return @"one";
		if (mod10 >= 2 && mod10 <= 4 && (mod100 < 12 || mod100 > 14))
			return @"few";
		return @"many";
	}
	return count == 1 ? @"one" : @"other";
}

static NSString *TGPluralForm(NSString *one, NSString *other, NSInteger count) {
	NSString *form = nil;
	NSDictionary *forms = other.length ? TGTelegramPlurals[other] : nil;
	if ([forms isKindOfClass:NSDictionary.class]){
		NSString *key = TGPluralCategory(count, TGAppLanguage());
		form = forms[key];
		if (!form.length)
			form = forms[@"other"];
		if (!form.length)
			form = forms[@"one"];
		if (!form.length)
			form = forms[@"few"];
	}
	if (!form.length)
		form = count == 1 ? one : other;
	return form;
}

NSString *TGLocalizedPlural(NSString *one, NSString *other, NSInteger count) {
	NSString *form = TGPluralForm(one, other, count);
	if (!form.length)
		return @"";
	return [NSString stringWithFormat:form, (int)count];
}

NSString *TGLocalizedPluralValue(NSString *one, NSString *other,
								 NSString *value, NSInteger count) {
	NSString *form = TGPluralForm(one, other, count);
	if (!form.length)
		return @"";
	form = [form stringByReplacingOccurrencesOfString:@"%@"
										   withString:value ?: @""];
	form = [form stringByReplacingOccurrencesOfString:@"%d"
										   withString:[NSString stringWithFormat:@"%d",
												   (int)count]];
	return form;
}

static NSString *const TGShowTranslateButtonKey = @"TGShowTranslateButton";
static NSString *const TGAutoTranslateChatsKey = @"TGAutoTranslateChats";
static NSString *const TGDoNotTranslateLanguagesKey = @"TGDoNotTranslateLanguages";

BOOL TGShowTranslateButton(void) {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if ([defaults objectForKey:TGShowTranslateButtonKey] == nil)
		return YES;
	return [defaults boolForKey:TGShowTranslateButtonKey];
}

void TGSetShowTranslateButton(BOOL enabled) {
	[[NSUserDefaults standardUserDefaults] setBool:enabled forKey:TGShowTranslateButtonKey];
}

BOOL TGAutoTranslateChats(void) {
	return [[NSUserDefaults standardUserDefaults] boolForKey:TGAutoTranslateChatsKey];
}

void TGSetAutoTranslateChats(BOOL enabled) {
	[[NSUserDefaults standardUserDefaults] setBool:enabled forKey:TGAutoTranslateChatsKey];
}

NSArray *TGDoNotTranslateLanguages(void) {
	NSArray *saved = [[NSUserDefaults standardUserDefaults] arrayForKey:TGDoNotTranslateLanguagesKey];
	if ([saved isKindOfClass:[NSArray class]])
		return saved;
	NSString *lang = TGAppLanguage();
	return lang.length ? @[lang] : @[@"en"];
}

void TGSetDoNotTranslateLanguages(NSArray *languages) {
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	if ([languages isKindOfClass:[NSArray class]])
		[defaults setObject:languages forKey:TGDoNotTranslateLanguagesKey];
	else
		[defaults removeObjectForKey:TGDoNotTranslateLanguagesKey];
}

__attribute__((constructor)) static void TGLocalizationLoadAtStartup(void) {
	TGLoadCachedLookup();
}

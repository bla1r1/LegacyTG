#import "TGRichEditorView.h"
#import "TGStyle.h"
#import "TGTheme.h"
#import "TGLocalization.h"

static NSString *const TGRichKindAttribute = @"TGRichKind";
static NSString *const TGRichMediaAttribute = @"TGRichMedia";

/// What a list paragraph starts with on screen.
static NSString *TGRichMarker(NSString *kind, NSUInteger number) {
	if ([kind isEqualToString:@"bullet"]) return @"• ";
	if ([kind isEqualToString:@"checklist"]) return @"☐ ";
	if ([kind isEqualToString:@"numbered"]) return [NSString stringWithFormat:@"%lu. ", (unsigned long)number];
	return @"";
}

/// The marker a paragraph's text begins with, whatever list it was.
static NSUInteger TGRichMarkerLength(NSString *text) {
	if ([text hasPrefix:@"• "] || [text hasPrefix:@"☐ "] || [text hasPrefix:@"☑ "])
		return 2;
	NSUInteger i = 0;
	while (i < text.length && [[NSCharacterSet decimalDigitCharacterSet] characterIsMember:[text characterAtIndex:i]])
		i++;
	return (i > 0 && i + 1 < text.length + 1 && [text length] >= i + 2 &&
			[[text substringWithRange:NSMakeRange(i, 2)] isEqualToString:@". "]) ? i + 2 : 0;
}

@interface TGRichEditorView () <UITextViewDelegate>
@property (nonatomic, strong) UITextView *textView;
@end

@implementation TGRichEditorView

- (instancetype)initWithFrame:(CGRect)frame {
	if ((self = [super initWithFrame:frame])){
		_textView = [[UITextView alloc] initWithFrame:self.bounds];
		_textView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		_textView.delegate = self;
		_textView.backgroundColor = [[TGTheme shared] listBackgroundColour];
		_textView.typingAttributes = [self attributesForKind:@"text"];
		_textView.inputAccessoryView = [self accessoryBar];
		[self addSubview:_textView];
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:)
				name:UIKeyboardWillChangeFrameNotification object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(keyboardChanged:)
				name:UIKeyboardWillHideNotification object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	_textView.delegate = nil;
}

- (UIToolbar *)accessoryBar {
	UIToolbar *bar = [[UIToolbar alloc] initWithFrame:CGRectMake(TGMetricZero, TGMetricZero,
			TGMetricZero, TGMetricNavigationBarHeight)];
	bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	bar.tintColor = [[TGTheme shared] barColour];
	UIBarButtonItem *space = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace
			target:nil action:NULL];
	bar.items = @[
		[[UIBarButtonItem alloc] initWithTitle:@"Aa" style:UIBarButtonItemStyleBordered target:self action:@selector(styleTapped)],
		space,
		[[UIBarButtonItem alloc] initWithTitle:TGLocalized(@"Add Media") style:UIBarButtonItemStyleBordered
										target:self action:@selector(mediaTapped)],
		space,
		[[UIBarButtonItem alloc] initWithTitle:TGLocalized(@"Link") style:UIBarButtonItemStyleBordered
										target:self action:@selector(linkTapped)],
	];
	return bar;
}

- (void)styleTapped { if (self.onStyle) self.onStyle(); }
- (void)mediaTapped { if (self.onMedia) self.onMedia(); }
- (void)linkTapped {
	NSRange r = self.textView.selectedRange;
	if (self.onLink)
		self.onLink(r.length ? [self.textView.text substringWithRange:r] : @"");
}

- (void)focus {
	[self.textView becomeFirstResponder];
}

- (void)keyboardChanged:(NSNotification *)note {
	CGRect end = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
	CGRect inView = [self convertRect:end fromView:nil];
	CGFloat covered = [note.name isEqualToString:UIKeyboardWillHideNotification]
			? TGMetricZero : MAX(TGMetricZero, CGRectGetMaxY(self.bounds) - CGRectGetMinY(inView));
	UIEdgeInsets insets = UIEdgeInsetsMake(TGMetricZero, TGMetricZero, covered, TGMetricZero);
	self.textView.contentInset = insets;
	self.textView.scrollIndicatorInsets = insets;
}

#pragma mark - look

- (NSDictionary *)attributesForKind:(NSString *)kind {
	TGTheme *theme = [TGTheme shared];
	CGFloat body = TGFontBody().pointSize;
	UIFont *font = TGFontBody();
	UIColor *colour = [theme primaryTextColour];
	if ([kind isEqualToString:@"heading"]) font = TGFontTitle();
	else if ([kind isEqualToString:@"quote"] || [kind isEqualToString:@"pullquote"]) font = TGFontItalicAtSize(body);
	else if ([kind isEqualToString:@"code"] || [kind isEqualToString:@"table"]) font = TGFontCodeAtSize(body);
	else if ([kind isEqualToString:@"formula"]){ font = TGFontCodeAtSize(body); colour = [theme accentColour]; }
	else if ([kind isEqualToString:@"photo"] || [kind isEqualToString:@"video"]){ font = TGFontBodyStrong(); colour = [theme accentColour]; }
	return @{NSFontAttributeName : font, NSForegroundColorAttributeName : colour, TGRichKindAttribute : kind};
}

- (NSString *)kindAt:(NSUInteger)index {
	NSAttributedString *text = self.textView.attributedText;
	if (index >= text.length)
		return self.textView.typingAttributes[TGRichKindAttribute] ?: @"text";
	return [text attribute:TGRichKindAttribute atIndex:index effectiveRange:NULL] ?: @"text";
}

#pragma mark - editing

- (void)setKind:(NSString *)kind {
	NSMutableAttributedString *text = [self.textView.attributedText mutableCopy];
	NSRange selection = self.textView.selectedRange;
	NSRange paragraphs = [text.string paragraphRangeForRange:selection];
	NSMutableArray *ranges = [NSMutableArray array];
	[text.string enumerateSubstringsInRange:paragraphs options:NSStringEnumerationByParagraphs
								 usingBlock:^(NSString *line, NSRange range, NSRange enclosing, BOOL *stop){
		[ranges addObject:[NSValue valueWithRange:enclosing]];
	}];
	if (!ranges.count)
		[ranges addObject:[NSValue valueWithRange:NSMakeRange(paragraphs.location, 0)]];
	NSInteger shift = 0;
	NSUInteger number = 1;
	for (NSValue *value in ranges){
		NSRange range = value.rangeValue;
		range.location += shift;
		NSString *line = [text.string substringWithRange:range];
		NSUInteger old = TGRichMarkerLength(line);
		NSString *marker = TGRichMarker(kind, number++);
		[text replaceCharactersInRange:NSMakeRange(range.location, old) withString:marker];
		range.length = range.length - old + marker.length;
		shift += (NSInteger)marker.length - (NSInteger)old;
		[text setAttributes:[self attributesForKind:kind] range:range];
	}
	self.textView.attributedText = text;
	self.textView.typingAttributes = [self attributesForKind:kind];
	NSInteger at = (NSInteger)selection.location + shift;
	self.textView.selectedRange = NSMakeRange((NSUInteger)MAX(0, MIN(at, (NSInteger)text.length)), 0);
}

- (void)insertMedia:(NSDictionary *)media {
	NSString *kind = media[@"kind"] ?: @"photo";
	NSMutableAttributedString *text = [self.textView.attributedText mutableCopy];
	NSUInteger at = NSMaxRange([text.string paragraphRangeForRange:self.textView.selectedRange]);
	NSMutableString *line = [NSMutableString string];
	if (at > 0 && [text.string characterAtIndex:at - 1] != '\n')
		[line appendString:@"\n"];
	[line appendFormat:@"[%@]\n", TGLocalized([kind isEqualToString:@"video"] ? @"Video" : @"Photo")];
	NSMutableDictionary *attributes = [[self attributesForKind:kind] mutableCopy];
	attributes[TGRichMediaAttribute] = media;
	[text insertAttributedString:[[NSAttributedString alloc] initWithString:line attributes:attributes] atIndex:at];
	self.textView.attributedText = text;
	self.textView.typingAttributes = [self attributesForKind:@"text"];
	self.textView.selectedRange = NSMakeRange(at + line.length, 0);
}

- (void)replaceSelectionWith:(NSString *)replacement {
	NSRange selection = self.textView.selectedRange;
	NSMutableAttributedString *text = [self.textView.attributedText mutableCopy];
	NSDictionary *attributes = [self attributesForKind:[self kindAt:selection.location]];
	[text replaceCharactersInRange:selection withAttributedString:
			[[NSAttributedString alloc] initWithString:replacement attributes:attributes]];
	self.textView.attributedText = text;
	self.textView.selectedRange = NSMakeRange(selection.location + replacement.length, 0);
}

/// Return in a list starts the next item with its marker; Return on an empty
/// item ends the list, as official does.
- (BOOL)textView:(UITextView *)textView shouldChangeTextInRange:(NSRange)range replacementText:(NSString *)text {
	if (![text isEqualToString:@"\n"])
		return YES;
	NSString *kind = [self kindAt:range.location > 0 ? range.location - 1 : 0];
	if (![@[@"bullet", @"numbered", @"checklist"] containsObject:kind]){
		if ([kind isEqualToString:@"heading"] || [kind hasSuffix:@"quote"]){
			// A heading or a quote is one paragraph; the next one is text.
			[self replaceSelectionWith:@"\n"];
			[self setKind:@"text"];
			return NO;
		}
		return YES;
	}
	NSString *all = textView.text;
	NSRange paragraph = [all paragraphRangeForRange:NSMakeRange(range.location, 0)];
	NSString *line = [[all substringWithRange:paragraph] stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]];
	if (line.length <= TGRichMarkerLength(line)){
		[self setKind:@"text"];
		return NO;
	}
	NSUInteger number = (NSUInteger)[line integerValue] + 1;
	[self replaceSelectionWith:[@"\n" stringByAppendingString:TGRichMarker(kind, number)]];
	return NO;
}

#pragma mark - reading

- (NSArray *)paragraphs {
	NSAttributedString *text = self.textView.attributedText;
	NSMutableArray *out = [NSMutableArray array];
	[text.string enumerateSubstringsInRange:NSMakeRange(0, text.length) options:NSStringEnumerationByParagraphs
								 usingBlock:^(NSString *line, NSRange range, NSRange enclosing, BOOL *stop){
		if (!range.length)
			return;
		NSString *kind = [text attribute:TGRichKindAttribute atIndex:range.location effectiveRange:NULL] ?: @"text";
		NSDictionary *media = [text attribute:TGRichMediaAttribute atIndex:range.location effectiveRange:NULL];
		if (media){
			NSMutableDictionary *paragraph = [media mutableCopy];
			paragraph[@"text"] = @"";
			[out addObject:paragraph];
			return;
		}
		NSString *body = [line substringFromIndex:TGRichMarkerLength(line)];
		[out addObject:@{@"kind" : kind, @"text" : body}];
	}];
	return out;
}

- (BOOL)isEmpty {
	return ![self.textView.text stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]].length;
}

@end

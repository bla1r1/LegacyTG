//
// TGMessageServiceCell.m - a service event plate in the message list.
//
#import "TGMessageServiceCell.h"
#import "TGMessageLayout.h"
#import "TGRenderedLabel.h"
#import "TGStyle.h"
#import "TGTheme.h"

@implementation TGMessageServiceCell

/// Everything the line's picture depends on.
static NSString *TGServiceLineKey(NSString *text, CGSize size, TGTheme *theme) {
	return [NSString stringWithFormat:@"service|%.0fx%.0f|%.1f|%@|%@", size.width, size.height,
			TGFontMeta().pointSize, [theme serviceTextColour], text];
}

+ (void)prefetchLayout:(TGMessageLayout *)layout theme:(TGTheme *)theme {
	// Once per layout: asked for every row around each row that comes in. A
	// picture dropped since is drawn when its row is.
	if (layout.serviceDrawnAhead)
		return;
	layout.serviceDrawnAhead = YES;
	NSString *text = layout.serviceText ?: @"";
	CGSize size = layout.bodyFrame.size;
	[TGRenderedLabel prefetchCentredLine:text font:TGFontMeta() colour:[theme serviceTextColour]
									size:size labelKey:TGServiceLineKey(text, size, theme)];
}

- (void)configureWithLayout:(TGMessageLayout *)layout theme:(TGTheme *)theme {
	[self resetForReuse];

	self.bubble.frame = layout.bubbleFrame;
	self.bubble.backgroundColor = [theme serviceBubbleColour];
	self.bubble.layer.borderWidth = TGMetricBorderNone;
	// Half the plate, not the bubble's radius: iOS 6 does not clamp a radius
	// past half the height and draws the ends as points.
	self.bubble.layer.cornerRadius = TGCornerCapsule(layout.bubbleFrame.size.height);

	self.picture.hidden = YES;
	self.time.text = @"";
	self.body.hidden = NO;
	self.body.numberOfLines = 1;
	self.body.font = TGFontMeta();
	self.body.textAlignment = NSTextAlignmentCenter;
	self.body.textColor = [theme serviceTextColour];
	self.body.text = layout.serviceText ?: @"";
	// Not the day header and the unread band: they change the font and the
	// colour after this.
	if (self.class == TGMessageServiceCell.class && [self.body isKindOfClass:TGRenderedLabel.class])
		((TGRenderedLabel *)self.body).labelKey = TGServiceLineKey(layout.serviceText ?: @"",
				layout.bodyFrame.size, theme);
	self.body.frame = layout.bodyFrame;
}

@end

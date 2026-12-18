//
// TGStyle+Corners.h - every corner radius in the app: the sizes allowed, and
// the rules that work one out from another.
//
// A view takes its radius from here and nowhere else (scripts/lint_tokens.sh):
//   a card, a field, a button   a TGMetricCorner size
//   a pill, a badge, a disc     TGCornerCapsule(its height)
//   a thing inside a thing      TGCornerInside(the outer radius, the gap)
//
#import <CoreGraphics/CoreGraphics.h>

#pragma mark - the sizes

/// 0. Sharp corner.
static const CGFloat TGMetricCornerNone          = 0.0f;
/// 3. Fine corners on artwork, thumbnails, tiny status markers.
static const CGFloat TGMetricCornerSmall         = 3.0f;
/// 6. Medium corners on toast notifications, thumbnails, input plates.
static const CGFloat TGMetricCornerMedium        = 6.0f;
/// 8. Standard interactive controls: text inputs, action buttons, HUDs, dialog boxes.
static const CGFloat TGMetricCornerControl       = 8.0f;
/// 12. Floating sheets, alert cards, dialogs, popup menus (iOS 6 + Modern Telegram).
static const CGFloat TGMetricCornerCard          = 12.0f;
/// 16. Soft rounded message bubble in modern flat mode.
static const CGFloat TGMetricCornerBubbleFlat    = 16.0f;
/// 10. Softly rounded message bubble in iOS 6 skeuomorphic mode.
static const CGFloat TGMetricCornerBubbleSkeuo   = 10.0f;
/// 5. Joined message bubble corner where runs meet.
static const CGFloat TGMetricCornerBubbleJoined  = 5.0f;
/// 24. Official's centred service card (gift, suggested photo, wallpaper).
static const CGFloat TGMetricCornerServiceCard   = 24.0f;

#pragma mark - the rules

/// A shape with fully round ends. iOS 6 does not clamp a radius past half the
/// height, it draws the ends as points, so the height decides.
static inline CGFloat TGCornerCapsule(CGFloat height) {
	return height * 0.5f;
}

/// Two nested curves stay parallel when the inner radius is the outer one less
/// the gap between them. With the same radius on both, the inner one shows past.
static inline CGFloat TGCornerInside(CGFloat outer, CGFloat gap) {
	return outer > gap ? outer - gap : 0.0f;
}

/// The four corners of a shape that does not round them alike: a bubble of a
/// run, and a picture set into one.
typedef struct {
	CGFloat topLeft, topRight, bottomRight, bottomLeft;
} TGCornerRadii;

/// The largest of the four, for a layer that can only take one.
static inline CGFloat TGCornerLargest(TGCornerRadii c) {
	CGFloat top = c.topLeft > c.topRight ? c.topLeft : c.topRight;
	CGFloat bottom = c.bottomLeft > c.bottomRight ? c.bottomLeft : c.bottomRight;
	return top > bottom ? top : bottom;
}

/// One bubble of a run: the first rounds its top fully, the last carries the
/// tail (0) on the sender's side, the rest meet at `joined`.
static inline TGCornerRadii TGCornersOfBubble(CGFloat radius, CGFloat joined, bool mine,
		bool first, bool last) {
	CGFloat top = first ? radius : joined;
	CGFloat bottom = last ? 0.0f : joined;
	TGCornerRadii own = { radius, top, bottom, radius };
	TGCornerRadii theirs = { top, radius, radius, bottom };
	return mine ? own : theirs;
}

static inline CGFloat TGCornerNear(CGFloat outer, CGFloat gapX, CGFloat gapY,
		CGFloat reach, CGFloat inner) {
	CGFloat gap = gapX > gapY ? gapX : gapY;
	CGFloat inside = gap > reach ? 0.0f : TGCornerInside(outer, gap);
	return inside > inner ? inside : inner;
}

/// A box at `frame` inside a shape of `size`. A corner within `reach` of one of
/// the shape's follows its curve; any other corner is `inner`.
static inline TGCornerRadii TGCornersInside(TGCornerRadii outer, CGSize size, CGRect frame,
		CGFloat reach, CGFloat inner) {
	CGFloat left = CGRectGetMinX(frame), right = size.width - CGRectGetMaxX(frame);
	CGFloat top = CGRectGetMinY(frame), bottom = size.height - CGRectGetMaxY(frame);
	TGCornerRadii c = {
		TGCornerNear(outer.topLeft, left, top, reach, inner),
		TGCornerNear(outer.topRight, right, top, reach, inner),
		TGCornerNear(outer.bottomRight, right, bottom, reach, inner),
		TGCornerNear(outer.bottomLeft, left, bottom, reach, inner),
	};
	return c;
}

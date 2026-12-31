//
// TGThemeCardsRowCell.h - the horizontal theme carousel and the baked card.
//
// The Appearance page and the Chat Themes page draw the same card; this file
// owns that drawing and its cache. The grid cell asks for the same picture.
//
#import <UIKit/UIKit.h>

/// One theme card, baked per size and selection state.
/// Fills `button` with a theme's card. Cards are drawn one after another off
/// the main thread, so the button keeps what it shows until its own is ready.
void TGAppearanceShowThemeCard(UIButton *button, NSDictionary *entry, BOOL selected,
		CGSize size, BOOL showsName);

/// The queue the appearance pictures are drawn on.
dispatch_queue_t TGAppearanceDrawQueue(void);

@interface TGThemeCardsRowCell : UITableViewCell

+ (CGFloat)heightForRow:(NSDictionary *)row inTableView:(UITableView *)tableView;
+ (instancetype)cellForTableView:(UITableView *)tableView row:(NSDictionary *)row;

- (void)configureWithRow:(NSDictionary *)row;
- (void)applyTheme;

@end

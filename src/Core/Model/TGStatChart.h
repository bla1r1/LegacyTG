//
// TGStatChart.h - a statistics graph from TDLib's chart JSON
// (statisticalGraphData.json_data), reduced to what a picture needs.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif

/// {"x": [stamps], "series": [{"name", "colour" (#rrggbb), "type",
/// "values"}]} from Telegram's chart JSON: "columns" carries the x row and
/// one row per series, "names", "colors" and "types" are keyed by its id.
/// Nil for JSON that has no x row or no series.
NSDictionary *TGStatChartParse(NSString *json);

/// The largest value any series reaches, at least 1, for the y scale.
double TGStatChartMax(NSDictionary *chart);

/// A line of the BOOSTERS list as official's ChannelStatsController draws it:
/// {title, detail}. `name` is the booster's, `until` the day the boost ends. A
/// giveaway's boost nobody holds yet is "To Be Distributed" or its Stars, one
/// nobody took is "Unclaimed".
NSDictionary *TGBoostRow(NSDictionary *boost, NSString *name, NSString *until);

/// {title, detail} of a giveaway paid for elsewhere and not started yet.
NSDictionary *TGPrepaidGiveawayRow(NSDictionary *giveaway);

/// Official's boosts OVERVIEW, in order: Level, Premium Members (Subscribers
/// for a channel), Existing Boosts, Boosts to Level Up; `status` is the
/// store's chatBoostStatus. Each item is @[title, value].
NSArray *TGBoostOverview(NSDictionary *status, BOOL channel);

#ifdef __cplusplus
}
#endif

#import "TGInstantTable.h"

// The server's spans are untrusted: past this a table is no table.
static const NSInteger kMaxSpan = 100;
static const CGFloat kEmptyCellHeight = 20.0f;

static NSInteger TGInstantSpan(NSDictionary *cell, NSString *key) {
	return MAX((NSInteger)1, MIN(kMaxSpan, [cell[key] integerValue]));
}

/// Raises `widths` over [from, from + span) until they add up to `needed`.
static void TGInstantSpread(CGFloat *widths, NSInteger from, NSInteger span, CGFloat needed) {
	CGFloat sum = 0;
	for (NSInteger i = from; i < from + span; i++)
		sum += widths[i];
	for (NSInteger i = from; i < from + span && sum < needed; i++)
		widths[i] += ceilf((needed - sum) / span);
}

NSArray *TGInstantTableCells(NSArray *rows, BOOL striped, CGFloat width, CGSize padding,
		TGInstantCellSize measure, CGSize *total) {
	NSMutableArray *placed = [NSMutableArray array];
	NSMutableSet *taken = [NSMutableSet set];
	NSInteger columns = 0, lastRow = 0, r = 0;
	for (NSArray *row in rows) {
		NSInteger c = 0;
		for (NSDictionary *cell in row) {
			while ([taken containsObject:@(r * 10000 + c)])
				c++;
			NSInteger across = TGInstantSpan(cell, @"colspan");
			NSInteger down = MIN(TGInstantSpan(cell, @"rowspan"), (NSInteger)rows.count - r);
			for (NSInteger i = 0; i < down; i++)
				for (NSInteger j = 0; j < across; j++)
					[taken addObject:@((r + i) * 10000 + c + j)];
			[placed addObject:[@{@"cell" : cell, @"row" : @(r), @"column" : @(c), @"across" : @(across), @"down" : @(down),
					@"filled" : @([cell[@"is_header"] boolValue] || (striped && r % 2 == 0))} mutableCopy]];
			c += across;
			columns = MAX(columns, c);
		}
		lastRow = ++r;
	}
	if (total)
		*total = CGSizeZero;
	if (!columns)
		return @[];

	NSMutableData *room = [NSMutableData dataWithLength:sizeof(CGFloat) * (NSUInteger)(columns * 2 + lastRow)];
	CGFloat *least = room.mutableBytes, *most = least + columns, *heights = most + columns;
	// Single cells first: a span only makes up what its columns lack.
	for (NSInteger spans = 0; spans < 2; spans++)
		for (NSDictionary *at in placed) {
			NSInteger across = [at[@"across"] integerValue], c = [at[@"column"] integerValue];
			if ((across > 1) != (spans == 1))
				continue;
			CGFloat word = ceilf(measure(at[@"cell"], 0).width) + padding.width * 2;
			CGFloat line = ceilf(measure(at[@"cell"], MAX(1, width - padding.width * 2)).width) + padding.width * 2;
			TGInstantSpread(least, c, across, word);
			TGInstantSpread(most, c, across, MAX(word, line));
		}
	CGFloat leastSum = 0, mostSum = 0;
	for (NSInteger i = 0; i < columns; i++) {
		leastSum += least[i];
		mostSum += most[i];
	}
	CGFloat *widths = leastSum < width ? least : most;
	CGFloat spare = width - (leastSum < width ? leastSum : mostSum), left = spare;
	for (NSInteger i = 0; i < columns && left > 0; i++) {
		CGFloat growth = i == columns - 1 ? left : MIN(left, roundf(spare * most[i] / mostSum));
		widths[i] += growth;
		left -= growth;
	}

	for (NSInteger spans = 0; spans < 2; spans++)
		for (NSMutableDictionary *at in placed) {
			NSInteger across = [at[@"across"] integerValue], c = [at[@"column"] integerValue], down = [at[@"down"] integerValue];
			if ((down > 1) != (spans == 1))
				continue;
			CGFloat w = 0;
			for (NSInteger i = 0; i < across; i++)
				w += widths[c + i];
			at[@"w"] = @(w);
			CGFloat text = ceilf(measure(at[@"cell"], MAX(1, w - padding.width * 2)).height);
			TGInstantSpread(heights, [at[@"row"] integerValue], down, text > 0 ? text + padding.height * 2 : kEmptyCellHeight);
		}
	for (NSMutableDictionary *at in placed) {
		CGFloat x = 0, y = 0, h = 0;
		for (NSInteger i = 0; i < [at[@"column"] integerValue]; i++)
			x += widths[i];
		NSInteger row = [at[@"row"] integerValue];
		for (NSInteger i = 0; i < row; i++)
			y += heights[i];
		for (NSInteger i = 0; i < [at[@"down"] integerValue]; i++)
			h += heights[row + i];
		at[@"x"] = @(x);
		at[@"y"] = @(y);
		at[@"h"] = @(h);
	}
	if (total) {
		for (NSInteger i = 0; i < columns; i++)
			total->width += widths[i];
		for (NSInteger i = 0; i < lastRow; i++)
			total->height += heights[i];
	}
	return placed;
}

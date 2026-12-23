//
// TGInstantTable.h - where the cells of an Instant View table stand: spans,
// column widths and row heights as official layoutTableItem works them out.
//
#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>

/// The size `cell` takes wrapped at `width`; width 0 asks for its widest word.
typedef CGSize (^TGInstantCellSize)(NSDictionary *cell, CGFloat width);

/// One dictionary per cell: "cell" (pageBlockTableCell), "row", "column",
/// "x", "y", "w", "h", and "filled" for a header or a striped row. A table
/// wider than `width` keeps its natural size, and the reader scrolls it.
/// `total` gets the whole size.
FOUNDATION_EXPORT NSArray *TGInstantTableCells(NSArray *rows, BOOL striped, CGFloat width, CGSize padding,
		TGInstantCellSize measure, CGSize *total);

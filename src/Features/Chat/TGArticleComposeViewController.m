#import "TGArticleComposeViewController.h"
#import <AVFoundation/AVFoundation.h>
#import <MobileCoreServices/MobileCoreServices.h>
#import "TGRichComposer.h"
#import "TGRichEditorView.h"
#import "TGSendStore.h"
#import "TGAlertSheet.h"
#import "TGBarItem.h"
#import "TGLocalization.h"
#import "TGPresent.h"
#import "TGStyle.h"

@interface TGArticleComposeViewController ()
@property (nonatomic, assign) int64_t chatId;
@property (nonatomic, strong) TGRichEditorView *editor;
@end

/// The official style menu, in its order.
static NSArray *TGArticleKinds(void) {
	return @[@"heading", @"text", @"quote", @"pullquote", @"code", @"formula", @"table",
			 @"bullet", @"numbered", @"checklist"];
}

static NSString *TGArticleKindTitle(NSString *kind) {
	NSDictionary *titles = @{@"heading" : @"Heading", @"text" : @"Text", @"quote" : @"Quote",
							 @"pullquote" : @"Pullquote", @"code" : @"Code", @"formula" : @"Formula",
							 @"table" : @"Table", @"bullet" : @"Bulleted List",
							 @"numbered" : @"Numbered List", @"checklist" : @"Checklist"};
	return TGLocalized(titles[kind] ?: @"Text");
}

/// TDLib uploads the file when the message is sent, so each pick gets its own name.
static NSString *TGArticleMediaFile(NSString *extension) {
	return [NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"article-%@.%@",
			[[NSProcessInfo processInfo] globallyUniqueString], extension.length ? extension : @"dat"]];
}

@implementation TGArticleComposeViewController

- (instancetype)initWithChatId:(int64_t)chatId {
	if ((self = [super init]))
		_chatId = chatId;
	return self;
}

- (instancetype)init {
	return [self initWithChatId:0];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = TGLocalized(@"Text");
	self.navigationItem.leftBarButtonItem = [TGBarItem itemWithRole:TGBarRoleCancel
			target:self action:@selector(cancelTapped)];
	self.navigationItem.rightBarButtonItem = [TGBarItem itemWithTitle:TGLocalized(@"Send") primary:YES
			target:self action:@selector(sendTapped)];
	self.editor = [[TGRichEditorView alloc] initWithFrame:self.view.bounds];
	self.editor.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:self.editor];
	__weak typeof(self) weakSelf = self;
	self.editor.onStyle = ^{ [weakSelf chooseStyle]; };
	self.editor.onMedia = ^{ [weakSelf pickMedia]; };
	self.editor.onLink = ^(NSString *selected){ [weakSelf addLink:selected]; };
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self.editor focus];
}

- (void)chooseStyle {
	NSMutableArray *titles = [NSMutableArray array];
	for (NSString *kind in TGArticleKinds())
		[titles addObject:TGArticleKindTitle(kind)];
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showChoices:titles title:nil message:nil destructiveIndex:-1 inView:self.view
					 onChoice:^(NSInteger index){
		if (index >= 0 && index < (NSInteger)TGArticleKinds().count)
			[weakSelf.editor setKind:TGArticleKinds()[index]];
	}];
}

- (void)pickMedia {
	__weak typeof(self) weakSelf = self;
	[TGPresent pickMediaFrom:self source:TGMediaSourceLibrary videos:YES sourceView:nil onPick:^(NSDictionary *info){
		NSURL *movie = info[UIImagePickerControllerMediaURL];
		if (movie){
			NSString *path = TGArticleMediaFile(movie.pathExtension);
			if (![[NSFileManager defaultManager] copyItemAtPath:movie.path toPath:path error:nil])
				return;
			AVURLAsset *asset = [AVURLAsset URLAssetWithURL:movie options:nil];
			AVAssetTrack *track = [asset tracksWithMediaType:AVMediaTypeVideo].firstObject;
			CGSize size = CGSizeApplyAffineTransform(track.naturalSize, track.preferredTransform);
			[weakSelf.editor insertMedia:@{@"kind" : @"video", @"path" : path,
										   @"duration" : @((int)lround(CMTimeGetSeconds(asset.duration))),
										   @"width" : @((int)fabs(size.width)), @"height" : @((int)fabs(size.height))}];
			return;
		}
		UIImage *image = info[UIImagePickerControllerOriginalImage];
		NSString *path = TGArticleMediaFile(@"jpg");
		if (!image || ![UIImageJPEGRepresentation(image, TGCompressionQualityHigh) writeToFile:path atomically:YES])
			return;
		[weakSelf.editor insertMedia:@{@"kind" : @"photo", @"path" : path,
									   @"width" : @((int)(image.size.width * image.scale)),
									   @"height" : @((int)(image.size.height * image.scale))}];
	}];
}

- (void)addLink:(NSString *)selected {
	// Official greys Link out until text is selected.
	if (!selected.length)
		return;
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showInput:TGLocalized(@"Link") message:TGLocalized(@"Set a URL for the selected text")
				placeholder:@"https://" text:nil action:TGLocalized(@"Set") inView:self.view
				   onSubmit:^(NSString *url){
		[weakSelf.editor replaceSelectionWith:[NSString stringWithFormat:@"[%@](%@)", selected, url]];
	}];
}

- (void)cancelTapped {
	if ([self.editor isEmpty]){
		[TGPresent dismissModal:self];
		return;
	}
	__weak typeof(self) weakSelf = self;
	[TGAlertSheet showConfirm:nil title:TGLocalized(@"Discard Message?") action:TGLocalized(@"Discard")
				  destructive:YES inView:self.view onConfirm:^{ [TGPresent dismissModal:weakSelf]; }];
}

- (void)sendTapped {
	NSDictionary *message = TGInputRichMessageFromBlocks(TGRichBlocksFromParagraphs([self.editor paragraphs]));
	if (![message[@"source"][@"blocks"] count])
		return;
	__weak typeof(self) weakSelf = self;
	[[TGSendStore shared] sendRichMessage:message toChat:self.chatId completion:^(BOOL ok, NSString *error){
		TGArticleComposeViewController *me = weakSelf;
		if (!me)
			return;
		if (ok){
			[TGPresent dismissModal:me];
		} else if ([error rangeOfString:@"PREMIUM" options:NSCaseInsensitiveSearch].location != NSNotFound){
			// Official's answer when the server wants Premium for the styles.
			[TGAlertSheet showConfirm:TGLocalized(@"This message includes rich formatting, which requires Telegram Premium.")
								title:TGLocalized(@"Remove Formatting?") action:TGLocalized(@"Send Without Formatting")
						  destructive:NO inView:me.view onConfirm:^{ [me sendPlain]; }];
		} else {
			[TGAlertSheet showMessage:error title:nil inView:me.view];
		}
	}];
}

- (void)sendPlain {
	NSMutableArray *parts = [NSMutableArray array];
	for (NSDictionary *paragraph in [self.editor paragraphs])
		if ([paragraph[@"text"] length])
			[parts addObject:paragraph[@"text"]];
	[[TGSendStore shared] sendText:[parts componentsJoinedByString:@"\n\n"] toChat:self.chatId thread:0];
	[TGPresent dismissModal:self];
}

@end

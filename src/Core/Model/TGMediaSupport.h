//
// TGMediaSupport.h - file-record helpers the media store shares.
//
#import <Foundation/Foundation.h>

#ifdef __cplusplus
extern "C" {
#endif
NSString *TGFileTextAnswer(NSDictionary *result);
NSDictionary *TGFlattenFileRecord(NSDictionary *file);
/// Pure local replacement for getFileMimeType + getFileExtension + cleanFileName.
NSDictionary *TGFileNameInfo(NSString *name);
NSString *TGCleanFileName(NSString *name);
NSString *TGFileMimeTypeForName(NSString *name);
NSString *TGFileExtensionForMimeType(NSString *mimeType);
#ifdef __cplusplus
}
#endif

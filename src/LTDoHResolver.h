#import <Foundation/Foundation.h>

// DNS-over-HTTPS *setting + diagnostic lookup* only.
// iOS 7 has no HTTP/3 stack, so this is classic DoH (JSON over HTTPS),
// not DoH3. It does NOT replace the system resolver for other traffic.
typedef NS_ENUM(NSInteger, LTDoHMode) {
    LTDoHModeOff = 0,
    LTDoHModeCloudflare,
    LTDoHModeGoogle,
    LTDoHModeCustom
};

@interface LTDoHResolver : NSObject
+ (LTDoHMode)mode;
+ (void)setMode:(LTDoHMode)mode;
+ (NSString *)customURL;
+ (void)setCustomURL:(NSString *)url;
+ (NSURL *)queryURLForHost:(NSString *)host; // nil when Off / invalid custom URL
+ (void)lookupHost:(NSString *)host completion:(void (^)(NSString *result, NSError *error))completion;
@end

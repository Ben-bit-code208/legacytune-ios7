#import <Foundation/Foundation.h>

typedef void (^LTJSONCompletion)(id json, NSError *error);

@interface LTSpotifyClient : NSObject
@property (nonatomic, strong, readonly) NSString *clientID;
@property (nonatomic, readonly) BOOL isLoggedIn;
+ (instancetype)sharedClient;
- (void)setClientID:(NSString *)clientID;
- (NSURL *)authorizationURL;                 // nil if no Client ID configured
- (BOOL)handleCallbackURL:(NSURL *)url;       // legacytune://callback?code=...
- (void)logout;
- (void)search:(NSString *)query types:(NSString *)types completion:(LTJSONCompletion)completion;
- (void)myPlaylistsWithCompletion:(LTJSONCompletion)completion;
- (void)devicesWithCompletion:(LTJSONCompletion)completion;
- (void)playURI:(NSString *)uri onDevice:(NSString *)deviceID completion:(LTJSONCompletion)completion;
- (void)pauseOnDevice:(NSString *)deviceID completion:(LTJSONCompletion)completion;
@end

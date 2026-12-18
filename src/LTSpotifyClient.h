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
// Local pair login (pair-server/): app shows user_code, browser approves,
// app polls and stores tokens exactly like the redirect login.
@property (nonatomic, strong, readonly) NSString *pairServerURL;
- (void)setPairServerURL:(NSString *)url;
- (void)startPairWithCompletion:(LTJSONCompletion)completion;
- (void)pollPairDeviceCode:(NSString *)deviceCode completion:(LTJSONCompletion)completion;
- (void)search:(NSString *)query types:(NSString *)types completion:(LTJSONCompletion)completion;
- (void)myPlaylistsWithCompletion:(LTJSONCompletion)completion;
- (void)devicesWithCompletion:(LTJSONCompletion)completion;
- (void)playURI:(NSString *)uri onDevice:(NSString *)deviceID completion:(LTJSONCompletion)completion;
- (void)pauseOnDevice:(NSString *)deviceID completion:(LTJSONCompletion)completion;
@end

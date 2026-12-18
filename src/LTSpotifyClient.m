#import "LTSpotifyClient.h"
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>

static NSString * const kRedirectURI = @"legacytune://callback";
static NSString * const kScopes = @"user-read-private playlist-read-private playlist-read-collaborative user-read-playback-state user-modify-playback-state user-read-currently-playing";
static NSString * const kClientIDKey = @"LTClientID";
static NSString * const kAccessTokenKey = @"LTAccessToken";
static NSString * const kRefreshTokenKey = @"LTRefreshToken";
static NSString * const kVerifierKey = @"LTPKCEVerifier";
static NSString * const kStateKey = @"LTOAuthState";
static NSString * const kPairServerKey = @"LTPairServerURL";

static NSString *LTBase64URL(NSData *data) {
    NSString *b64 = [data base64EncodedStringWithOptions:0];
    b64 = [b64 stringByReplacingOccurrencesOfString:@"+" withString:@"-"];
    b64 = [b64 stringByReplacingOccurrencesOfString:@"/" withString:@"_"];
    return [b64 stringByReplacingOccurrencesOfString:@"=" withString:@""];
}
static NSString *LTURLEscape(NSString *s) {
    return [s stringByAddingPercentEncodingWithAllowedCharacters:
            [NSCharacterSet characterSetWithCharactersInString:
             @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~"]];
}
static NSString *LTRandomURLSafe(NSUInteger bytes) {
    NSMutableData *data = [NSMutableData dataWithLength:bytes];
    if (SecRandomCopyBytes(kSecRandomDefault, bytes, data.mutableBytes) != errSecSuccess) return nil;
    return LTBase64URL(data);
}

@implementation LTSpotifyClient
+ (instancetype)sharedClient {
    static LTSpotifyClient *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [[self alloc] init]; });
    return shared;
}
- (NSString *)clientID {
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:kClientIDKey];
    if (saved.length) return saved;
    return [[NSBundle mainBundle] objectForInfoDictionaryKey:@"LTSpotifyClientID"];
}
- (void)setClientID:(NSString *)clientID {
    [[NSUserDefaults standardUserDefaults] setObject:(clientID ?: @"") forKey:kClientIDKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (BOOL)isLoggedIn {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kAccessTokenKey].length > 0;
}
- (NSURL *)authorizationURL {
    if (!self.clientID.length) return nil;
    NSString *verifier = LTRandomURLSafe(48); // 64 chars, RFC 7636 range
    NSString *state = LTRandomURLSafe(16);
    if (!verifier || !state) return nil;
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    NSData *vdata = [verifier dataUsingEncoding:NSUTF8StringEncoding];
    CC_SHA256(vdata.bytes, (CC_LONG)vdata.length, digest);
    NSString *challenge = LTBase64URL([NSData dataWithBytes:digest length:sizeof(digest)]);
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:verifier forKey:kVerifierKey];
    [d setObject:state forKey:kStateKey];
    [d synchronize];
    NSString *url = [NSString stringWithFormat:
        @"https://accounts.spotify.com/authorize?client_id=%@&response_type=code&redirect_uri=%@&scope=%@&state=%@&code_challenge_method=S256&code_challenge=%@",
        LTURLEscape(self.clientID), LTURLEscape(kRedirectURI), LTURLEscape(kScopes),
        LTURLEscape(state), LTURLEscape(challenge)];
    return [NSURL URLWithString:url];
}
- (void)tokenRequestWithBody:(NSString *)body completion:(LTJSONCompletion)completion {
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:@"https://accounts.spotify.com/api/token"]];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/x-www-form-urlencoded" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [body dataUsingEncoding:NSUTF8StringEncoding];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            id json = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if (!error && [json isKindOfClass:[NSDictionary class]] && json[@"access_token"]) {
                [self saveTokens:json];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(json, error); });
        }] resume];
}
- (BOOL)handleCallbackURL:(NSURL *)url {
    if (![url.scheme isEqualToString:@"legacytune"]) return NO;
    NSMutableDictionary *params = [NSMutableDictionary dictionary];
    for (NSString *pair in [url.query componentsSeparatedByString:@"&"]) {
        NSArray *kv = [pair componentsSeparatedByString:@"="];
        if (kv.count == 2) params[kv[0]] = [kv[1] stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
    }
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    if (!params[@"code"] || ![params[@"state"] isEqualToString:[d stringForKey:kStateKey]]) return NO;
    NSString *body = [NSString stringWithFormat:
        @"grant_type=authorization_code&code=%@&redirect_uri=%@&client_id=%@&code_verifier=%@",
        LTURLEscape(params[@"code"]), LTURLEscape(kRedirectURI),
        LTURLEscape(self.clientID), LTURLEscape([d stringForKey:kVerifierKey] ?: @"")];
    [self tokenRequestWithBody:body completion:^(id json, NSError *error) {
        [[NSNotificationCenter defaultCenter] postNotificationName:@"LTAuthChanged" object:nil];
    }];
    return YES;
}
- (void)refreshWithCompletion:(void (^)(BOOL ok))completion {
    NSString *refresh = [[NSUserDefaults standardUserDefaults] stringForKey:kRefreshTokenKey];
    if (!refresh.length || !self.clientID.length) { if (completion) completion(NO); return; }
    NSString *body = [NSString stringWithFormat:@"grant_type=refresh_token&refresh_token=%@&client_id=%@",
                      LTURLEscape(refresh), LTURLEscape(self.clientID)];
    [self tokenRequestWithBody:body completion:^(id json, NSError *error) {
        if (completion) completion(!error && json[@"access_token"] != nil);
    }];
}

- (void)saveTokens:(NSDictionary *)json {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:json[@"access_token"] forKey:kAccessTokenKey];
    if (json[@"refresh_token"] && json[@"refresh_token"] != [NSNull null])
        [d setObject:json[@"refresh_token"] forKey:kRefreshTokenKey];
    [d synchronize];
}
- (NSString *)pairServerURL {
    return [[NSUserDefaults standardUserDefaults] stringForKey:kPairServerKey] ?: @"";
}
- (void)setPairServerURL:(NSString *)url {
    NSString *clean = [url stringByTrimmingCharactersInSet:
        [NSCharacterSet whitespaceAndNewlineCharacterSet]] ?: @"";
    while ([clean hasSuffix:@"/"]) clean = [clean substringToIndex:clean.length - 1];
    [[NSUserDefaults standardUserDefaults] setObject:clean forKey:kPairServerKey];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
- (void)pairPOST:(NSString *)path body:(NSDictionary *)body
      completion:(LTJSONCompletion)completion {
    NSString *base = self.pairServerURL;
    if (![base hasPrefix:@"http://"] && ![base hasPrefix:@"https://"]) {
        NSError *err = [NSError errorWithDomain:@"LegacyTune" code:-1 userInfo:
            @{NSLocalizedDescriptionKey: @"Set the pair server URL first, e.g. http://192.168.1.10:8765"}];
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil, err); });
        return;
    }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:[base stringByAppendingString:path]]];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 15;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            NSError *err = error;
            if (!err && ![json isKindOfClass:[NSDictionary class]])
                err = [NSError errorWithDomain:@"LegacyTune" code:-2 userInfo:
                    @{NSLocalizedDescriptionKey: @"Pair server did not answer with JSON. Is it running?"}];
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(json, err); });
        }] resume];
}
- (void)startPairWithCompletion:(LTJSONCompletion)completion {
    if (!self.clientID.length) {
        NSError *err = [NSError errorWithDomain:@"LegacyTune" code:-3 userInfo:
            @{NSLocalizedDescriptionKey: @"Enter your Spotify Client ID first."}];
        dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil, err); });
        return;
    }
    [self pairPOST:@"/pair/start"
              body:@{@"client_id": self.clientID, @"scope": kScopes}
        completion:completion];
}
- (void)pollPairDeviceCode:(NSString *)deviceCode completion:(LTJSONCompletion)completion {
    [self pairPOST:@"/pair/poll" body:@{@"device_code": deviceCode ?: @""}
        completion:^(id json, NSError *error) {
            if (!error && [json[@"status"] isEqualToString:@"ready"] &&
                [json[@"tokens"] isKindOfClass:[NSDictionary class]] &&
                json[@"tokens"][@"access_token"]) {
                [self saveTokens:json[@"tokens"]];
                [[NSNotificationCenter defaultCenter]
                    postNotificationName:@"LTAuthChanged" object:nil];
            }
            if (completion) completion(json, error);
        }];
}
- (void)logout {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    for (NSString *k in @[kAccessTokenKey, kRefreshTokenKey, kVerifierKey, kStateKey]) [d removeObjectForKey:k];
    [d synchronize];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"LTAuthChanged" object:nil];
}
- (void)api:(NSString *)method path:(NSString *)path body:(NSDictionary *)body
 retry:(BOOL)retry completion:(LTJSONCompletion)completion {
    NSString *token = [[NSUserDefaults standardUserDefaults] stringForKey:kAccessTokenKey];
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:
        [NSURL URLWithString:[@"https://api.spotify.com/v1" stringByAppendingString:path]]];
    req.HTTPMethod = method;
    if (token.length) [req setValue:[@"Bearer " stringByAppendingString:token] forHTTPHeaderField:@"Authorization"];
    if (body) {
        [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
        req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
    }
    [[[NSURLSession sharedSession] dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            NSInteger status = [(NSHTTPURLResponse *)resp statusCode];
            if (status == 401 && retry) {
                [self refreshWithCompletion:^(BOOL ok) {
                    if (ok) [self api:method path:path body:body retry:NO completion:completion];
                    else dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(nil, error); });
                }];
                return;
            }
            id json = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : @{};
            NSError *err = error;
            if (!err && status >= 400) {
                NSString *msg = json[@"error"][@"message"] ?: [NSString stringWithFormat:@"HTTP %ld", (long)status];
                err = [NSError errorWithDomain:@"LegacyTune" code:status
                        userInfo:@{NSLocalizedDescriptionKey: msg}];
            }
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(json, err); });
        }] resume];
}
- (void)search:(NSString *)query types:(NSString *)types completion:(LTJSONCompletion)completion {
    NSString *path = [NSString stringWithFormat:@"/search?q=%@&type=%@&limit=30",
                      LTURLEscape(query ?: @""), LTURLEscape(types ?: @"track")];
    [self api:@"GET" path:path body:nil retry:YES completion:completion];
}
- (void)myPlaylistsWithCompletion:(LTJSONCompletion)completion {
    [self api:@"GET" path:@"/me/playlists?limit=50" body:nil retry:YES completion:completion];
}
- (void)devicesWithCompletion:(LTJSONCompletion)completion {
    [self api:@"GET" path:@"/me/player/devices" body:nil retry:YES completion:completion];
}
- (void)playURI:(NSString *)uri onDevice:(NSString *)deviceID completion:(LTJSONCompletion)completion {
    NSString *path = deviceID.length
        ? [NSString stringWithFormat:@"/me/player/play?device_id=%@", LTURLEscape(deviceID)]
        : @"/me/player/play";
    NSDictionary *body = uri.length ? @{@"uris": @[uri]} : @{};
    [self api:@"PUT" path:path body:body retry:YES completion:completion];
}
- (void)pauseOnDevice:(NSString *)deviceID completion:(LTJSONCompletion)completion {
    NSString *path = deviceID.length
        ? [NSString stringWithFormat:@"/me/player/pause?device_id=%@", LTURLEscape(deviceID)]
        : @"/me/player/pause";
    [self api:@"PUT" path:path body:nil retry:YES completion:completion];
}
@end

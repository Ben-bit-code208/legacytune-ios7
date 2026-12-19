#import "LTDoHResolver.h"
#import "LTURLLoadingCompat.h"

@implementation LTDoHResolver
+ (LTDoHMode)mode { return [[NSUserDefaults standardUserDefaults] integerForKey:@"LTDoHMode"]; }
+ (void)setMode:(LTDoHMode)mode {
    [[NSUserDefaults standardUserDefaults] setInteger:mode forKey:@"LTDoHMode"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
+ (NSString *)customURL { return [[NSUserDefaults standardUserDefaults] stringForKey:@"LTDoHCustomURL"] ?: @""; }
+ (void)setCustomURL:(NSString *)url {
    [[NSUserDefaults standardUserDefaults] setObject:(url ?: @"") forKey:@"LTDoHCustomURL"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}
+ (NSURL *)queryURLForHost:(NSString *)host {
    NSString *base = nil;
    switch ([self mode]) {
        case LTDoHModeCloudflare: base = @"https://cloudflare-dns.com/dns-query"; break;
        case LTDoHModeGoogle:     base = @"https://dns.google/resolve"; break;
        case LTDoHModeCustom:     base = [self customURL]; break;
        default: return nil;
    }
    if (![base hasPrefix:@"https://"]) return nil;
    NSString *sep = [base rangeOfString:@"?"].location == NSNotFound ? @"?" : @"&";
    NSString *escaped = [host stringByAddingPercentEncodingWithAllowedCharacters:
                         [NSCharacterSet URLQueryAllowedCharacterSet]];
    return [NSURL URLWithString:[NSString stringWithFormat:@"%@%@name=%@&type=A", base, sep, escaped]];
}
+ (void)lookupHost:(NSString *)host completion:(void (^)(NSString *, NSError *))completion {
    NSURL *url = [self queryURLForHost:host];
    if (!url) {
        if (completion) completion(nil, [NSError errorWithDomain:@"LegacyTune" code:-1
            userInfo:@{NSLocalizedDescriptionKey: @"DoH is off or custom URL is not https://"}]);
        return;
    }
    NSMutableURLRequest *req = LTMutableURLRequestWithURL(url);
    [req setValue:@"application/dns-json" forHTTPHeaderField:@"Accept"];
    [[LTSharedURLSession() dataTaskWithRequest:req
        completionHandler:^(NSData *data, NSURLResponse *resp, NSError *error) {
            NSString *result = nil;
            if (data) {
                id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                NSMutableArray *answers = [NSMutableArray array];
                for (NSDictionary *a in json[@"Answer"]) if (a[@"data"]) [answers addObject:a[@"data"]];
                result = answers.count ? [answers componentsJoinedByString:@", "] : @"No A records";
            }
            dispatch_async(dispatch_get_main_queue(), ^{ if (completion) completion(result, error); });
        }] resume];
}
@end

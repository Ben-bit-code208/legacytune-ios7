#import "LTAppDelegate.h"
#import "LTViewControllers.h"
#import "LTSpotifyClient.h"

// Last-resort crash log in Documents, so a launch crash on device leaves
// evidence instead of a silent flash back to SpringBoard.
static void LTUncaughtExceptionHandler(NSException *exception) {
    @try {
        NSString *docs = [NSSearchPathForDirectoriesInDomains(
            NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
        NSString *text = [NSString stringWithFormat:@"%@\n%@\n%@\n",
            exception.name, exception.reason,
            [exception.callStackSymbols componentsJoinedByString:@"\n"]];
        [text writeToFile:[docs stringByAppendingPathComponent:@"crash.log"]
               atomically:YES encoding:NSUTF8StringEncoding error:nil];
    } @catch (id ignored) {
    }
}

@implementation LTAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    NSSetUncaughtExceptionHandler(&LTUncaughtExceptionHandler);
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = [UIColor colorWithRed:0.07 green:0.07 blue:0.08 alpha:1.0];
    @try {
        UITabBarController *tabs = [[UITabBarController alloc] init];
        NSArray *controllers = @[
            [[UINavigationController alloc] initWithRootViewController:[[LTHomeViewController alloc] init]],
            [[UINavigationController alloc] initWithRootViewController:[[LTSearchViewController alloc] init]],
            [[UINavigationController alloc] initWithRootViewController:[[LTLibraryViewController alloc] init]],
            [[UINavigationController alloc] initWithRootViewController:[[LTSettingsViewController alloc] init]],
        ];
        NSArray *titles = @[@"Home", @"Search", @"Library", @"Settings"];
        [controllers enumerateObjectsUsingBlock:^(UINavigationController *nav, NSUInteger i, BOOL *stop) {
            nav.tabBarItem.title = titles[i];
            nav.navigationBar.barStyle = UIBarStyleBlack;
            nav.navigationBar.tintColor = [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1.0];
        }];
        tabs.viewControllers = controllers;
        tabs.tabBar.barStyle = UIBarStyleBlack;
        tabs.tabBar.tintColor = [UIColor colorWithRed:0.12 green:0.84 blue:0.38 alpha:1.0];
        self.window.rootViewController = tabs;
    } @catch (NSException *exception) {
        LTUncaughtExceptionHandler(exception);
        UIViewController *fallback = [[UIViewController alloc] init];
        fallback.view.backgroundColor = self.window.backgroundColor;
        UILabel *label = [[UILabel alloc] initWithFrame:fallback.view.bounds];
        label.text = [NSString stringWithFormat:@"LegacyTune failed to start:\n%@",
                      exception.reason ?: exception.name];
        label.textColor = [UIColor whiteColor];
        label.numberOfLines = 0;
        label.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                                 UIViewAutoresizingFlexibleHeight;
        [fallback.view addSubview:label];
        self.window.rootViewController = fallback;
    }
    [self.window makeKeyAndVisible];
    return YES;
}
- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication annotation:(id)annotation {
    return [[LTSpotifyClient sharedClient] handleCallbackURL:url];
}
@end

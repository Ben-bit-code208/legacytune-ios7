#import "LTAppDelegate.h"
#import "LTViewControllers.h"
#import "LTSpotifyClient.h"

@implementation LTAppDelegate
- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)options {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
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
    [self.window makeKeyAndVisible];
    return YES;
}
- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication annotation:(id)annotation {
    return [[LTSpotifyClient sharedClient] handleCallbackURL:url];
}
@end

#import <UIKit/UIKit.h>
@interface LTHomeViewController : UITableViewController @end
@interface LTSearchViewController : UITableViewController <UISearchBarDelegate> @end
@interface LTLibraryViewController : UITableViewController @end
@interface LTSettingsViewController : UITableViewController <UITextFieldDelegate> @end
@interface LTPreviewPlayer : NSObject
+ (instancetype)sharedPlayer;
- (void)playPreviewURL:(NSString *)urlString;
- (void)stop;
@end
void LTStyleTable(UITableView *table);
void LTShowMessage(UIViewController *vc, NSString *title, NSString *message);
